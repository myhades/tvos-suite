"""Short-lived file access to the portable library, separate from the launcher API."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import errno
import json
import os
from pathlib import Path
import re
import secrets
import sys
import tempfile
import threading
import time
from urllib.parse import quote, unquote

from . import backup_archive, user_data

# The launcher runs directly from app/platform/webos.
sys.path.insert(0, str(Path(__file__).resolve().parents[3]))

FOLDERS = ("apps", "converters", "photos", "profiles", "config", "backups")
IDLE = 15 * 60
MAX_FAILURES = 5
BLOCK = 256 * 1024


def allowed(name, directory):
    if directory:
        return name in FOLDERS or re.fullmatch(r"apps/[a-zA-Z0-9_][a-zA-Z0-9_.-]*", name)
    if name.startswith("backups/"):
        return backup_archive.NAME.fullmatch(name[8:])
    return user_data.user_file(name)


def checked(root, name, directory):
    if not name:
        if directory:
            return root
        raise ValueError
    if not allowed(name, directory) or "\\" in name or ":" in name or "\x00" in name:
        raise ValueError
    path = root / name
    if path.resolve() != path or path.is_symlink() or path.is_mount():
        raise ValueError
    if path.parent != root and path.parent.is_mount():
        raise ValueError
    if path.exists() and not (path.is_dir() if directory else path.is_file() and path.stat().st_nlink == 1):
        raise ValueError
    return path


class SetupShare:
    """One listener for the setup session. The lease covers unexpected UI exits."""
    def __init__(self):
        self.server = None

    def close(self):
        if self.server:
            self.server.stop()
            self.server = None

    def update(self, address, root, enabled, renew):
        if not renew:
            self.close()
            if not enabled or not address or address == "0.0.0.0":
                return {}
            try:
                root.mkdir(parents=True, exist_ok=True)
                for folder in FOLDERS:
                    checked(root, folder, True).mkdir(exist_ok=True)
                self.server = listen(address, root)
            except (ValueError, OSError):
                return {}
        server = self.server
        if not server or server.stopped.is_set() or time.monotonic() >= server.lease:
            return {}
        server.lease = time.monotonic() + 30
        details = {"url": "http://" + server.host, "code": server.pin}
        server.deadline = time.monotonic() + IDLE
        try:
            details["keyAdded"] = checked(server.root, "config/tmdb.key", False).stat().st_size > 0
        except (ValueError, OSError):
            details["keyAdded"] = False
        return details


def listen(address, root, changed=None):
    # Bind directly to a random dynamic port. Windows may reserve entire ranges.
    for _ in range(16):
        try:
            return Server((address, 49152 + secrets.randbelow(16384)), root, changed)
        except OSError as exc:
            if exc.errno not in (errno.EADDRINUSE, errno.EACCES):
                raise
    raise OSError("No available file sharing port")


class Server(ThreadingHTTPServer):
    allow_reuse_address = False

    def __init__(self, address, root, changed=None):
        if root.resolve() != root or not root.is_dir() or root.is_mount():
            raise ValueError("Invalid library")
        self.root = root
        self.lease = float("inf")
        self.changed = changed
        self.pin = f"{secrets.randbelow(1000000):06d}"
        self.stopped = threading.Event()
        self.lock = threading.Lock()
        self.failures = 0
        self.deadline = time.monotonic() + IDLE
        locales = Path(__file__).resolve().parents[3] / "locales"
        translations = {p.stem: json.loads(p.read_bytes())["sharing"]
                        for p in locales.glob("*.json") if p.stem != "genres"}
        data = json.dumps(translations).replace("<", "\\u003c").encode()
        self.page = Path(__file__).with_name("files.html").read_bytes().replace(b"/*LOCALES*/{}", data)
        super().__init__(address, Handler)
        self.host = "%s:%d" % self.server_address
        self.timeout = 1
        threading.Thread(target=self.run, daemon=True).start()

    def run(self):
        try:
            while not self.stopped.is_set() and time.monotonic() < min(self.deadline, self.lease):
                self.handle_request()
        finally:
            self.stop()

    def stop(self):
        self.stopped.set()
        self.server_close()

    def authorize(self, pin):
        with self.lock:
            if self.stopped.is_set() or time.monotonic() >= min(self.deadline, self.lease):
                return False
            if not pin.isascii() or not secrets.compare_digest(pin, self.pin):
                self.failures += 1
                if self.failures >= MAX_FAILURES:
                    self.stop()
                    if self.changed:
                        self.changed("sharing")
                return False
            self.deadline = time.monotonic() + IDLE
            return True


class Handler(BaseHTTPRequestHandler):
    timeout = 20

    def log_message(self, *_):
        pass

    def headers_for(self, status, size, mime, filename=None):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(size))
        self.send_header("Cache-Control", "private, max-age=900" if mime == "font/woff2" else "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; font-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        if filename:
            self.send_header("Content-Disposition", "attachment; filename*=UTF-8''" + quote(filename))
        self.end_headers()

    def reply(self, status, value):
        body = json.dumps(value).encode()
        self.headers_for(status, len(body), "application/json")
        self.wfile.write(body)

    def transfer(self, src, dest, size):
        while size:
            if self.server.stopped.is_set():
                raise ConnectionAbortedError
            chunk = src.read(min(BLOCK, size))
            if not chunk:
                raise ConnectionAbortedError
            dest.write(chunk)
            self.server.deadline = time.monotonic() + IDLE
            size -= len(chunk)

    def handle_api(self):
        server = self.server
        host = self.headers.get("Host", "").lower()
        local_alias = server.server_address[0] == "127.0.0.1" and host == f"localhost:{server.server_port}"
        if host != server.host and not local_alias:
            return self.reply(403, "Use the address shown in File Sharing.")
        origin = self.headers.get("Origin")
        if origin is not None and origin.lower() != "http://" + host:
            return self.reply(403, "Invalid origin")
        if self.command == "GET" and self.path == "/":
            self.headers_for(200, len(server.page), "text/html; charset=utf-8")
            self.wfile.write(server.page)
            return
        if self.command == "GET" and self.path in ("/signin-en.woff2", "/signin-zh.woff2", "/signin-tc.woff2", "/signin-ja.woff2"):
            font = Path(__file__).with_name(self.path[1:]).read_bytes()
            self.headers_for(200, len(font), "font/woff2")
            self.wfile.write(font)
            return
        if self.command == "GET" and self.path == "/favicon.ico":
            self.headers_for(204, 0, "image/x-icon")
            return
        pin = self.headers.get("X-Access-Code")
        if not pin or not server.authorize(pin):
            return self.reply(401, {"remaining": max(0, MAX_FAILURES - server.failures)})
        action, _, encoded = self.path[1:].partition("/")
        name = unquote(encoded, errors="strict")
        if self.command == "POST" and action in ("check", "file") and not allowed(name, False):
            return self.reply(415, "This file isn’t allowed in this folder.")
        path = checked(server.root, name, action in ("list", "mkdir", "rmdir"))
        if self.command == "POST" and action == "check":
            return self.reply(200, path.exists())
        if self.command == "GET" and action == "list":
            entries = []
            for child in path.iterdir():
                folder = child.is_dir()
                try:
                    checked(server.root, child.relative_to(server.root).as_posix(), folder)
                    info = child.stat()
                except (ValueError, OSError):
                    continue
                entries.append({"name": child.name, "folder": folder,
                                "size": None if folder else info.st_size, "modified": int(info.st_mtime)})
            return self.reply(200, sorted(entries, key=lambda x: (not x["folder"], x["name"].lower())))
        if self.command == "GET" and action == "file":
            with path.open("rb") as src:
                size = os.fstat(src.fileno()).st_size
                self.headers_for(200, size, "application/octet-stream", path.name)
                self.transfer(src, self.wfile, size)
            return
        if self.command == "POST" and action == "file":
            size = int(self.headers.get("Content-Length", "-1"))
            if size < 0 or self.headers.get("Transfer-Encoding"):
                raise ValueError
            if path.suffix == ".json" and size > 2_000_000:
                return self.reply(413, "JSON files must be under 2 MB.")
            backup_archive.check_space(path.parent, size)
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
                tmp = Path(out.name)
                try:
                    self.transfer(self.rfile, out, size)
                    out.close()
                    if path.suffix == ".json":
                        doc = json.loads(tmp.read_bytes())
                        if name.startswith(("apps/", "converters/")):
                            from shelf import adapters
                            try:
                                adapters.validate_upload(name, doc)
                            except ValueError as exc:
                                return self.reply(422, str(exc))
                    with server.lock:
                        if server.stopped.is_set():
                            raise ConnectionAbortedError
                        if self.headers.get("X-Replace") != "yes" and path.exists():
                            return self.reply(409, "File already exists.")
                        tmp.replace(path)
                finally:
                    out.close()
                    tmp.unlink(missing_ok=True)
        elif self.command == "POST" and action == "delete":
            path.unlink()
        elif self.command == "POST" and action in ("mkdir", "rmdir") and name.startswith("apps/"):
            path.mkdir() if action == "mkdir" else path.rmdir()
        else:
            raise ValueError
        if server.changed and action in ("file", "delete"):
            server.changed(name)
        self.reply(200, True)

    def do_GET(self):
        try:
            self.handle_api()
        except (ConnectionError, TimeoutError):
            return
        except backup_archive.NoSpace:
            self.reply(507, "Not enough storage.")
        except (ValueError, RecursionError, OSError):
            self.reply(400, "Check the file name, format or folder contents.")

    do_POST = do_GET
