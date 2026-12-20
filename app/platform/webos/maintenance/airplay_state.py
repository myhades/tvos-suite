"""Single installation check for the audio worker and both settings pages."""
import json
from pathlib import Path

ROOT = Path("/mnt/lg/appstore/tvos-suite-airplay")


def metadata(path):
    try:
        doc = json.loads(path.read_bytes())
        return doc if isinstance(doc, dict) else {}
    except (OSError, ValueError):
        return {}


def status(root, state=None):
    managed = not root.is_symlink() and metadata(root / "component.json") == {"id": "airplay", "format": 1}
    result = dict(managed=managed, component=None, latestComponent=False)
    adapter = root / "adapter"
    if not managed or adapter.is_symlink() or not (root / "python/bin/python3.12").is_file():
        return result
    manifest = metadata(adapter / "manifest.json")
    build = manifest.get("build")
    if manifest.get("id") != "airplay" or not isinstance(build, str) or not build:
        return result
    if not all((adapter / name).is_file() for name in ("start.sh", "bridge.py", "sender.py")):
        return result
    result["component"] = build[:10]
    release = metadata(root / "release.json")
    version = release.get("version")
    if release.get("build") == build and isinstance(version, str) and version:
        result["component"] = version
        if state and release.get("sha256"):
            result["latestComponent"] = release["sha256"] == metadata(state / "airplay-release.json").get("sha256")
    return result
