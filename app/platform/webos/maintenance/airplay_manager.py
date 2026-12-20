"""Manage the optional sender independently from the launcher IPK."""

import base64
import hashlib
import json
import os
import tempfile
import zipfile
from pathlib import Path

ROOT = Path("/mnt/lg/appstore/tvos-suite-airplay")
FILES = (
    "start.sh",
    "sender.py",
    "timing.py",
    "bridge.py",
    "video.py",
    "bus.py",
)


def bundle(root):
    result = {}
    for name in FILES:
        folder = (
            "app/platform/webos/audio" if name == "bus.py" else "components/airplay"
        )
        content = (root / folder / name).read_bytes().replace(b"\r\n", b"\n")
        result[name] = base64.b64encode(content).decode()
    return result


def perform(tv, request):
    action = request["operation"]
    if action in ("install-package", "remove-package"):
        return replace_package(tv, request)
    adapter = ROOT / "adapter"
    manifest = adapter / "manifest.json"
    runtime = (ROOT / "python/bin/python3.12").is_file()
    tv.require(
        not ROOT.is_symlink() and not adapter.is_symlink(), "Unexpected component link"
    )
    managed = tv.read(ROOT / "component.json") == {"id": "airplay", "format": 1}
    if action == "status":
        return {"managed": managed, "runtime": runtime, "adapter": tv.read(manifest).get("build")}
    tv.require(managed, "Install the complete AirPlay component first")
    if action == "remove" and not adapter.exists():
        return {"installed": False}
    if adapter.exists():
        tv.require(
            manifest.is_file()
            and tv.read(manifest).get("id") == "airplay"
            and {p.name for p in adapter.iterdir()} <= {*FILES, "manifest.json"},
            "Unmanaged adapter directory",
        )
    if action != "remove":
        tv.require(runtime, "AirPlay needs the separate ARM64 Python runtime")
        tv.require(set(request["files"]) == set(FILES), "Incomplete component")
        files = {
            k: base64.b64decode(v, validate=True) for k, v in request["files"].items()
        }
        hashes = {k: hashlib.sha256(v).hexdigest() for k, v in files.items()}
        build = tv.digest(json.dumps(hashes, sort_keys=True).encode())[:16]
        info = {"id": "airplay", "build": build, "files": hashes}
        if action == "verify":
            tv.require(
                tv.read(manifest) == info
                and all(tv.checksum(adapter / k) == h for k, h in hashes.items()),
                "Adapter differs",
            )
            return {"verified": build}
        tv.require(action == "deploy", "Unknown component operation")
        tv.run(
            "/usr/lib64/ld-linux-aarch64.so.1",
            "--library-path",
            f"/usr/lib64:{ROOT}:{ROOT}/python/lib",
            ROOT / "python/bin/python3.12",
            "-B",
            "-c",
            "import pyatv, srptools",
        )
    with tempfile.TemporaryDirectory(dir=ROOT, prefix=".component-") as temp:
        old = Path(temp) / "old"
        stage = Path(temp) / "new"
        if action == "deploy":
            for name, content in files.items():
                if name.endswith(".py"):
                    compile(content, name, "exec")
                tv.atomic(
                    stage / name, content, 0o755 if name.endswith(".sh") else 0o644
                )
                tv.require(
                    tv.checksum(stage / name) == hashes[name], "Adapter write failed"
                )
            tv.run("sh", "-n", stage / "start.sh")
            tv.save(stage / "manifest.json", info)
        # The sender belongs to the audio route worker's systemd control group.
        running = tv.active("audio")
        if running:
            tv.stop_services(["audio"])
        try:
            tv.restore_airplay(ROOT)
            if adapter.exists():
                adapter.rename(old)
            if action == "deploy":
                stage.rename(adapter)
        except BaseException:
            if old.exists():
                old.rename(adapter)
            raise
        finally:
            if running:
                tv.start_services(["audio"])
    return {
        "installed": action == "deploy",
        "build": build if action == "deploy" else None,
    }


def pack(root, runtime, output):
    """Package a trusted, relocatable webOS runtime. Do not copy device state."""
    files = {
        f"adapter/{name}": base64.b64decode(raw) for name, raw in bundle(root).items()
    }
    output = output.resolve()
    runtime = runtime.resolve()
    if runtime in output.parents:
        raise ValueError("Choose an output outside the runtime")
    with output.open("xb") as dest:
        try:
            with zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED) as z:
                hashes = {}

                def add(name, data):
                    hashes[name] = hashlib.sha256(data).hexdigest()
                    z.writestr(name, data)

                for name, data in files.items():
                    add(name, data)
                for p in sorted((runtime / "python").rglob("*")) + [
                    runtime / "libgcc_s.so.1"
                ]:
                    if "__pycache__" in p.parts or p.suffix == ".pyc":
                        continue
                    if p.is_symlink() and (
                        runtime not in p.resolve().parents or not p.is_file()
                    ):
                        raise ValueError("Runtime must be self-contained")
                    if p.is_file():
                        add(p.relative_to(runtime).as_posix(), p.read_bytes())
                validate_files(hashes)
                check_elf((runtime / "python/bin/python3.12").read_bytes()[:20])
                z.writestr(
                    "component.json",
                    json.dumps(
                        {"id": "airplay", "format": 1, "files": hashes}, sort_keys=True
                    ),
                )
        except BaseException:
            dest.close()
            output.unlink(missing_ok=True)
            raise
    return {
        "package": str(output),
        "sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
    }


def check_elf(header):
    if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\xb7\x00":
        raise ValueError("Expected a webOS ARM64 executable")


def validate_files(files):
    required = {"python/bin/python3.12", "libgcc_s.so.1"} | {
        "adapter/" + name for name in FILES
    }
    if not required.issubset(files):
        raise ValueError("Missing component files")
    for name in files:
        if (
            (name not in required and not name.startswith("python/"))
            or "\\" in name
            or any(part in ("", ".", "..") for part in name.split("/"))
        ):
            raise ValueError("Invalid component path")


def unpack(tv, source, stage):
    with zipfile.ZipFile(source) as z:
        names = z.namelist()
        tv.require(
            len(names) == len(set(names))
            and sum(f.file_size for f in z.infolist()) <= 512 * 1024**2,
            "Invalid package size",
        )
        manifest = json.loads(z.read("component.json"))
        tv.require(
            manifest["id"] == "airplay" and manifest["format"] == 1, "Unknown component"
        )
        files = manifest["files"]
        validate_files(files)
        tv.require(
            set(names) == set(files) | {"component.json"},
            "Unexpected component entries",
        )
        for name, digest in files.items():
            raw = z.read(name)
            tv.require(tv.digest(raw) == digest, "Component hash mismatch")
            if name == "python/bin/python3.12":
                check_elf(raw[:20])
            path = stage / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(raw)
            path.chmod(
                0o755
                if name.startswith("python/bin/") or name == "adapter/start.sh"
                else 0o644
            )
        hashes = {k: files["adapter/" + k] for k in FILES}
        build = tv.digest(json.dumps(hashes, sort_keys=True).encode())[:16]
        tv.save(
            stage / "adapter/manifest.json",
            {"id": "airplay", "build": build, "files": hashes},
        )
        tv.save(stage / "component.json", {"id": "airplay", "format": 1})
        tv.run("sh", "-n", stage / "adapter/start.sh")
        tv.run(
            "/usr/lib64/ld-linux-aarch64.so.1",
            "--library-path",
            f"/usr/lib64:{stage}:{stage}/python/lib",
            stage / "python/bin/python3.12",
            "-B",
            "-c",
            "import pyatv,srptools,importlib.metadata as m; assert m.version('pyatv')=='0.18.0' and m.version('srptools').startswith('1.')",
        )
        return build


def replace_package(tv, request):
    install = request["operation"] == "install-package"
    tv.require(not ROOT.is_symlink() and not ROOT.is_mount(), "Invalid component root")
    if ROOT.exists():
        tv.require(
            tv.read(ROOT / "component.json") == {"id": "airplay", "format": 1},
            "Unmanaged runtime",
        )
    elif not install:
        return {"installed": False}
    with tempfile.TemporaryDirectory(dir=ROOT.parent, prefix=".airplay-") as work:
        stage, old = Path(work) / "ready", Path(work) / "old"
        build = None
        if install:
            blob = Path(work) / "component.zip"
            size = request["size"]
            tv.require(0 < size <= 256 * 1024**2, "Invalid package length")
            with blob.open("wb") as out:
                while size:
                    chunk = request["stream"].read(min(1024**2, size))
                    tv.require(chunk, "Incomplete upload")
                    size -= len(chunk)
                    out.write(chunk)
            tv.require(
                tv.checksum(blob) == request["sha256"], "Upload checksum mismatch"
            )
            stage.mkdir()
            build = unpack(tv, blob, stage)
            if request.get("version"):
                tv.save(stage / "release.json", {"version": request["version"],
                                                  "sha256": request["sha256"], "build": build})
            os.sync()
        running = tv.active("audio")
        if running:
            tv.stop_services(["audio"])
        try:
            tv.restore_airplay(ROOT)
            if ROOT.exists():
                ROOT.rename(old)
            if install:
                stage.rename(ROOT)
        except BaseException:
            if old.exists():
                old.rename(ROOT)
            raise
        finally:
            if running:
                tv.start_services(["audio"])
    return {"installed": install, "build": build}
