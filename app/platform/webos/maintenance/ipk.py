"""Homebrew Channel transport and transaction-local package recovery for webOS TV."""

import hashlib
import io
import tarfile
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import secrets
import selectors
import shutil
import subprocess
import tempfile
import threading
import time


def install(url, sha256, app_id):
    params = dict(ipkUrl=url, ipkHash=sha256, id=app_id, subscribe=True)
    command = ["luna-send", "-i", "luna://org.webosbrew.hbchannel.service/install", json.dumps(params)]
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as client:
        try:
            end = time.monotonic() + 150
            pending = b""
            with selectors.DefaultSelector() as selector:
                selector.register(client.stdout, selectors.EVENT_READ)
                while time.monotonic() < end and selector.select(end - time.monotonic()):
                    chunk = os.read(client.stdout.fileno(), 65536)
                    if not chunk:
                        break
                    pending += chunk
                    while b"\n" in pending:
                        line, pending = pending.split(b"\n", 1)
                        if not line.strip():
                            continue
                        reply = json.loads(line)
                        if reply.get("returnValue") is False or reply.get("errorCode"):
                            raise RuntimeError("Homebrew install failed: " + str(reply))
                        if reply.get("finished") is True:
                            return
            raise RuntimeError("Homebrew did not confirm installation. Check package status before retrying.")
        finally:
            if client.poll() is None:
                client.terminate()


def package_name(app_id, version):
    return f"{app_id}_{version}_all.ipk"


def contents(tv, path, wanted):
    """Stream selected files without unpacking archive paths."""
    result = {}
    prefix = f"usr/palm/applications/{tv.ID}/"
    with path.open("rb") as stream:
        tv.require(stream.read(8) == b"!<arch>\n", "Not an IPK")
        for member in (b"debian-binary", b"control.tar.gz", b"data.tar.gz"):
            header = stream.read(60)
            tv.require(header[:16].rstrip(b" /") == member, "Unexpected IPK member")
            size = int(header[48:58])
            tv.require(size > 0, "Invalid archive size")
            if member != b"data.tar.gz":
                stream.seek(size + size % 2, 1)
        total = 0
        with tarfile.open(fileobj=stream, mode="r|gz", bufsize=128 * 1024) as archive:
            for entry in archive:
                total += entry.size
                tv.require(total <= 768 * 1024**2 and (entry.isfile() or entry.isdir()),
                           "Unexpected IPK payload")
                name = entry.name.removeprefix("./")
                if name.startswith(prefix) and name[len(prefix):] in wanted:
                    key = name[len(prefix):]
                    tv.require(entry.isfile() and entry.size <= 8 * 1024**2 and key not in result,
                               "Invalid IPK metadata")
                    result[key] = archive.extractfile(entry).read()
    tv.require(set(result) == set(wanted), "Missing IPK files")
    return result


def file_hash(path):
    with path.open("rb") as f:
        digest = hashlib.sha256()
        for block in iter(lambda: f.read(256 * 1024), b""):
            digest.update(block)
        return digest.hexdigest()


def repack(app, app_id, paths, output):
    """Build the temporary undo IPK from managed files, including the registered entry point."""
    info = json.loads((app / "appinfo.json").read_bytes())
    version = info["version"]
    prefix = f"usr/palm/applications/{app_id}/"
    package = f"usr/palm/packages/{app_id}/packageinfo.json"
    registration = json.dumps(dict(id=app_id, app=app_id, version=version)).encode()

    def add(archive, name, data):
        entry = tarfile.TarInfo(name)
        entry.size = len(data)
        archive.addfile(entry, io.BytesIO(data))

    def member(out, name, source):
        size = source.tell()
        source.seek(0)
        out.write(f"{name:<16}{0:<12}{0:<6}{0:<6}{100644:<8}{size:<10}`\n".encode())
        shutil.copyfileobj(source, out)
        if size % 2:
            out.write(b"\n")

    with tempfile.TemporaryFile(dir=output.parent) as data:
        with tarfile.open(fileobj=data, mode="w:gz", compresslevel=1, dereference=True,
                          format=tarfile.GNU_FORMAT) as archive:
            add(archive, package, registration)
            for name in sorted(paths):
                source = app / name
                if source.resolve() != source or not source.is_file():
                    raise RuntimeError("Cannot preserve package file: " + name)
                archive.add(source, arcname=prefix + name, recursive=False)
        control = io.BytesIO()
        with tarfile.open(fileobj=control, mode="w:gz") as archive:
            add(archive, "control", (
                f"Package: {app_id}\nVersion: {version}\nArchitecture: all\n"
                "Section: misc\nPriority: optional\nMaintainer: myhades\n"
                "Description: tvOS Suite\nwebOS-Package-Format-Version: 2\n"
            ).encode())
        binary = io.BytesIO()
        binary.write(b"2.0\n")
        with output.open("wb") as out:
            out.write(b"!<arch>\n")
            member(out, "debian-binary", binary)
            member(out, "control.tar.gz", control)
            member(out, "data.tar.gz", data)
            out.flush()
            os.fsync(out.fileno())
    return file_hash(output)


def preserve(app, app_id, previous, work):
    paths = {k.removeprefix("package/") for k in previous["files"] if k.startswith("package/")}
    paths.add("appinfo.json")
    for p in (app / "bootstrap").rglob("*"):
        if p.is_file():
            paths.add(p.relative_to(app).as_posix())
    size = sum((app / name).stat().st_size for name in paths)
    if shutil.disk_usage(work).free < size * 2 + 64 * 1024**2:
        raise RuntimeError("Insufficient space for package recovery")
    return repack(app, app_id, paths, work / "previous.ipk")


def register(path, sha256, app_id):
    size = path.stat().st_size
    if file_hash(path) != sha256 or shutil.disk_usage("/tmp").free < size + 32 * 1024**2:
        raise RuntimeError("Invalid IPK or insufficient Homebrew space")
    with path.open("rb") as package:
        route = "/" + secrets.token_hex(18) + ".ipk"

        class Handler(BaseHTTPRequestHandler):
            timeout = 15

            def log_message(self, *args):
                pass

            def do_GET(self):
                if self.path != route:
                    self.send_error(404)
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(size))
                self.send_header("Content-Type", "application/octet-stream")
                self.end_headers()
                package.seek(0)
                shutil.copyfileobj(package, self.wfile)

        with HTTPServer(("127.0.0.1", 0), Handler) as server:
            incoming = ".hbchannel-incoming-*.ipk"
            before = set(Path("/tmp").glob(incoming))
            worker = threading.Thread(target=server.serve_forever, args=(0.1,), daemon=True)
            worker.start()
            try:
                install(f"http://127.0.0.1:{server.server_port}{route}", sha256, app_id)
            finally:
                server.shutdown()
                worker.join()
        # HBC 0.8.0 leaves its completed download in tmpfs. Only reclaim a new
        # regular file matching this exact IPK, never a concurrent app's file.
        for item in set(Path("/tmp").glob(incoming)) - before:
            try:
                if (not item.is_symlink() and item.is_file() and item.stat().st_size == size
                        and file_hash(item) == sha256):
                    item.unlink()
                    break
            except OSError:
                continue


def perform(tv, request):
    tv.check_platform()
    tv.require(not tv.ACTIVE.exists() and not tv.PENDING.exists() and not tv.SELECTION.exists(),
               "Existing installation. Use a managed runtime update.")
    tv.require(not os.path.lexists(tv.APP), "Package already present. Check status and use install.")
    tv.require(tv.read(tv.APP.parent / "org.webosbrew.hbchannel/appinfo.json").get("id")
               == "org.webosbrew.hbchannel", "Install Homebrew Channel first")
    tv.private(tv.STATE)
    size = request["size"]
    tv.require(0 < size <= 256 * 1024**2 and shutil.disk_usage("/tmp").free > size + 32 * 1024**2,
               "Insufficient Homebrew download space")
    tv.require(shutil.disk_usage(tv.WORK.parent).free > size + request["unpacked"] + 64 * 1024**2,
               "Insufficient installation space")
    with tempfile.NamedTemporaryFile(dir=tv.WORK.parent) as package:
        sha = hashlib.sha256()
        left = size
        while left:
            buf = request["stream"].read(min(left, 256 * 1024))
            tv.require(buf, "Truncated IPK")
            sha.update(buf)
            package.write(buf)
            left -= len(buf)
        tv.require(sha.hexdigest() == request["sha256"], "IPK transfer mismatch")
        package.flush()
        register(Path(package.name), sha.hexdigest(), tv.ID)
    tv.require(tv.checksum(tv.APP / "bootstrap/runtime.json") == request["manifest"]
               and tv.checksum(tv.APP / "bootstrap/lifecycle.py") == request["manager"],
               "Installed package differs from verified IPK")
    return tv.install_local()
