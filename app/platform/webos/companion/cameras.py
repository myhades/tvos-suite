"""Camera feed lifetime and snapshot ordering for one companion pairing."""
import base64
import os
import secrets
import shutil
import threading
import time
from hashlib import sha256
from http.client import HTTPException
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

MAX_SNAPSHOT = 4 * 1024 * 1024


class Cameras:
    def __init__(self, bridge):
        self.bridge = bridge
        self.lock = bridge.lock
        self.feeds = {}
        self.snapshot_cutoffs = {}
        self.retained_ids = None

    def clear(self):
        self.feeds.clear()
        self.snapshot_cutoffs.clear()
        self.retained_ids = None
        shutil.rmtree(self.bridge.directory / "camera-snapshots", ignore_errors=True)

    def retain(self, cameras):
        allowed = {c["stream"].get("mjpeg") for c in cameras if isinstance(c.get("stream"), dict)}
        self.feeds = {k: v for k, v in self.feeds.items() if v["url"] in allowed}
        # A connection timeout is not a catalog change. Only evict snapshots
        # after HA explicitly publishes the new set, including after restart.
        ids = frozenset(c["id"] for c in cameras if isinstance(c.get("id"), str))
        if ids == self.retained_ids:
            return
        for entity in self.snapshot_cutoffs.keys() - ids:
            del self.snapshot_cutoffs[entity]
        keep = {self.snapshot_key(entity) for entity in ids}
        directory = self.bridge.directory / "camera-snapshots"
        try:
            if directory.is_dir():
                for file in directory.iterdir():
                    if (len(file.name) == 64 and file.name not in keep
                            and all(ch in "0123456789abcdef" for ch in file.name)):
                        file.unlink(missing_ok=True)
        except OSError:
            return  # Retry housekeeping on the next catalog, without rejecting it.
        self.retained_ids = ids

    def snapshot_key(self, entity):
        return sha256((self.bridge.state["token"] + ":" + entity).encode()).hexdigest()

    def local_stream(self, stream):
        if not isinstance(stream, dict) or not stream.get("mjpeg"):
            return stream
        key = sha256(stream["mjpeg"].encode()).hexdigest()
        return {"transport": "local-jpeg", "url": f"http://127.0.0.1:{self.bridge.local_port}/ui/live/{key}"}

    def read_feed(self, key, feed):
        # Keep just the newest JPEG in memory. An abandoned view stops pulling
        # frames, so it cannot leave a permanent camera session on HA.
        try:
            request = Request(feed["url"], headers={"Accept": "multipart/x-mixed-replace"})
            with urlopen(request, timeout=16) as response:
                while not self.bridge.closed.is_set():
                    if response.readline(64).strip() != b"--frame":
                        break
                    if response.readline(64).strip() != b"Content-Type: image/jpeg":
                        break
                    size = int(response.readline(64).split(b":", 1)[-1])
                    if not 4 <= size <= MAX_SNAPSHOT or response.readline(4).strip():
                        break
                    frame = response.read(size)
                    if not frame.startswith(b"\xff\xd8") or not frame.endswith(b"\xff\xd9") or response.read(2) != b"\r\n":
                        break
                    with self.lock:
                        if self.feeds.get(key) is not feed or time.monotonic() > feed["expires"]:
                            break
                        feed.update(frame=frame, timestamp=time.time_ns() // 1_000_000,
                                    received=time.monotonic())
                        self.lock.notify_all()
        except (OSError, HTTPException, ValueError):
            pass
        finally:
            with self.lock:
                if self.feeds.get(key) is feed:
                    del self.feeds[key]
                self.lock.notify_all()

    def live_frame(self, path):
        # Accept only feeds provisioned in the current authenticated catalog.
        camera = next((c for c in (self.bridge.catalog or {}).get("cameras", [])
                       if isinstance(c.get("stream"), dict) and c["stream"].get("mjpeg")
                       and urlsplit(self.local_stream(c["stream"])["url"]).path == path), None)
        if not camera:
            return 404, {}
        key = path.split("/")[-1]
        feed = self.feeds.get(key)
        if not feed:
            feed = {"url": camera["stream"]["mjpeg"], "expires": time.monotonic() + 16}
            self.feeds[key] = feed
            threading.Thread(target=self.read_feed, args=(key, feed), daemon=True).start()
        self.lock.wait_for(lambda: self.feeds.get(key) is not feed or self.bridge.closed.is_set()
                           or time.monotonic() - feed.get("received", -10) < .6, timeout=15)
        if self.feeds.get(key) is not feed or time.monotonic() - feed.get("received", -10) >= .6:
            return 503, {}
        feed["expires"] = time.monotonic() + 1
        return 200, feed["frame"]

    def camera_snapshot(self, entity):
        camera = next((row for row in (self.bridge.display_catalog() or {}).get("cameras", []) if row["id"] == entity), None)
        if not camera:
            return None, ""
        key = self.snapshot_key(entity)
        return self.bridge.directory / "camera-snapshots" / key, camera.get("image", "")

    def snapshot_info(self, entity, file):
        try:
            timestamp = file.stat().st_mtime_ns // 1_000_000 if file else 0
        except OSError:
            timestamp = 0
        if not timestamp:
            return {}
        return {"timestamp": timestamp, "url": f"http://127.0.0.1:{self.bridge.local_port}/snapshots/{entity}/{timestamp}"}

    def write_snapshot(self, entity, file, picture, timestamp):
        if timestamp <= self.snapshot_cutoffs.get(entity, 0):
            return {}
        existing = self.snapshot_info(entity, file)
        if existing.get("timestamp", 0) >= timestamp:
            return existing
        file.parent.mkdir(mode=0o700, exist_ok=True)
        temporary = file.with_suffix("." + secrets.token_hex(6))
        try:
            temporary.write_bytes(picture)
            ns = timestamp * 1_000_000
            os.utime(temporary, ns=(ns, ns))
            temporary.replace(file)
        finally:
            temporary.unlink(missing_ok=True)
        return self.snapshot_info(entity, file)

    def cache_live_snapshot(self, entity, data):
        timestamp = data.get("timestamp")
        now = time.time_ns() // 1_000_000
        if type(timestamp) is not int or not 0 < timestamp <= now:
            raise ValueError("invalid camera frame time")
        picture = base64.b64decode(data["jpeg"], validate=True)
        if not 4 <= len(picture) <= MAX_SNAPSHOT or not picture.startswith(b"\xff\xd8"):
            raise ValueError("invalid camera JPEG")
        with self.lock:
            file, _ = self.camera_snapshot(entity)
            if not file:
                return 404, {"error": "camera_unavailable"}
            try:
                return 200, self.write_snapshot(entity, file, picture, timestamp)
            except OSError:
                return 500, {"error": "save_failed"}

    def refresh_snapshot(self, entity):
        requested = time.time_ns() // 1_000_000
        with self.lock:
            file, source = self.camera_snapshot(entity)
        try:
            if not file or urlsplit(source).scheme not in {"http", "https"}:
                return 200, self.snapshot_info(entity, file)
            with urlopen(source, timeout=4) as response:
                picture = response.read(MAX_SNAPSHOT + 1)
            if len(picture) > MAX_SNAPSHOT or not picture.startswith((b"\xff\xd8", b"\x89PNG\r\n\x1a\n")):
                return 200, self.snapshot_info(entity, file)
            with self.lock:
                if self.camera_snapshot(entity) != (file, source):
                    return 200, {}
                return 200, self.write_snapshot(entity, file, picture, requested)
        except (HTTPException, OSError, ValueError):
            return 200, self.snapshot_info(entity, file)

    def route(self, method, path, data):
        if method == "GET" and path.startswith("/ui/live/"):
            with self.lock:
                return self.live_frame(path)
        if method == "POST" and path.startswith("/ui/camera-snapshot/"):
            entity = path.rsplit("/", 1)[-1]
            if data.get("clear") is True:
                with self.lock:
                    file, _ = self.camera_snapshot(entity)
                    if not file:
                        return 404, {"error": "camera_unavailable"}
                    self.snapshot_cutoffs[entity] = time.time_ns() // 1_000_000
                    file.unlink(missing_ok=True)
                    return 200, {}
            if data.get("capture") is True:
                with self.lock:
                    file, _ = self.camera_snapshot(entity)
                    camera = next((c for c in (self.bridge.catalog or {}).get("cameras", []) if c["id"] == entity), {})
                    stream = camera.get("stream")
                    url = stream.get("mjpeg") if isinstance(stream, dict) else None
                    feed = self.feeds.get(sha256(url.encode()).hexdigest()) if url else None
                    if file and feed and "frame" in feed:
                        return 200, self.write_snapshot(entity, file, feed["frame"], feed["timestamp"])
                    return 200, self.snapshot_info(entity, file)
            if "jpeg" in data:
                return self.cache_live_snapshot(entity, data)
            return self.refresh_snapshot(entity)
        return None

    def cached(self, method, path):
        if method == "GET" and path.startswith("/ui/camera-snapshot/"):
            entity = path.rsplit("/", 1)[-1]
            return 200, self.snapshot_info(entity, self.camera_snapshot(entity)[0])
        if method == "GET" and path.startswith("/snapshots/"):
            parts = path.split("/")
            file = self.camera_snapshot(parts[2])[0] if len(parts) == 4 else None
            try:
                if file:
                    return 200, file.read_bytes()
            except OSError:
                pass
            return 404, {"error": "snapshot_unavailable"}
        return None
