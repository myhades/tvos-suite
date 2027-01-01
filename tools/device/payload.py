"""Single runtime manifest for release builds and trusted SSH development."""

import json
import os
import subprocess
from pathlib import Path

import lifecycle as tv
import native_abi

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"


def check_native():
    lock = json.loads((ROOT / "native/artifacts.json").read_text())
    binaries = {name for name in paths() if name.endswith((".so", "/snoopy/alpha64"))}
    if binaries - lock.keys():
        raise RuntimeError("Untracked native artifacts: " + str(sorted(binaries - lock.keys())))
    for name, expected in lock.items():
        data = (ROOT / name).read_bytes()
        if name.endswith((".so", "/snoopy/alpha64")):
            native_abi.check(name, data)
        else:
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
    files = {}
    for name in (tv.RECOVERY, "70-tvos-suite-privacy"):
        files["hooks/" + name] = source_bytes(directory / (name + ".sh"))
    for name, spec in tv.SERVICES.items():
        lines = [
            "#!/bin/sh",
            "data=/var/lib/tvos-suite",
            "app=/media/developer/apps/usr/palm/applications/" + tv.ID + "/app",
            '[ ! -e "$data/lifecycle/uninstall.json" ] || exit 0',
            '[ "$1" = transaction ] || [ ! -e "$data/lifecycle/transaction.json" ] || exit 0',
            '[ -f "$app/main.qml" ] || exit 0',
        ]
        if spec.home:
            lines.append('[ -f "$data/shell/selection.json" ] || exit 0')
        options = "--property=Restart=on-failure --property=RestartSec=3"
        if spec.workdir:
            options += " --property=WorkingDirectory=" + spec.workdir
        lines.append(f"systemd-run --no-block --unit=tvos-suite-{name} {options} {spec.command}")
        files["hooks/" + tv.SERVICE_HOOKS[name]] = ("\n".join(lines) + "\n").encode()
    return files


def packaged_sources():
    for name in paths():
        yield name, ROOT / name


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
    manager = tv.digest(source_bytes(Path(tv.__file__)))
    fingerprint = tv.digest(json.dumps([manager, entries], sort_keys=True).encode())
    manifest = {
        "format": 1,
        "id": appinfo["id"],
        "version": appinfo["version"],
        "commit": commit,
        "managerSha256": manager,
        "build": commit[:10] + "-" + fingerprint[:12],
        "files": entries,
    }
    # Channel metadata is outside the content fingerprint so a promoted RC
    # built from identical code and assets keeps its build identifier.
    if stage := os.environ.get("TVOS_SUITE_PRERELEASE"):
        manifest["prerelease"] = stage
    return manifest, files
