"""Daily diagnostic journal shared by the TV and the desktop preview."""
from contextlib import closing
from datetime import date, timedelta
import json
import logging
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import threading
import time

from maintenance import user_data

MAX_BYTES = 10_000_000
DAYS = 30
# One compact JSON line per record. Keep user text out of every field except
# the explicitly opted-in, installed app title. Never store raw service replies.
OPERATIONS = set("""
pickerReady homePrep home startupArtwork open close center centerExit tasks tasksExit settings
audio sleepTimer playback screenSaverAssets screenSaverRemoval externalSaverStart
saverStart saverReady saverPlaying saverStop background foreground iconPack
noticeShow noticeHide volumeShow volumeHide airplayChange outputChange
warmupInterrupted warmupReady sessionStart sessionEnd arrangement modelReady iconsReady
postersReady warmup inputDelay gestureWait centerLoad tasksLoad settingsLoad
posterCache iconCache softwareDownload componentDownload saverPlayback aerialDownload
airplayConnect aerialRemoval shellDispatch
""".split())
REASONS = set("""
timeout longFrame repeatedDrops slowTransition slowPreparation slowInput
fallback lowFrameRate unavailable network verification busy cancelled storage other
""".split())
NUMBERS = set("""
time uptimeMs airplay snapshotMs ms frames firstMs worstGapMs over33 over50 over100
hits misses rebuilds fps sourceFrames count elapsedMs loaded late
""".split())
FLAGS = {"external", "warmed", "media", "localAudio", "hit", "hybrid"}


def clean(row, full):
    if not isinstance(row, dict):
        return None
    key = row.get("event")
    if not isinstance(key, str):
        return None
    op, _, suffix = key.partition("/")
    if op not in OPERATIONS or suffix not in ("", "icon", "free", "interrupted", "icon/interrupted",
                                               "free/interrupted", "stall", "failure"):
        return None
    if not full and suffix not in ("stall", "failure"):
        return None
    result = {"event": key}
    reason = row.get("reason")
    if isinstance(reason, str) and (reason in REASONS or re.fullmatch(r"code-?[0-9]{1,5}", reason)):
        result["reason"] = reason
    if not full:
        for field, step, limit in (("durationBucketMs", 250, 5000), ("gapBucketMs", 50, 1000),
                                   ("slowFrames", 1, 5), ("count", 1, 65535)):
            n = row.get(field)
            if type(n) is int:
                result[field] = min(limit, max(0, (n + step - 1) // step * step))
        return result
    for field in NUMBERS:
        n = row.get(field)
        if type(n) is int and 0 <= n < 2**53:
            result[field] = n
    for field in FLAGS:
        if type(row.get(field)) is bool:
            result[field] = row[field]
    bins = row.get("gaps")
    if isinstance(bins, list) and len(bins) == 6 and all(type(n) is int and 0 <= n <= 65535 for n in bins):
        result["gaps"] = bins
    if op in ("open", "close") and isinstance(row.get("app"), str):
        result["app"] = re.sub(r"[\x00-\x1f\x7f]", "", row["app"])[:96]
    return result


def allowed(db, scope, epoch):
    prefs = dict(db.execute("SELECT k,v FROM kv WHERE k IN ('analyticsMode','analyticsEpoch')"))
    return (scope in ("limited", "full") and prefs.get("analyticsMode") == json.dumps(scope)
            and type(epoch) is int and int(prefs.get("analyticsEpoch", 0)) == epoch)


def retained(directory, today, incoming=0):
    first = (today - timedelta(days=DAYS-1)).isoformat()
    files = []
    total = incoming
    for path in user_data.analytics_files(directory):
        if not first <= path.stem <= today.isoformat():
            path.unlink()
            continue
        total += path.stat().st_size
        files.append(path)
    while files and total > MAX_BYTES and files[0].stem != today.isoformat():
        oldest = files.pop(0)
        total -= oldest.stat().st_size
        oldest.unlink()
    if files and total > MAX_BYTES:
        # Only an exceptionally busy single day needs compaction. Leave
        # headroom so the next flush is a normal append again.
        path = files[0]
        with path.open("r+b") as stream:
            stream.seek(min(path.stat().st_size, total - MAX_BYTES + MAX_BYTES // 4))
            stream.readline()
            tail = stream.read()
            stream.seek(0)
            stream.write(tail)
            stream.truncate()
    return files


def append(db, today, records):
    directory = user_data.analytics_directory(db)
    data = b"".join((json.dumps(row, separators=(",", ":"), ensure_ascii=False, allow_nan=False)
                     + "\n").encode() for row in records)
    if len(data) > MAX_BYTES:
        raise ValueError("Oversized diagnostics batch")
    retained(directory, today, len(data))
    if not data:
        return
    directory.mkdir(mode=0o700, exist_ok=True)
    path = directory / (today.isoformat() + ".jsonl")
    if path.is_symlink():
        raise OSError("Invalid analytics file")
    flags = os.O_WRONLY | os.O_CREAT | os.O_APPEND | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0)
    with os.fdopen(os.open(path, flags, 0o600), "ab") as stream:
        stream.write(data)


def launcher_process():
    runner = os.path.realpath("/usr/bin/qml-runner")
    for folder in Path("/proc").glob("[0-9]*"):
        try:
            if os.readlink(folder / "exe") != runner:
                continue
            args = (folder / "cmdline").read_bytes().split(b"\0")
            if len(args) > 1 and json.loads(args[1]).get("appId") == "io.github.myhades.tvossuite":
                return folder
        except (OSError, ValueError, AttributeError):
            continue


def resources(proc):
    stat = (proc / "stat").read_text().rsplit(")", 1)[1].split()
    return dict(rssMiB=int(stat[21])*os.sysconf("SC_PAGE_SIZE")//1048576,
                cpuMs=(int(stat[11])+int(stat[12]))*1000//os.sysconf("SC_CLK_TCK"),
                threads=int(stat[17]), handles=len(list((proc / "fd").iterdir())))


def services(home):
    names = ["audio", "apps", "maintenance", "snoopy"] + (["home", "shell"] if home else [])
    args = ["systemctl", "show", "-p", "Id,ActiveState,NRestarts,Result"]
    result = subprocess.run(args + ["tvos-suite-"+n+".service" for n in names],
                            capture_output=True, timeout=3, text=True)
    for entry in result.stdout.split("\n\n"):
        fields = dict(line.split("=", 1) for line in entry.splitlines() if "=" in line)
        name = fields.get("Id", "")[11:-8]
        if name in names and fields.get("ActiveState") in ("inactive", "failed", "active"):
            yield name, fields["ActiveState"], int(fields.get("NRestarts", 0)), fields.get("Result")


def environment(full):
    from audio.bus import call
    fields = {"keys": ["sdkVersion", "modelName", "firmwareVersion"] if full else ["sdkVersion"]}
    props = call("com.webos.service.tv.systemproperty/getSystemInfo", fields)
    result = {}
    for key in fields["keys"]:
        value = props.get(key)
        if isinstance(value, str) and re.fullmatch(r"[a-zA-Z0-9._ -]{1,48}", value):
            result[key] = value if full else value.split(".")[0]
    return result


def airplay():
    from audio.bus import bridge
    state = bridge("read")
    rows = list(state.get("metrics", {}).values())
    if not rows:
        return {}
    # Only aggregates. Never persist endpoint names, addresses or receiver identifiers.
    return dict(underflows=sum(r.get("underflows", 0) for r in rows),
                dropped=sum(r.get("dropped_frames", 0) for r in rows),
                queueDeviationMs=max(abs(round(r["queued_ms"]-r["buffer_ms"])) for r in rows),
                renderMs=max(round(r.get("render_ms", 0)) for r in rows),
                videoDelayMs=round(state.get("videoDelayMs", 0)))


class Journal:
    def __init__(self, path, data=None, preview_metrics=None):
        self.preview_metrics = preview_metrics
        self.path = path
        self.data = data
        self.lock = threading.Lock()
        self.epoch = None
        self.previous = {}
        self.last_probe = self.last_audio = -1000

    def health(self, full, start):
        if self.data and start:
            try:
                self.previous["environment"] = environment(full)
            except (OSError, ImportError, AttributeError):
                pass
        try:
            if self.data:
                proc = launcher_process()
                values = resources(proc) if proc else {}
            elif self.preview_metrics:
                local = self.preview_metrics(os.getpid())
                values = {key: round(local[field]) for key, field in (
                    ("rssMiB", "rss_mib"), ("cpuMs", "cpu_ms"), ("handles", "handles"),
                    ("threads", "threads")) if field in local}
            else:
                values = {}
            if full and values:
                yield dict(event="resources", **values)
            elif not full:
                # Windows counts all kernel handles. They are not Linux file descriptors.
                handle_limit = 8192 if os.name == "nt" and not self.data else 512
                for key, threshold in (("rssMiB",512), ("handles",handle_limit), ("threads",128)):
                    if values.get(key, 0) >= threshold:
                        yield dict(event="resourcePressure", reason=key)
        except (OSError, ValueError, IndexError):
            pass
        if not self.data:
            return
        try:
            for name, state, restarts, result in services((self.data/"shell/selection.json").exists()):
                previous = self.previous.get(name)
                changed = previous != (state, restarts)
                self.previous[name] = state, restarts
                if not changed and not (start and full):
                    continue
                issue = state != "active" or restarts > (previous[1] if previous else 0)
                if full or issue or (previous and previous[0] != "active"):
                    event = dict(event="service", service=name, state=state)
                    if state == "active" and previous and previous[0] != "active":
                        event["reason"] = "recovered"
                    elif result in ("signal","core-dump","timeout","exit-code","oom-kill"):
                        event["reason"] = result
                    elif restarts > (previous[1] if previous else 0):
                        event["reason"] = "restart"
                    if full:
                        event["restarts"] = restarts
                    yield event
        except (OSError, ValueError, subprocess.SubprocessError):
            pass

    def manage(self, request):
        # The writer only holds this transaction while committing a batch.
        # Listing logs does not wait for service or audio probes.
        try:
            with closing(sqlite3.connect(self.path.as_uri()+"?mode=rw", uri=True, timeout=1)) as db, db:
                db.execute("BEGIN IMMEDIATE")
                action = request.get("action")
                if action == "mode":
                    mode = request.get("mode")
                    if mode not in ("full", "limited", "off"):
                        return None
                    return {"epoch": user_data.set_analytics(db, mode), "directory": str(user_data.analytics_directory(db))}
                if action not in ("list", "delete", "clear"):
                    return None
                directory = user_data.analytics_directory(db)
                today = date.today()
                files = retained(directory, today)
                result = {"directory": str(directory)}
                if action == "clear":
                    result["epoch"] = user_data.advance_epoch(db)
                    db.execute("DELETE FROM kv WHERE k='analyticsUpload'")
                    for path in files:
                        path.unlink()
                    files.clear()
                elif action == "delete":
                    path = next((p for p in files if p.name == request.get("file")), None)
                    if not path:
                        return None
                    if path.stem == today.isoformat():
                        result["epoch"] = user_data.advance_epoch(db)
                    path.unlink()
                    files.remove(path)
                result["files"] = [p.name for p in reversed(files)]
                result["sizes"] = {p.name: p.stat().st_size for p in files}
                return result
        except (OSError, sqlite3.Error, ValueError):
            logging.warning("Cannot manage analytics logs")
            return None

    def receive(self, packet):
        try:
            with self.lock:
                return self._receive(packet)
        except Exception:
            logging.warning("Local diagnostics batch unavailable")
            return False

    def _receive(self, packet):
        scope, epoch = packet.get("scope"), packet.get("epoch")
        full = scope == "full"
        batch = packet.get("events", [])
        if not isinstance(batch, list) or len(batch) > 128:
            return False
        with closing(sqlite3.connect(self.path.as_uri()+"?mode=rw", uri=True, timeout=.5)) as db:
            if not allowed(db, scope, epoch):
                return False
            if self.epoch != epoch:
                self.previous.clear()
                self.epoch = epoch
                self.last_probe = self.last_audio = -1000
            now = time.monotonic()
            rows = [r for r in (clean(row, full) for row in batch) if r]
            start = packet.get("start") is True
            extra = []
            if start:
                starts = [at for at in self.previous.get("starts", []) if now-at < 90]
                if len(starts) >= 2:
                    extra.append(dict(event="rapidRestart"))
                self.previous["starts"] = starts[-2:] + [now]
            if packet.get("probe") and now-self.last_probe >= 240:
                self.last_probe = now
                extra.extend(self.health(full, start))
            if any(r["event"]=="airplayChange" and r.get("airplay")==0 for r in rows):
                self.previous.pop("airplay", None)
            if self.data and packet.get("audio") and now-self.last_audio >= 9:
                self.last_audio = now
                try:
                    values = airplay()
                    if values:
                        previous = self.previous.get("airplay", (0,0))
                        counters = values["underflows"], values["dropped"]
                        self.previous["airplay"] = counters
                        if full:
                            extra.append(dict(event="airplayBuffer", **values))
                        elif any(n and n != old for n,old in zip(counters, previous)):
                            extra.append(dict(event="airplayBuffer", reason="drop"))
                        elif values["queueDeviationMs"] >= 80:
                            extra.append(dict(event="airplayBuffer", reason="queueDeviation"))
                except (ImportError, OSError, TypeError, KeyError, ValueError, AttributeError, OverflowError):
                    pass
            env = self.previous.get("environment", {})
            if full and start and env:
                extra.append(dict(event="environment", **env))
            if full:
                for row in extra:
                    row["time"] = round(time.time()*1000)
            rows.extend(extra)
            if not full and env.get("sdkVersion"):
                for row in rows:
                    row["sdkMajor"] = env["sdkVersion"]
            version = packet.get("version")
            if isinstance(version, str) and re.fullmatch(r"[0-9.]{1,24}", version):
                for row in rows:
                    row["version"] = version
            # Probes above never hold a write lock. Recheck consent under the
            # same transaction as the write, including after a mode change.
            with db:
                db.execute("BEGIN IMMEDIATE")
                if not allowed(db, scope, epoch):
                    return False
                if start:
                    db.execute("DELETE FROM kv WHERE k='analytics'")
                append(db, date.today(), rows)
                delivery = None
                if self.path == user_data.DB and (start or packet.get("probe")):
                    from maintenance import analytics_upload
                    delivery = analytics_upload.first_run(db, scope, version)
            if delivery:
                threading.Thread(target=analytics_upload.deliver_first_run,
                                 args=(self.path, *delivery), daemon=True).start()
            return True
