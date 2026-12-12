"""Stage runtime files with the same relative paths as the source tree."""
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def stage(destination):
    paths = subprocess.check_output([
        "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
        "app", "assets", "licenses", "LICENSE", "NOTICE.md",
    ], cwd=ROOT)
    for raw in filter(None, paths.split(b"\0")):
        name = os.fsdecode(raw)
        if name in {"assets/ui/launcher/app-icon-large.png", "assets/ui/launcher/logo.svg"}:
            continue
        source = ROOT / name
        if not source.is_file():  # tracked file removed in this worktree
            continue
        target = destination / ("appinfo.json" if name == "app/appinfo.json" else name)
        target.parent.mkdir(parents=True, exist_ok=True)
        data = source.read_bytes()
        if source.suffix in {".js", ".qml", ".json", ".sh", ".py"} or source.name == "qmldir":
            data = data.replace(b"\r\n", b"\n")
        target.write_bytes(data)
        if source.suffix == ".sh":
            target.chmod(0o755)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
