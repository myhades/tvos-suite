"""Local companion receiver shared by the webOS shell and desktop preview."""
import base64
from collections import deque
import json
import os
from pathlib import Path
import secrets
import shutil
import ssl
import subprocess
import threading
import time
import uuid
from xml.sax.saxutils import escape

from .cameras import Cameras
from .discovery import DISCOVERY_TYPE, Discovery
from launcher_http import BridgeServer, handler

PORT = 47990
UI_PORT = 47991
PAIRING_SECONDS = 60
ACTION_POLL_SECONDS = 20
SCENE_TIMEOUT = 5
CONTACT_TIMEOUT = ACTION_POLL_SECONDS + 5


class Bridge:
    def __init__(self, directory, name, port=PORT, ui_port=UI_PORT, bind="0.0.0.0"):
        self.directory = Path(directory)
        self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.state_path = self.directory / "device.json"
        if self.state_path.exists():
            self.state = json.loads(self.state_path.read_text(encoding="utf-8"))
        else:
            self.state = {"id": str(uuid.uuid4()), "token": ""}
            self.save()
        self.name = name
        self.bind = bind
        self.enabled = self.state.get("enabled", True)
        self.discovery = self.state.get("discovery", True)
        self.port = self.state.get("port", port)
        self.network = None
        self.tls = None
        self.lock = threading.Condition()
        self.pairing = None
        self.replacement = None
        self.next_pair = 0
        self.catalog = None
        self.cameras = Cameras(self)
        self.ring = None
        self.visible_notice = ""
        self.notice_seen = 0
        self.notice_dir = None
        self.connected_until = 0
        self.events = deque(maxlen=16)
        self.actions = deque(maxlen=16)
        self.scene_results = {}
        self.images = {}
        self.closed = threading.Event()
        self.local_port = ui_port
        if self.enabled:
            try:
                self.network = self.prepare_network(self.port)
                self.port = self.network.server_port
                self.start(self.network)
            except (OSError, subprocess.SubprocessError) as error:
                print(f"tvOS Suite companion listener unavailable: {error}", flush=True)
        self.discovery_thread = None
        if bind != "127.0.0.1":
            self.discovery_thread = threading.Thread(target=Discovery(self).discovery_loop, daemon=True)
            self.discovery_thread.start()

    @staticmethod
    def start(server):
        threading.Thread(target=server.serve_forever, daemon=True).start()

    @staticmethod
    def stop(server):
        server.shutdown()
        server.server_close()

    def prepare_network(self, port):
        if self.tls is None:
            self.tls = self.tls_context()
        return BridgeServer((self.bind, port), handler(self, local=False))

    def set_network(self, field, value):
        if field not in ("enabled", "discovery", "port"):
            return 400, {"error": "invalid_setting"}
        if field == "port":
            if type(value) is not int or not 1024 <= value <= 65535 or value == self.local_port:
                return 400, {"error": "invalid_port"}
        elif type(value) is not bool:
            return 400, {"error": "invalid_setting"}

        next_settings = {"enabled": self.enabled, "discovery": self.discovery, "port": self.port}
        next_settings[field] = value
        replacing = (next_settings["enabled"] != bool(self.network)
                     or next_settings["enabled"] and next_settings["port"] != self.port)
        candidate = None
        if replacing and next_settings["enabled"]:
            try:
                candidate = self.prepare_network(next_settings["port"])
            except (OSError, subprocess.SubprocessError):
                return 409, {"error": "port_unavailable"}

        previous = self.state
        self.state = {**previous, **next_settings}
        if not next_settings["enabled"]:
            self.state["token"] = ""
            self.state.pop("catalog", None)
        try:
            self.save()
        except OSError:
            self.state = previous
            if candidate:
                candidate.server_close()
            return 500, {"error": "save_failed"}

        self.enabled, self.discovery, self.port = (next_settings[k] for k in ("enabled", "discovery", "port"))
        if not self.enabled:
            self.clear_session()
        if replacing:
            old, self.network = self.network, candidate
            self.connected_until = 0
            self.lock.notify_all()
            if candidate:
                self.start(candidate)
            if old:
                self.stop(old)
        return 200, {"settings": self.settings()}

    def clear_session(self):
        self.replacement = None
        self.pairing = None
        self.catalog = None
        self.connected_until = 0
        self.cameras.clear()
        self.ring = None
        self.notice_visibility("")
        self.actions.clear()
        self.scene_results.clear()
        self.events.clear()
        self.images.clear()
        self.lock.notify_all()

    def revoke_pairing(self):
        previous = self.state
        self.state = {**previous, "token": ""}
        self.state.pop("catalog", None)
        try:
            self.save()
        except OSError:
            self.state = previous
            return False
        self.clear_session()
        return True

    def remember_catalog(self, catalog, replacement=None):
        # Only persist presentation data. Camera URLs contain capabilities, and
        # power changes must not rewrite the device file on every state event.
        def summary(row):
            return {"id": row["id"], "title": row.get("title", row["id"])}
        cached = {"scenes": [summary(row) for row in catalog["scenes"]], "cameras": [
            {**summary(row), "stream": "", "accessories": [
                {**summary(item), "type": item.get("type", "switch"), "on": None}
                for item in row.get("accessories", [])]}
            for row in catalog["cameras"]]}
        if replacement or self.state.get("catalog") != cached:
            previous = self.state
            self.state = {**previous, "catalog": cached, "token": replacement or previous["token"]}
            try:
                self.save()
            except OSError:
                self.state = previous
                if replacement:
                    raise

    def display_catalog(self):
        if not self.enabled or not self.state["token"]:
            return None
        return self.catalog if self.catalog is not None else self.state.get("catalog")

    def local_catalog(self):
        catalog = self.display_catalog()
        if not catalog:
            return catalog
        return {**catalog, "cameras": [
            {**row, "stream": self.cameras.local_stream(row.get("stream"))}
            for row in catalog["cameras"]]}

    def settings(self):
        privacy = Path("/var/lib/tvos-suite/privacy")
        return {"enabled": self.enabled, "discovery": self.discovery, "port": self.port,
                "systemHome": not (self.directory.parent / "shell/selection.json").exists(),
                "privacyEnabled": (privacy / "enabled").is_file() and not (privacy / "DISABLE").exists(),
                "connected": bool(self.state["token"] and self.network and time.monotonic() < self.connected_until),
                "paired": bool(self.state["token"]), "listening": self.network is not None}

    def save(self):
        temporary = self.state_path.with_suffix(".tmp")
        fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as state:
            json.dump(self.state, state)
        temporary.replace(self.state_path)

    def tls_context(self):
        key, cert = (self.directory / name for name in ("key.pem", "certificate.pem"))
        if not key.exists() or not cert.exists():
            openssl = os.environ.get("TVOS_SUITE_OPENSSL") or shutil.which("openssl")
            if not openssl and os.name == "nt":
                openssl = str(Path(os.environ.get("ProgramFiles", r"C:\Program Files"))
                              / "Git/usr/bin/openssl.exe")
            subprocess.run(
                [openssl or "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                 "-subj", "/CN=tvOS Suite", "-days", "3650", "-keyout", str(key), "-out", str(cert)],
                check=True, capture_output=True, timeout=30,
                creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0,
            )
            key.chmod(0o600)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(cert, key)
        return context

    def close(self):
        self.closed.set()
        with self.lock:
            self.lock.notify_all()
        if self.network:
            self.stop(self.network)
        if self.discovery_thread:
            self.discovery_thread.join(timeout=1)

    def notice_visibility(self, event_id, mode="text"):
        if mode not in ("text", "door", "full"):
            raise ValueError("invalid notice mode")
        if not isinstance(event_id, str) or (event_id and (
                len(event_id) > 32 or any(ch not in "0123456789abcdef" for ch in event_id))):
            raise ValueError("invalid notice")
        old = self.visible_notice
        if self.ring and old == self.ring["id"] and event_id != old:
            self.ring = None
        self.visible_notice = event_id
        self.notice_seen = time.monotonic()
        if not self.notice_dir:
            return
        marker = self.notice_dir / "notice-active"
        try:
            if old and old != event_id:
                for command in (self.notice_dir / "commands").glob(old + ".*.notice-key"):
                    command.unlink(missing_ok=True)
            if not event_id:
                marker.unlink(missing_ok=True)
            else:
                temp = marker.with_suffix(".new")
                temp.write_text(event_id + ":" + mode, encoding="ascii")
                temp.replace(marker)
        except OSError:
            # The input service may not yet have created its volatile directory.
            pass

    def authorized(self, auth, path="", method=""):
        pending = self.replacement
        if (method == "POST" and path == "/v1/config" and pending and time.monotonic() < pending[1]
                and secrets.compare_digest(auth, "Bearer " + pending[0])):
            return True
        token = self.state["token"]
        return bool(token and secrets.compare_digest(auth, "Bearer " + token))

    def route(self, local, method, path, data, auth, server=None):
        if local:
            camera_reply = self.cameras.route(method, path, data)
            if camera_reply is not None:
                return camera_reply
        with self.lock:
            now = time.monotonic()
            if self.pairing and self.pairing["expires"] <= now:
                self.pairing = None
            expired = [key for key, (_, until) in self.images.items() if until <= now]
            for key in expired:
                del self.images[key]
            if local:
                return self.ui(method, path, data)
            if not self.enabled or (server is not None and server is not self.network):
                return 503, {"error": "integration_disabled"}
            if method == "GET" and path == "/upnp.xml":
                return 200, (f'<root xmlns="urn:schemas-upnp-org:device-1-0"><specVersion><major>1</major>'
                             f'<minor>0</minor></specVersion><device><deviceType>{DISCOVERY_TYPE}</deviceType>'
                             f'<friendlyName>{escape(self.name)}</friendlyName><manufacturer>tvOS Suite</manufacturer>'
                             f'<modelName>tvOS Suite</modelName><UDN>uuid:{self.state["id"]}</UDN></device></root>').encode()
            if method == "GET" and path == "/v1/info":
                return 200, {"id": self.state["id"], "name": self.name, "protocol": 1}
            if method == "POST" and path == "/v1/pair":
                if self.pairing or now < self.next_pair:
                    return 409, {"error": "pairing_busy"}
                self.next_pair = now + 10
                self.pairing = {"id": secrets.token_urlsafe(24), "code": f"{secrets.randbelow(1000000):06d}",
                                "expires": now + PAIRING_SECONDS, "tries": 0}
                return 200, {"id": self.pairing["id"], "expiresIn": PAIRING_SECONDS}
            if method == "POST" and path in ("/v1/pair/confirm", "/v1/pair/cancel"):
                if not self.pairing or data.get("id") != self.pairing["id"]:
                    return 410, {"error": "pairing_expired"}
                if path.endswith("/cancel"):
                    self.pairing = None
                    return 200, {}
                if not secrets.compare_digest(str(data.get("code", "")), self.pairing["code"]):
                    self.pairing["tries"] += 1
                    if self.pairing["tries"] >= 5:
                        self.pairing = None
                    return 403, {"error": "invalid_code"}
                self.pairing = None
                # A code authorizes only the first catalog. Keep any working
                # pairing until HA finishes creating and setting up the entry.
                self.replacement = (secrets.token_urlsafe(32), now + 120)
                return 200, {"token": self.replacement[0]}
            token = self.state["token"]
            if not self.authorized(auth, path, method):
                return 401, {"error": "not_paired"}
            if method == "POST" and path == "/v1/unpair":
                return (200, {}) if self.revoke_pairing() else (500, {"error": "save_failed"})
            if method == "POST" and path == "/v1/scene-result":
                key = data.get("request_id")
                if not isinstance(key, str) or type(data.get("ok")) is not bool:
                    return 400, {"error": "invalid_result"}
                if key in self.scene_results and self.scene_results[key] is None:
                    self.scene_results[key] = data["ok"]
                    self.lock.notify_all()
                return 200, {}
            if method == "GET" and path == "/v1/actions":
                # The HA listener republishes its catalog when its long poll fails.
                # A receiver restart can preserve pairing without interrupting the listener.
                if self.catalog is None:
                    return 409, {"error": "catalog_required"}
                listener = self.network
                self.connected_until = now + CONTACT_TIMEOUT
                self.lock.wait_for(lambda: self.actions or self.closed.is_set()
                                   or self.network is not listener or self.state["token"] != token,
                                   timeout=ACTION_POLL_SECONDS)
                if self.network is not listener:
                    return 503, {"error": "listener_changed"}
                if self.state["token"] != token:
                    return 401, {"error": "not_paired"}
                return 200, {"actions": self.take(self.actions)}
            if method == "POST" and path == "/v1/config":
                scenes, cameras = data["scenes"], data["cameras"]
                if not isinstance(scenes, list) or not isinstance(cameras, list):
                    raise ValueError("invalid catalog")
                catalog = {"scenes": scenes, "cameras": cameras}
                replacement = None if self.authorized(auth) else self.replacement[0]
                try:
                    self.remember_catalog(catalog, replacement)
                except OSError:
                    return 500, {"error": "save_failed"}
                if replacement:
                    self.clear_session()
                # Only the device list survives a disconnect. Never replay old weather.
                environment = data.get("environment")
                if isinstance(environment, dict):
                    catalog["environment"] = {key: environment[key] for key in
                                              ("weather", "hemisphere", "sunrise", "sunset") if key in environment}
                self.catalog = catalog
                self.cameras.retain(cameras)
                self.lock.notify_all()
                self.connected_until = now + CONTACT_TIMEOUT
                return 200, {}
            if method == "POST" and path == "/v1/notify":
                title = data.get("title", "")
                content = data.get("content", "")
                icon = data.get("icon", "")
                duration = data.get("duration", 10)
                multiline = data.get("multiline", False)
                if (not all(isinstance(s, str) for s in (content, icon, title)) or not title.strip()
                        or type(duration) is not int or not 1 <= duration <= 300 or not isinstance(multiline, bool)):
                    return 400, {"error": "invalid_notification"}
                self.events.append((now + duration, {
                    "type": "notification", "id": secrets.token_hex(16),
                    "title": " ".join(title.split())[:128], "content": content.strip()[:512],
                    "icon": icon.strip()[:80], "duration": duration, "multiline": multiline,
                }))
                return 200, {}
            if method == "POST" and path in ("/v1/doorbell", "/v1/doorbell/renew"):
                duration = data.get("duration", 30)
                if type(duration) is not int or not 1 <= duration <= 300:
                    return 400, {"error": "invalid_duration"}
                camera_id = data.get("camera_id")
                if path.endswith("/renew"):
                    ring = self.ring
                    if not ring or not camera_id or ring["camera_id"] != camera_id:
                        return 200, {"renewed": False}
                    visible = self.visible_notice == ring["id"] and now - self.notice_seen < 2
                    if not visible and now > ring["queued_until"]:
                        return 200, {"renewed": False}
                    self.events.append((now + 2, {"type": "doorbellRenew", "id": ring["id"], "cameraId": camera_id,
                                                  "duration": duration}))
                    return 200, {"renewed": True}
                image = base64.b64decode(data["snapshot"], validate=True)
                if not image.startswith((b"\xff\xd8", b"\x89PNG")):
                    raise ValueError("invalid snapshot")
                event_id = secrets.token_hex(16)
                self.images[event_id] = (image, now + 45)
                if len(self.images) > 8:
                    self.images.pop(next(iter(self.images)))
                event = {"type": "doorbell", "id": event_id, "cameraId": camera_id, "name": data["name"], "duration": duration,
                         "thumbnail": f"http://127.0.0.1:{self.local_port}/images/{event_id}",
                         "stream": self.cameras.local_stream(data["stream"])}
                self.ring = {"id": event_id, "camera_id": camera_id, "queued_until": now + 1}
                self.events.append((now + 10, event))
                return 200, {}
        return 404, {"error": "not_found"}

    @staticmethod
    def take(queue):
        now = time.monotonic()
        items = [item for expires, item in queue if expires > now]
        queue.clear()
        return items

    def ui(self, method, path, data):
        if method == "POST" and path == "/ui/notice":
            self.notice_visibility(data["id"], data.get("mode", "text"))
            return 200, {}
        cached = self.cameras.cached(method, path)
        if cached is not None:
            return cached
        if method == "GET" and path == "/ui":
            pairing = None
            if self.pairing:
                pairing = {
                    "id": self.pairing["id"],
                    "code": self.pairing["code"],
                    "remainingMs": max(0, round((self.pairing["expires"] - time.monotonic()) * 1000)),
                }
            return 200, {"pairing": pairing, "catalog": self.local_catalog(), "events": self.take(self.events),
                         "settings": self.settings()}
        if method == "POST" and path == "/ui/settings":
            return self.set_network(data.get("field"), data.get("value"))
        if method == "POST" and path == "/ui/unpair":
            if not self.revoke_pairing():
                return 500, {"error": "save_failed"}
            return 200, {"settings": self.settings()}
        if method == "GET" and path.startswith("/images/") and path.rsplit("/", 1)[-1] in self.images:
            return 200, self.images[path.rsplit("/", 1)[-1]][0]
        if method == "POST" and path == "/ui/cancel":
            if self.pairing and self.pairing["id"] == data.get("id"):
                self.pairing = None
            return 200, {}
        if method == "POST" and path in ("/ui/scene", "/ui/accessory") and not self.settings()["connected"]:
            return 503, {"error": "not_connected"}
        if method == "POST" and path == "/ui/scene":
            entity = data.get("id")
            if self.catalog and any(row["id"] == entity for row in self.catalog["scenes"]):
                key = uuid.uuid4().hex
                self.scene_results[key] = None
                self.actions.append((time.monotonic() + SCENE_TIMEOUT,
                                     {"type": "scene", "entity_id": entity, "request_id": key}))
                self.lock.notify_all()
                # Release the condition while HA executes. Late replies cannot complete a retry.
                self.lock.wait_for(lambda: self.scene_results.get(key, False) is not None
                                   or self.closed.is_set(), timeout=SCENE_TIMEOUT)
                result = self.scene_results.pop(key, None)
                if result is None:
                    return 504, {"error": "scene_timeout"}
                return 200, {"ok": result}
            return 404, {"error": "scene_not_exposed"}
        if method == "POST" and path == "/ui/accessory":
            camera_id, entity = data.get("camera_id"), data.get("id")
            camera = next((row for row in (self.catalog or {}).get("cameras", [])
                           if row["id"] == camera_id), None)
            if camera and any(row["id"] == entity and type(row.get("on")) is bool
                              for row in camera.get("accessories", [])):
                self.actions.append((time.monotonic() + 12, {
                    "type": "accessory", "camera_id": camera_id, "entity_id": entity,
                }))
                self.lock.notify_all()
                return 200, {}
            return 404, {"error": "accessory_unavailable"}
        return 404, {"error": "not_found"}
