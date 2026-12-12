"""Build a local webOS IPK or deploy selected QML sources over SSH."""
import argparse
import base64
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"


def source_bytes(path):
    data = path.read_bytes()
    if path.suffix in {".qml", ".js", ".json", ".sh", ".py"} or path.name == "qmldir":
        return data.replace(b"\r\n", b"\n")
    return data


def build():
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    npx = shutil.which("npx.cmd" if os.name == "nt" else "npx")
    if not npx:
        raise SystemExit("Install Node.js with npm to build the IPK.")
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp) / "app"
        subprocess.run([sys.executable, str(ROOT / "tools/release/stage.py"), str(stage)], check=True)
        subprocess.run([npx, "--yes", "--package=@webos-tools/cli@3.2.6",
                        "ares-package", "--no-minify", str(stage), "-o", tmp], check=True)
        ipk, = Path(tmp).glob("*.ipk")
        fix_package_modes(ipk, dist / ipk.name)


def fix_package_modes(source, output):
    """Preserve the CLI package layout while assigning Linux modes on Windows."""
    with source.open("rb") as reader, tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as writer:
        temp = Path(writer.name)
        try:
            magic = reader.read(8)
            if magic != b"!<arch>\n":
                raise ValueError("Unexpected IPK container")
            writer.write(magic)
            found = False
            while header := reader.read(60):
                size = int(header[48:58])
                data = reader.read(size)
                reader.read(size % 2)
                if header[:16].rstrip(b" /") == b"data.tar.gz":
                    found = True
                    buffer = io.BytesIO()
                    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as src, tarfile.open(fileobj=buffer, mode="w:gz") as dest:
                        for entry in src:
                            if entry.isdir():
                                entry.mode = 0o755
                            elif entry.isfile():
                                entry.mode = 0o755 if entry.name.endswith(".sh") else 0o644
                            dest.addfile(entry, src.extractfile(entry) if entry.isfile() else None)
                    data = buffer.getvalue()
                writer.write(header[:48] + str(len(data)).encode().ljust(10) + header[58:])
                writer.write(data)
                if len(data) % 2:
                    writer.write(b"\n")
            if not found:
                raise ValueError("Missing IPK payload")
        except BaseException:
            writer.close()
            temp.unlink(missing_ok=True)
            raise
    os.replace(temp, output)
    print(output)


def deploy(args):
    if not args.tv:
        saved = subprocess.run(["git", "config", "--get", "tvos-suite.tv"], cwd=ROOT,
                               text=True, capture_output=True)
        args.tv = saved.stdout.strip()
    if not args.tv:
        raise SystemExit("Set the deployment host with --tv or git config --local tvos-suite.tv.")
    payload = {}
    for name in args.files:
        path = Path(name)
        if (path.is_absolute() or ".." in path.parts or path.parts[:1] != ("app",)
                or (path.suffix not in {".qml", ".js"} and path.name != "qmldir")):
            raise SystemExit("Use a repository-relative runtime path under app/.")
        payload[path.as_posix()] = base64.b64encode(source_bytes(ROOT / path)).decode()
    if "app/platform/webos/NavigationSoundBank.qml" in payload:
        for file in ("qmldir", "libnavigationaudio.so"):
            plugin = "app/platform/webos/audio/" + file
            payload[plugin] = base64.b64encode(source_bytes(ROOT / plugin)).decode()
    if "app/platform/webos/ShellControls.qml" in payload:
        for file in ("qmldir", "libcenterfeed.so", "libcenterpixels.so"):
            plugin = "app/platform/webos/center/" + file
            payload[plugin] = base64.b64encode((ROOT / plugin).read_bytes()).decode()
    script = Path(__file__).with_name("apply-qml.py").read_bytes()
    command = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10"]
    if args.identity:
        command.extend(["-i", str(Path(args.identity).expanduser())])
    version = json.loads((APP / "appinfo.json").read_text())["version"]
    runner = "python3 -c \"exec(__import__('base64').b64decode('%s'))\"" % base64.b64encode(script).decode()
    subprocess.run([*command, args.tv, runner], input=json.dumps(
        {"version": version, "files": payload}).encode(), check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("build")
    live = commands.add_parser("deploy")
    live.add_argument("files", nargs="+")
    live.add_argument("--tv", help="SSH destination (default: local git config tvos-suite.tv)")
    live.add_argument("--identity", default="~/.ssh/id_ed25519")
    args = parser.parse_args()
    if args.action == "build":
        build()
    else:
        deploy(args)
