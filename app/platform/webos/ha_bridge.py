"""Local companion receiver shared by the webOS shell and desktop preview."""
import base64
from collections import deque
from hashlib import sha256
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import ssl
import sys
from xml.sax.saxutils import escape
import subprocess
import threading
import time
from urllib.parse import urlsplit
from urllib.request import Request, urlopen
import uuid

PORT = 47990
UI_PORT = 47991
DISCOVERY_TYPE = "urn:tvos-suite:device:Launcher:1"
DISCOVERY_GROUP = ("239.255.255.250", 1900)
MAX_BODY = 6 * 1024 * 1024
MAX_SNAPSHOT = 4 * 1024 * 1024
PAIRING_SECONDS = 60
ACTION_POLL_SECONDS = 20
SCENE_TIMEOUT = 5
CONTACT_TIMEOUT = ACTION_POLL_SECONDS + 5


class BridgeServer(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        if not isinstance(sys.exc_info()[1], OSError):
            super().handle_error(request, client_address)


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
        self.next_pair = 0
        self.catalog = None
        self.feeds = {}
        self.snapshot_cutoffs = {}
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
        self.local = BridgeServer(("127.0.0.1", ui_port), self.handler(local=True))
        self.local_port = self.local.server_port
        if self.enabled:
            try:
                self.network = self.prepare_network(self.port)
                self.port = self.network.server_port
                self.start(self.network)
            except (OSError, subprocess.SubprocessError) as error:
                print(f"tvOS Suite companion listener unavailable: {error}", flush=True)
        self.start(self.local)
        self.discovery_thread = None
        if bind != "127.0.0.1":
            self.discovery_thread = threading.Thread(target=self.discovery_loop, daemon=True)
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
        return BridgeServer((self.bind, port), self.handler(local=False))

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
        self.pairing = None
        self.catalog = None
        self.connected_until = 0
        self.feeds.clear()
        self.snapshot_cutoffs.clear()
        self.ring = None
        self.notice_visibility("")
        self.actions.clear()
        self.scene_results.clear()
        self.events.clear()
        self.images.clear()
        shutil.rmtree(self.directory / "camera-snapshots", ignore_errors=True)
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

    def remember_catalog(self, catalog):
        # Only persist presentation data. Camera URLs contain capabilities, and
        # power changes must not rewrite the device file on every state event.
        def summary(row):
            return {"id": row["id"], "title": row.get("title", row["id"])}
        cached = {"scenes": [summary(row) for row in catalog["scenes"]], "cameras": [
            {**summary(row), "stream": "", "accessories": [
                {**summary(item), "type": item.get("type", "switch"), "on": None}
                for item in row.get("accessories", [])]}
            for row in catalog["cameras"]]}
        if self.state.get("catalog") != cached:
            previous = self.state
            self.state = {**previous, "catalog": cached}
            try:
                self.save()
            except OSError:
                self.state = previous

    def display_catalog(self):
        if not self.enabled or not self.state["token"]:
            return None
        return self.catalog if self.catalog is not None else self.state.get("catalog")

    def local_stream(self, stream):
        if not isinstance(stream, dict) or not stream.get("mjpeg"):
            return stream
        key = sha256(stream["mjpeg"].encode()).hexdigest()
        return {"transport": "local-jpeg", "url": f"http://127.0.0.1:{self.local_port}/ui/live/{key}"}

    def local_catalog(self):
        catalog = self.display_catalog()
        if not catalog:
            return catalog
        return {**catalog, "cameras": [
            {**row, "stream": self.local_stream(row.get("stream"))}
            for row in catalog["cameras"]]}

    def read_feed(self, key, feed):
        # Keep just the newest JPEG in memory. An abandoned view stops pulling
        # frames, so it cannot leave a permanent camera session on HA.
        try:
            request = Request(feed["url"], headers={"Accept": "multipart/x-mixed-replace"})
            with urlopen(request, timeout=16) as response:
                while not self.closed.is_set():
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
        camera = next((c for c in (self.catalog or {}).get("cameras", [])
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
        self.lock.wait_for(lambda: self.feeds.get(key) is not feed or self.closed.is_set()
                           or time.monotonic() - feed.get("received", -10) < .6, timeout=15)
        if self.feeds.get(key) is not feed or time.monotonic() - feed.get("received", -10) >= .6:
            return 503, {}
        feed["expires"] = time.monotonic() + 1
        return 200, feed["frame"]

    def settings(self):
        privacy = Path("/var/lib/tvos-suite/privacy")
        return {"enabled": self.enabled, "discovery": self.discovery, "port": self.port,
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
        self.stop(self.local)
        if self.network:
            self.stop(self.network)
        if self.discovery_thread:
            self.discovery_thread.join(timeout=1)

    def discovery_loop(self):
        while not self.closed.is_set():
            self.discover()
            self.closed.wait(5)

    def discover(self):
        """Answer directed and multicast SSDP search for the launcher."""
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP) as listener:
                listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                listener.bind(("", DISCOVERY_GROUP[1]))
                listener.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                                    socket.inet_aton(DISCOVERY_GROUP[0]) + socket.inet_aton("0.0.0.0"))
                listener.settimeout(0.4)
                next_announce = 0
                advertised = 0
                while not self.closed.is_set():
                    with self.lock:
                        active_port = self.port if self.enabled and self.discovery and self.network else 0
                    if advertised != active_port or active_port and time.monotonic() >= next_announce:
                        if advertised and advertised != active_port:
                            self.announce(listener, advertised, "ssdp:byebye")
                        if active_port:
                            self.announce(listener, active_port, "ssdp:alive")
                        advertised = active_port
                        next_announce = time.monotonic() + 60
                    try:
                        packet, address = listener.recvfrom(4096)
                    except socket.timeout:
                        continue
                    if not active_port or not packet.startswith(b"M-SEARCH "):
                        continue
                    headers = dict((key.strip().lower(), value.strip()) for line in
                                   packet.decode("ascii", "ignore").splitlines()[1:] if ":" in line
                                   for key, value in [line.split(":", 1)])
                    if headers.get("st") not in (DISCOVERY_TYPE, "ssdp:all", "upnp:rootdevice"):
                        continue
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
                        route.connect(address)
                        host = route.getsockname()[0]
                    response = "\r\n".join((
                        "HTTP/1.1 200 OK", "CACHE-CONTROL: max-age=120", "EXT:",
                        f"LOCATION: http://{host}:{active_port}/upnp.xml",
                        "SERVER: tvOS-Suite/1 UPnP/1.1", f"ST: {DISCOVERY_TYPE}",
                        f"USN: uuid:{self.state['id']}::{DISCOVERY_TYPE}", "", "",
                    ))
                    listener.sendto(response.encode("ascii"), address)
                if advertised:
                    self.announce(listener, advertised, "ssdp:byebye")
        except OSError as error:
            if not self.closed.is_set():
                print(f"tvOS Suite SSDP unavailable: {error}", flush=True)

    def announce(self, listener, port, state):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
            route.connect(DISCOVERY_GROUP)
            host = route.getsockname()[0]
        message = "\r\n".join((
            "NOTIFY * HTTP/1.1", "HOST: 239.255.255.250:1900", "CACHE-CONTROL: max-age=180",
            f"LOCATION: http://{host}:{port}/upnp.xml", "SERVER: tvOS-Suite/1 UPnP/1.1",
            f"NT: {DISCOVERY_TYPE}", f"NTS: {state}",
            f"USN: uuid:{self.state['id']}::{DISCOVERY_TYPE}", "", "",
        ))
        listener.sendto(message.encode("ascii"), DISCOVERY_GROUP)

    def handler(self, local):
        bridge = self

        class Handler(BaseHTTPRequestHandler):
            def setup(self):
                self.request.settimeout(8)
                # SSDP clients can fetch only the public UPnP description in plaintext.
                self.description_only = False
                if not local:
                    first = self.request.recv(1, socket.MSG_PEEK)
                    if not first:
                        raise ConnectionResetError
                    if first == b"\x16":
                        self.request = bridge.tls.wrap_socket(self.request, server_side=True)
                    else:
                        self.description_only = True
                super().setup()

            def log_message(self, *_):
                pass

            def do_GET(self):
                self.dispatch()

            def do_POST(self):
                self.dispatch()

            def dispatch(self):
                path = urlsplit(self.path).path
                if self.description_only and (self.command != "GET" or path != "/upnp.xml"):
                    self.reply(403, {"error": "https_required"})
                    return
                if local:
                    host = self.headers.get("Host", "")
                    if host != f"127.0.0.1:{bridge.local_port}" or self.headers.get("Origin"):
                        self.reply(403, {"error": "local_only"})
                        return
                try:
                    data = {}
                    auth = self.headers.get("Authorization", "")
                    public = {"/v1/info", "/upnp.xml", "/v1/pair", "/v1/pair/confirm", "/v1/pair/cancel"}
                    if not local and path not in public and not bridge.authorized(auth):
                        self.reply(401, {"error": "not_paired"})
                        return
                    if self.command == "POST":
                        length = int(self.headers.get("Content-Length", "0"))
                        if not 0 <= length <= MAX_BODY:
                            self.reply(413, {"error": "size"})
                            return
                        data = json.loads(self.rfile.read(length)) if length else {}
                        if not isinstance(data, dict):
                            raise ValueError("not an object")
                    status, result = bridge.route(local, self.command, path, data,
                                                  auth, self.server)
                    self.reply(status, result)
                except (ValueError, TypeError, KeyError):
                    self.reply(400, {"error": "invalid_payload"})
                except (BrokenPipeError, ConnectionResetError, TimeoutError):
                    pass

            def reply(self, status, data):
                if isinstance(data, bytes):
                    body = data
                    mime = ("text/xml" if data.startswith(b"<") else
                            "image/png" if data.startswith(b"\x89PNG") else "image/jpeg")
                else:
                    body = json.dumps(data, ensure_ascii=False).encode("utf-8")
                    mime = "application/json"
                self.send_response(status)
                self.send_header("Content-Type", mime)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(body)

        return Handler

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

    def authorized(self, auth):
        token = self.state["token"]
        return bool(token and secrets.compare_digest(auth, "Bearer " + token))

    def camera_snapshot(self, entity):
        camera = next((row for row in (self.display_catalog() or {}).get("cameras", []) if row["id"] == entity), None)
        if not camera:
            return None, ""
        key = sha256((self.state["token"] + ":" + entity).encode()).hexdigest()
        return self.directory / "camera-snapshots" / key, camera.get("image", "")

    def snapshot_info(self, entity, file):
        try:
            timestamp = file.stat().st_mtime_ns // 1_000_000 if file else 0
        except OSError:
            timestamp = 0
        if not timestamp:
            return {}
        return {"timestamp": timestamp, "url": f"http://127.0.0.1:{self.local_port}/snapshots/{entity}/{timestamp}"}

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

    def route(self, local, method, path, data, auth, server=None):
        if local and self.notice_dir and method == "POST" and path in ("/ui/maintenance/prepare", "/ui/maintenance"):
            from maintenance import gateway
            return gateway.dispatch(self, path, data)
        if local and method == "POST" and path == "/ui/privacy":
            if type(data.get("enabled")) is not bool:
                return 400, {"error": "invalid_setting"}
            action = "enable" if data["enabled"] else "disable"
            try:
                subprocess.run([sys.executable, "/var/lib/tvos-suite/privacy/device_privacy.py", action],
                               stdin=subprocess.DEVNULL, check=True, timeout=100)
            except (OSError, subprocess.SubprocessError):
                return 503, {"error": "privacy_unavailable"}
            return 200, {"settings": self.settings()}
        if local and method == "GET" and path.startswith("/ui/live/"):
            with self.lock:
                return self.live_frame(path)
        if local and method == "POST" and path.startswith("/ui/camera-snapshot/"):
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
                    camera = next((c for c in (self.catalog or {}).get("cameras", []) if c["id"] == entity), {})
                    stream = camera.get("stream")
                    url = stream.get("mjpeg") if isinstance(stream, dict) else None
                    feed = self.feeds.get(sha256(url.encode()).hexdigest()) if url else None
                    if file and feed and "frame" in feed:
                        return 200, self.write_snapshot(entity, file, feed["frame"], feed["timestamp"])
                    return 200, self.snapshot_info(entity, file)
            if "jpeg" in data:
                return self.cache_live_snapshot(entity, data)
            return self.refresh_snapshot(entity)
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
                previous = self.state
                self.state = {**previous, "token": secrets.token_urlsafe(32)}
                self.state.pop("catalog", None)
                try:
                    self.save()
                except OSError:
                    self.state = previous
                    return 500, {"error": "save_failed"}
                self.clear_session()
                return 200, {"token": self.state["token"]}
            token = self.state["token"]
            if not self.authorized(auth):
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
                self.remember_catalog(catalog)
                # Only the device list survives a disconnect. Never replay old weather.
                environment = data.get("environment")
                if isinstance(environment, dict):
                    catalog["environment"] = {key: environment[key] for key in
                                              ("weather", "hemisphere", "sunrise", "sunset") if key in environment}
                self.catalog = catalog
                allowed = {c["stream"].get("mjpeg") for c in cameras if isinstance(c.get("stream"), dict)}
                self.feeds = {k: v for k, v in self.feeds.items() if v["url"] in allowed}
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
                         "stream": self.local_stream(data["stream"])}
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
        if method == "POST" and path == "/ui/presented":
            # Only the loopback UI can acknowledge a pending first frame.
            if self.notice_dir and (self.directory.parent / "lifecycle/transaction.json").exists():
                (self.directory.parent / "lifecycle/presented").touch()
            return 200, {}
        if method == "POST" and path == "/ui/notice":
            self.notice_visibility(data["id"], data.get("mode", "text"))
            return 200, {}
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


if __name__ == "__main__":
    import argparse
    import signal

    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("--name", default="tvOS Suite")
    options = parser.parse_args()
    bridge = Bridge(options.directory, options.name)
    bridge.notice_dir = Path("/tmp/tvos-suite-app-frames")
    try:
        signal.pause()
    finally:
        bridge.close()

