"""Accelerate service clocks, never system time, Qt animations or external I/O."""

import json
import sys
import time
from datetime import datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "app/platform/webos"), str(ROOT / "app/shelf"), str(ROOT / "tools/preview")]
from preview_paths import temporary_workspace
import luna
import providers
from companion import bridge, cameras
from maintenance import scheduler


class Clock:
    seconds = 0

    def now(self):
        return datetime(2026, 1, 1, 12) + timedelta(seconds=self.seconds)

    def time(self):
        return 1767268800 + self.seconds

    def time_ns(self):
        return int(self.time() * 1_000_000_000)

    def monotonic(self):
        return 100 + self.seconds


def nights(root, days):
    clock = Clock()
    (root / "automatic-updates").touch()
    checks = []
    with patch.multiple(
        scheduler, DATA=root, datetime=clock, time=clock, update_task=lambda *_: checks.append(clock.now())
    ):
        job = scheduler.NightlyCheck()
        for clock.seconds in range(0, days * 86400, 60):
            job.tick(clock.monotonic())
    assert len(checks) == days == len({(t - timedelta(hours=6)).date() for t in checks})
    assert all(t.hour >= 20 or t.hour < 6 for t in checks)
    return len(checks)


def outage(hours):
    clock = Clock()
    # An unavailable Luna service, no real subscription or subprocess.
    delays = []
    with patch.object(luna, "time", clock):
        sub = luna.Subscriptions(None)
        while clock.seconds < hours * 3600:
            sub._retry("test")
            delay = sub.retry["test"] - clock.monotonic()
            assert 0 < delay <= 60
            delays.append(delay)
            clock.seconds += delay
        assert delays[:7] == [1, 2, 4, 8, 16, 32, 60]
        sub.remove("test")
        assert not sub.retry and not sub.failures
    return len(delays)


def shelves(root):
    clock = Clock()
    index = root / "shelf-content.json"

    def publish():
        providers.publish(root)
        return json.loads(index.read_text())["apps"]["demo"]["kind"]

    with (
        patch.multiple(providers, LIBRARY=root, time=clock),
        patch.object(providers.adapters, "DEFAULTS", {}),
        patch.object(providers, "read_native") as source,
        patch.object(
            providers, "os", SimpleNamespace(chmod=providers.os.chmod, replace=providers.os.replace)
        ),
    ):
        # No chown outside a TV. The temporary root never contains account files.
        adapter = root / "apps/demo/adapter.json"
        adapter.parent.mkdir(parents=True, exist_ok=True)
        for hours in (2, 24, 72, 168, 720):
            adapter.write_text(json.dumps({"source":{"converter":"webos","enrichment":"tmdb"},
                                           "presentation":{"layout":"carousel"}, "cache":{"retention_hours":hours}}))
            source.side_effect = lambda *a, **kw: {"kind":"carousel","items":[{"id":"demo","name":"Demo"}]}
            assert publish() == "carousel"
            source.side_effect = OSError("offline")
            clock.seconds += hours * 3600
            assert publish() == "carousel"
            clock.seconds += 1
            assert publish() == "sectioned"
    return 5


def poll_day(receiver, auth, clock, hours):
    # Drive the actual UI and HA endpoints at 400 ms and 20 s respectively.
    # The long poll has no actions. Skip its blocking wait, advance to the
    # next event instead. Exercise one minute offline at the end of each hour.
    per_hour = 3600 * 1000 // 400
    polls = hours * per_hour
    start = clock.seconds
    with patch.object(receiver.lock, "wait_for", return_value=False):
        for i in range(polls):
            clock.seconds = start + i * 0.4
            tick = i % per_hour
            if tick < per_hour - 150 and tick % 50 == 0:
                status, result = receiver.route(False, "GET", "/v1/actions", {}, auth)
                assert status == 200 and result["actions"] == []
                last_contact = clock.seconds
            _, ui = receiver.route(True, "GET", "/ui", {}, "")
            assert ui["settings"]["connected"] == (clock.seconds - last_contact < bridge.CONTACT_TIMEOUT)
            assert ui["catalog"]["cameras"][0]["id"] == "camera.steady"
            assert not ui["events"]
    return polls


def companion(root, count, hours):
    clock = Clock()
    listener = SimpleNamespace(server_port=0, shutdown=lambda: None, server_close=lambda: None)
    with (
        patch.object(bridge, "time", clock),
        patch.object(cameras, "time", clock),
        patch.object(bridge.Bridge, "prepare_network", return_value=listener),
        patch.object(bridge.Bridge, "start"),
    ):
        receiver = bridge.Bridge(root, "lab", bind="127.0.0.1")

        def post(path, payload):
            status, data = receiver.route(False, "POST", "/v1/" + path, payload, auth)
            assert status == 200, (path, status)
            return data

        auth = ""
        post("pair", {})
        auth = "Bearer " + post("pair/confirm", receiver.pairing)["token"]
        post("config", {"scenes": [], "cameras": [{"id": "camera.steady"}]})
        polls = poll_day(receiver, auth, clock, hours)
        for n in range(count):
            entity = f"camera.test{n}"
            post("config", {"scenes": [], "cameras": [{"id": entity}]})
            assert receiver.settings()["connected"]
            post("doorbell", {"camera_id": entity, "snapshot": "/9j/2Q==", "name": "demo", "stream": ""})
            assert receiver.images
            path = "/ui/camera-snapshot/" + entity
            assert receiver.route(True, "POST", path, {"clear": True}, "")[0] == 200
            clock.seconds += 1
            assert (
                receiver.route(
                    True, "POST", path, {"jpeg": "/9j/2Q==", "timestamp": clock.time_ns() // 1000000}, ""
                )[0]
                == 200
            )
            clock.seconds += 59
            _, ui = receiver.route(True, "GET", "/ui", {}, "")
            assert not ui["settings"]["connected"] and not ui["events"] and not receiver.images
            assert ui["catalog"]["cameras"][0]["id"] == entity
            assert receiver.cameras.camera_snapshot(entity)[0].is_file()
        files = len(list((root / "camera-snapshots").iterdir()))
        cutoffs = len(receiver.cameras.snapshot_cutoffs)
        receiver.close()
        assert files == 1 and cutoffs == 1, (files, cutoffs)
    return {"catalog_changes": count, "ha_hours": hours, "ui_polls": polls}


def run():
    if not __debug__:
        raise RuntimeError("The virtual timeline requires assertions. Run without -O.")
    start = time.perf_counter()
    with temporary_workspace("timeline") as tmp:
        root = Path(tmp)
        result = {
            "nights": nights(root, 31),
            "luna_retries_in_24h": outage(24),
            "shelf_lifetimes": shelves(root),
            **companion(root, 120, 10),
        }
        return {**result, "wall_seconds": round(time.perf_counter() - start, 3)}


if __name__ == "__main__":
    print(json.dumps(run()))
