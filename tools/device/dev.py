"""Build, stage and activate a complete tvOS Suite runtime."""

import argparse
import base64
import io
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zlib
from pathlib import Path

import lifecycle as tv
from check_ipk import verify as verify_ipk
from payload import runtime, source_bytes

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"


def build():
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    npx = shutil.which("npx.cmd" if os.name == "nt" else "npx")
    if not npx:
        raise SystemExit("Install Node.js with npm to build the IPK.")
    scratch = ROOT / ".preview/tmp"
    scratch.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch, prefix="ipk-") as tmp:
        stage = Path(tmp) / "app"
        subprocess.run(
            [sys.executable, str(ROOT / "tools/release/stage.py"), str(stage)],
            check=True,
        )
        subprocess.run(
            [
                npx,
                "--yes",
                "--package=@webos-tools/cli@3.2.6",
                "ares-package",
                "--no-minify",
                str(stage),
                "-o",
                tmp,
            ],
            check=True,
        )
        (ipk,) = Path(tmp).glob("*.ipk")
        fix_package_modes(ipk, dist / ipk.name)
        subprocess.run(
            [sys.executable, str(ROOT / "tools/release/homebrew.py"), str(dist / ipk.name)],
            check=True,
        )


def fix_package_modes(source, output):
    """Preserve the CLI package layout while assigning Linux modes on Windows."""
    with (
        source.open("rb") as reader,
        tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as writer,
    ):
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
                    with (
                        tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as src,
                        tarfile.open(fileobj=buffer, mode="w:gz") as dest,
                    ):
                        for entry in src:
                            if entry.isdir():
                                entry.mode = 0o755
                            elif entry.isfile():
                                entry.mode = (
                                    0o755 if entry.name.endswith((".sh", "/snoopy/alpha64")) else 0o644
                                )
                            dest.addfile(
                                entry,
                                src.extractfile(entry) if entry.isfile() else None,
                            )
                    data = buffer.getvalue()
                writer.write(
                    header[:48] + str(len(data)).encode().ljust(10) + header[58:]
                )
                writer.write(data)
                if len(data) % 2:
                    writer.write(b"\n")
            if not found:
                raise ValueError("Missing IPK payload")
        except BaseException:
            writer.close()
            temp.unlink(missing_ok=True)
            raise
    try:
        build_id = verify_ipk(temp)
        os.replace(temp, output)
    finally:
        temp.unlink(missing_ok=True)
    print("Verified", build_id)
    print(output)


def ssh(args, runner):
    command = [
        "ssh",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=10",
        "-o",
        "ServerAliveInterval=10",
    ]
    if args.identity:
        command.extend(["-i", str(Path(args.identity).expanduser())])
    command.extend([args.tv, runner])
    return command


def maintenance(args, module, request, package=None):
    # Both programs come from the trusted checkout. Archive contents are JSON data only.
    manager = source_bytes(Path(tv.__file__))
    helper = source_bytes(module)
    driver = """import sys, types, json, fcntl
stream=sys.stdin.buffer
def load(name,size):
    mod=types.ModuleType(name)
    exec(compile(stream.read(size),name,"exec"),mod.__dict__)
    return mod
tv=load("lifecycle",%d)
helper=load("helper",%d)
tv.private(tv.DATA)
with (tv.DATA/".lifecycle.lock").open("a") as lock:
    fcntl.flock(lock,fcntl.LOCK_EX | fcntl.LOCK_NB)
    tv.require(not tv.JOURNAL.exists(),"Complete the pending update first")
    tv.require(not (tv.STATE/"uninstall.json").exists(),"Resume uninstall first")
    request=json.loads(stream.readline())
    request["stream"]=stream
    print(json.dumps(helper.perform(tv,request)))
""" % (len(manager), len(helper))
    encoded = base64.b64encode(driver.encode()).decode()
    runner = """python3 -B -c "import base64;exec(base64.b64decode('%s'))" """ % encoded
    with tempfile.TemporaryFile() as body:
        body.write(manager + helper + json.dumps(request).encode() + b"\n")
        if package:
            with package.open("rb") as src:
                import shutil

                shutil.copyfileobj(src, body)
        body.seek(0)
        return json.loads(subprocess.check_output(ssh(args, runner), stdin=body))


def remote(args, action, payload=(), **kw):
    script = source_bytes(Path(tv.__file__))
    encoded = base64.b64encode(zlib.compress(script)).decode()
    runner = (
        'python3 -B -c "import zlib,base64;BOOTSTRAP_SOURCE=zlib.decompress('
        "base64.b64decode('%s'));exec(compile(BOOTSTRAP_SOURCE,'lifecycle.py','exec'))\""
        % encoded
    )
    command = ssh(args, runner)
    with tempfile.TemporaryFile() as request:
        request.write(json.dumps(dict(action=action, **kw)).encode() + b"\n")
        for path in payload:
            request.write(path if isinstance(path, bytes) else source_bytes(path))
        request.seek(0)
        return json.loads(subprocess.check_output(command, stdin=request))


def manage(args):
    folder = ROOT / "app/platform/webos/maintenance"
    sys.path.insert(0, str(folder))
    if args.action == "airplay" and args.operation == "pack":
        from airplay_manager import pack

        if not args.runtime or not args.file:
            raise ValueError("Specify --runtime and --file")
        return pack(ROOT, args.runtime, args.file)
    if not args.tv:
        args.tv = subprocess.check_output(
            ["git", "config", "--get", "tvos-suite.tv"], cwd=ROOT, text=True
        ).strip()
    if args.action == "install" and args.ipk:
        return maintenance(args, folder / "ipk.py",
                           verify_ipk(args.ipk, details=True), args.ipk)
    if args.action in ("export", "import"):
        from backup_archive import transfer

        return transfer(
            args,
            lambda request: maintenance(
                args, folder / "user_data.py", request
            ),
        )
    if args.action == "airplay":
        from airplay_manager import bundle

        request = {"operation": args.operation}
        if args.operation == "install-package":
            if (
                not args.file
                or not args.sha256
                or tv.checksum(args.file) != args.sha256
            ):
                raise ValueError("Specify --file and its trusted --sha256")
            request.update(size=args.file.stat().st_size, sha256=args.sha256)
            return maintenance(args, folder / "airplay_manager.py", request, args.file)
        if args.operation in ("deploy", "verify"):
            request["files"] = bundle(ROOT)
        return maintenance(args, folder / "airplay_manager.py", request)
    if args.action in ("plan", "deploy", "repair", "install"):
        state = remote(args, "status")
        manifest, files = runtime()
        changes = remote(args, "plan", manifest=manifest)
        print(
            json.dumps(
                {
                    "build": manifest["build"],
                    "foreground": state["foreground"],
                    "changed": len(changes),
                    "bytes": sum(
                        manifest["files"].get(k, {}).get("size", 0) for k in changes
                    ),
                },
                ensure_ascii=False,
            ),
            flush=True,
        )
        if args.action == "plan":
            return sorted(changes)
        if (
            not changes
            and state["installed"] == manifest["build"]
            and args.action == "deploy"
        ):
            return {"current": state["installed"]}
        payload = (files[name] for name in sorted(changes) if name in files)
        standby = getattr(args, "on_standby", False)
        result = remote(
            args,
            "stage",
            payload,
            manifest=manifest,
            changes=changes,
            standby=standby,
            repair=args.action == "repair",
        )
        if getattr(args, "stage", False) or standby:
            return result
        return remote(
            args,
            "install" if args.action == "install" else "activate",
            build=result["staged"],
        )
    if args.action == "activate":
        pending = remote(args, "status")["pending"]
        if not pending:
            raise SystemExit("No staged deployment")
        return remote(args, "activate", build=pending)
    if args.action == "uninstall":
        if not args.confirm:
            raise SystemExit(
                "Use --confirm to remove tvOS Suite and its data. Exported backups and personal photos will be kept."
            )
        return remote(args, "uninstall", erase_data=True, homebrew=args.homebrew)
    return remote(args, args.action)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("build")
    for action in (
        "airplay",
        "export",
        "import",
        "plan",
        "status",
        "verify",
        "deploy",
        "install",
        "repair",
        "activate",
        "recover",
        "cancel",
        "disable",
        "reload",
        "uninstall",
    ):
        cmd = commands.add_parser(action)
        cmd.add_argument(
            "--tv", help="SSH destination, default git config tvos-suite.tv"
        )
        cmd.add_argument("--identity", default="~/.ssh/id_ed25519")
        if action == "airplay":
            cmd.add_argument(
                "operation",
                choices=[
                    "status",
                    "verify",
                    "deploy",
                    "remove",
                    "pack",
                    "install-package",
                    "remove-package",
                ],
            )
            cmd.add_argument("--runtime", type=Path)
            cmd.add_argument("--file", type=Path)
            cmd.add_argument("--sha256")
        if action in ("export", "import"):
            cmd.add_argument("file", type=Path)
            if action == "import":
                cmd.add_argument("--confirm", action="store_true")
        if action in ("deploy", "repair"):
            mode = cmd.add_mutually_exclusive_group()
            mode.add_argument(
                "--stage", action="store_true", help="Upload and verify only"
            )
            if action == "deploy":
                mode.add_argument(
                    "--on-standby",
                    action="store_true",
                    help="Queue for confirmed Active Standby",
                )
        if action == "install":
            cmd.add_argument("--ipk", type=Path, help="Register a fresh local IPK through Homebrew Channel")
        if action == "uninstall":
            cmd.add_argument("--homebrew", action="store_true", help="Use Homebrew Channel to remove the IPK")
            cmd.add_argument(
                "--confirm",
                action="store_true",
                help="Permanently remove tvOS Suite and all its data",
            )
    args = parser.parse_args()
    if args.action == "build":
        build()
    else:
        print(json.dumps(manage(args), indent=2, ensure_ascii=False))
