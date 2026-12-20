"""Stage runtime files with the same relative paths as the source tree."""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def stage(destination):
    sys.path.insert(0, str(ROOT / "tools/device"))
    import json

    import payload

    manifest, files = payload.runtime()
    for name, source in payload.packaged_sources():
        target = destination / ("appinfo.json" if name == "app/appinfo.json" else name)
        target.parent.mkdir(parents=True, exist_ok=True)
        data = payload.source_bytes(source)
        target.write_bytes(data)
        if source.suffix == ".sh" or source.name == "alpha64":
            target.chmod(0o755)

    # Local bootstrap runs only on explicit installation. No second asset tree.
    bootstrap = destination / "bootstrap"
    bootstrap.mkdir(exist_ok=True)
    (bootstrap / "lifecycle.py").write_bytes(payload.source_bytes(ROOT / "tools/device/lifecycle.py"))
    (bootstrap / "runtime.json").write_text(json.dumps(manifest, sort_keys=True), encoding="utf-8")
    for name, content in files.items():
        if name.startswith("hooks/"):
            (bootstrap / "hooks").mkdir(exist_ok=True)
            (bootstrap / name).write_bytes(content)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
