"""Single runtime manifest for release builds and trusted SSH development."""

import json
import os
import subprocess
from pathlib import Path

import lifecycle as tv

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"


def check_native():
    lock = json.loads((ROOT / "native/artifacts.json").read_text())
    for name, expected in lock.items():
        data = (ROOT / name).read_bytes()
        if not name.endswith((".so", "/snoopy/alpha64")):
            data = data.replace(b"\r\n", b"\n")
        if tv.digest(data) != expected:
            raise RuntimeError(
                "Rebuild and verify native artifacts before deployment: " + name
            )


def paths():
    paths = subprocess.check_output(
        [
            "git",
            "ls-files",
            "-z",
            "--cached",
            "--others",
            "--exclude-standard",
            "--",
            "app",
            "assets",
            "licenses",
            "LICENSE",
            "NOTICE.md",
        ],
        cwd=ROOT,
    )
    for raw in filter(None, paths.split(b"\0")):
        name = os.fsdecode(raw)
        if name in {
            "assets/ui/launcher/app-icon-large.png",
            "assets/ui/launcher/logo.svg",
        }:
            continue
        source = ROOT / name
        if not source.is_file():  # tracked file removed in this worktree
            continue
        yield name


def source_bytes(path):
    data = path.read_bytes()
    if path.suffix in {".qml", ".js", ".json", ".sh", ".py"} or path.name == "qmldir":
        return data.replace(b"\r\n", b"\n")
    return data


def hooks():
    directory = Path(__file__).with_name("hooks")
    return {
        "hooks/" + name: source_bytes(directory / (name + ".sh")) for name in tv.HOOKS
    }


def packaged_sources():
    for name in paths():
        yield name, ROOT / name
    # The TV and the workstation must use the same archive format and preference allowlist.
    yield (
        "app/platform/webos/maintenance/component_manager.py",
        ROOT / "components/airplay/manage.py",
    )
    for name in ("archive.py", "user_data.py"):
        yield "app/platform/webos/maintenance/" + name, Path(__file__).with_name(name)


def runtime():
    check_native()
    files = hooks()
    for name, source in packaged_sources():
        if name != "app/appinfo.json":
            files["package/" + name] = source
    for dst, src in tv.COPIES.items():
        files["support/" + dst] = APP / src
    entries = {}
    for key, path in files.items():
        data = path if isinstance(path, bytes) else source_bytes(path)
        entries[key] = {"size": len(data), "sha256": tv.digest(data)}
    appinfo = json.loads((APP / "appinfo.json").read_text())
    commit = subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
    ).strip()
    fingerprint = tv.digest(json.dumps(entries, sort_keys=True).encode())
    manifest = {
        "format": 1,
        "id": appinfo["id"],
        "version": appinfo["version"],
        "commit": commit,
        "build": commit[:10] + "-" + fingerprint[:12],
        "files": entries,
    }
    return manifest, files
