"""Verify offline display across receiver restarts without a real HA account."""
import sys
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from contextlib import closing
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos"))
from companion.bridge import Bridge


def receiver(directory):
    return closing(Bridge(directory, "Test", port=0, ui_port=0, bind="127.0.0.1"))


with TemporaryDirectory() as root:
    with receiver(root) as bridge:
        assert not bridge.enabled and not bridge.discoverable
        assert bridge.route(True, "POST", "/ui/settings", {"field": "enabled", "value": True}, "")[0] == 200
        bridge.route(False, "POST", "/v1/pair", {}, "")
        _, result = bridge.route(False, "POST", "/v1/pair/confirm", bridge.pairing, "")
        auth = "Bearer " + result["token"]
        assert not bridge.settings()["paired"] and bridge.discoverable
        for field in ("port", "discovery"):
            assert field not in bridge.settings()
            assert bridge.route(True, "POST", "/ui/settings", {"field": field, "value": True}, "")[0] == 400
        assert bridge.route(True, "GET", "/ui", {}, "")[1]["settings"]["awaitingCatalog"]
        catalog = {"scenes": [{"id": "scene.night", "title": "Night"}], "cameras": [{
            "id": "camera.entry", "title": "Entry", "image": "private-url",
            "stream": {"url": "private-url"}, "accessories": [
                {"id": "light.hall", "title": "Hall", "type": "light", "on": True}]}]}
        assert bridge.route(False, "POST", "/v1/config", catalog, auth)[0] == 200
        assert not bridge.discoverable
        assert bridge.route(False, "GET", "/upnp.xml", {}, "")[0] != 200
        assert not bridge.route(True, "GET", "/ui", {}, "")[1]["settings"]["awaitingCatalog"]
        bridge.next_pair = 0
        bridge.route(False, "POST", "/v1/pair", {}, "")
        _, new = bridge.route(False, "POST", "/v1/pair/confirm", bridge.pairing, "")
        pending = "Bearer " + new["token"]
        assert bridge.authorized(auth) and not bridge.authorized(pending)
        assert bridge.display_catalog()["scenes"] == catalog["scenes"]
        assert bridge.route(False, "POST", "/v1/unpair", {}, pending)[0] == 401
        with patch.object(bridge, "save", side_effect=OSError):
            assert bridge.route(False, "POST", "/v1/config", catalog, pending)[0] == 500
        assert bridge.authorized(auth)
        assert bridge.route(False, "POST", "/v1/config", catalog, pending)[0] == 200
        assert bridge.authorized(pending) and not bridge.authorized(auth)
        auth = pending
        assert "private-url" not in bridge.state_path.read_text()
        file, _ = bridge.cameras.camera_snapshot("camera.entry")
        bridge.cameras.write_snapshot("camera.entry", file, b"old", 1000)
        assert file.exists()
        path = "/ui/camera-snapshot/camera.entry"
        assert bridge.route(True, "POST", path, {"clear": True}, "") == (200, {})
        assert not file.exists()
        assert not bridge.cameras.write_snapshot("camera.entry", file, b"late", 2000)
        assert not file.exists()
        assert bridge.cameras.write_snapshot("camera.entry", file, b"fresh", bridge.cameras.snapshot_cutoffs["camera.entry"] + 1)
        assert file.read_bytes() == b"fresh"

        def click():
            return bridge.route(True, "POST", "/ui/scene", {"id": "scene.night"}, "")

        with ThreadPoolExecutor(max_workers=1) as pool:
            for success in (True, False):
                pending = pool.submit(click)
                _, result = bridge.route(False, "GET", "/v1/actions", {}, auth)
                request = result["actions"][0]
                assert request["entity_id"] == "scene.night" and not pending.done()
                reply = {"request_id": request["request_id"], "ok": success}
                assert bridge.route(False, "POST", "/v1/scene-result", reply, "")[0] == 401
                assert not pending.done()
                bridge.route(False, "POST", "/v1/scene-result", reply, auth)
                assert pending.result(timeout=1) == (200, {"ok": success})
            with patch("companion.bridge.SCENE_TIMEOUT", .15):
                pending = pool.submit(click)
                _, result = bridge.route(False, "GET", "/v1/actions", {}, auth)
                assert pending.result(timeout=1)[0] == 504
                bridge.route(False, "POST", "/v1/scene-result",
                             {"request_id": result["actions"][0]["request_id"], "ok": True}, auth)
                assert not bridge.scene_results
        bridge.connected_until = 0
        assert bridge.display_catalog() == catalog

    with receiver(root) as bridge:
        _, ui = bridge.route(True, "GET", "/ui", {}, "")
        assert ui["settings"]["paired"] and not ui["settings"]["connected"] and not bridge.discoverable
        assert ui["catalog"]["scenes"] == catalog["scenes"]
        camera = ui["catalog"]["cameras"][0]
        assert camera["title"] == "Entry" and camera["accessories"][0]["on"] is None
        assert bridge.route(False, "GET", "/v1/actions", {}, auth)[0] == 409
        assert bridge.route(True, "POST", "/ui/scene", {"id": "scene.night"}, "")[0] == 503
        empty = {"scenes": [], "cameras": []}
        assert bridge.route(False, "POST", "/v1/config", empty, auth)[0] == 200
        assert bridge.display_catalog() == bridge.state["catalog"] == empty
        bridge.route(False, "POST", "/v1/config", catalog, auth)
        assert bridge.route(True, "POST", "/ui/unpair", {}, "")[0] == 200
        assert bridge.display_catalog() is None and "catalog" not in bridge.state
        assert bridge.discoverable
        for enabled in (False, True):
            assert bridge.route(True, "POST", "/ui/settings", {"field": "enabled", "value": enabled}, "")[0] == 200
            assert bridge.discoverable is enabled
print("PASS: offline catalog, reconnect, empty catalog and unpair")

# Launcher lifecycle and maintenance remain available even if HA cannot start.
from http.client import HTTPConnection
from launcher_service import LauncherService

with TemporaryDirectory() as root:
    lifecycle = Path(root) / "lifecycle"
    lifecycle.mkdir()
    (lifecycle / "transaction.json").touch()
    with patch("companion.bridge.Bridge", side_effect=ValueError("broken state")), patch("logging.exception"):
        with closing(LauncherService(Path(root) / "companion", "Test", ui_port=0, on_tv=True)) as service:
            def post(path, body="{}"):
                with closing(HTTPConnection("127.0.0.1", service.local_port, timeout=3)) as client:
                    client.request("POST", path, body)
                    return client.getresponse().status

            assert post("/ui/presented") == 200
            assert (lifecycle / "presented").exists()
            assert post("/ui/maintenance/prepare", '{"action":"export"}') == 200
            assert post("/ui/scene") == 503
            (lifecycle / "software.json").write_text('{"queued":true,"version":"0.2.1"}')
            assert "software" not in service.dispatch("GET", "/ui", {})[1]
            (lifecycle / "transaction.json").unlink()
            assert service.dispatch("GET", "/ui", {})[1]["software"]["version"] == "0.2.1"
print("PASS: launcher API remains usable without the companion")
