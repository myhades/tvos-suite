"""Apply one development batch on the TV and restore it if launch fails."""
import base64
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

APP_ID = "com.myhades.tvossuite"
APP = Path("/media/developer/apps/usr/palm/applications") / APP_ID
BACKUPS = Path("/var/lib/tvos-suite/backups")


def sam(method, args):
    with subprocess.Popen(["luna-send", "-w", "6000", "-n", "1",
                           "luna://com.webos.applicationManager/" + method, json.dumps(args)],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        proc.wait(timeout=8)
        return json.load(proc.stdout)


def foreground():
    return sam("getForegroundAppInfo", {}).get("appId")


def running():
    for proc in Path("/proc").glob("[0-9]*"):
        try:
            args = (proc / "cmdline").read_bytes().split(b"\0")
        except OSError:
            continue
        if args and args[0].endswith(b"qml-runner") and any(APP_ID.encode() in a for a in args):
            return True
    return False


def close():
    if running():
        sam("closeByAppId", {"id": APP_ID})
        for _ in range(30):
            if not running():
                return
            time.sleep(.2)
        raise RuntimeError("Launcher did not close")


def launch():
    if not sam("launch", {"id": APP_ID}).get("returnValue"):
        raise RuntimeError("Launch request failed")
    for _ in range(25):
        if foreground() == APP_ID:
            time.sleep(2)
            if running() and foreground() == APP_ID:
                return
        time.sleep(.3)
    raise RuntimeError("Launcher did not stay in foreground")


def main():
    request = json.load(sys.stdin)
    if json.loads((APP / "appinfo.json").read_text())["version"] != request["version"]:
        raise RuntimeError("TV and checkout versions differ")
    with tempfile.TemporaryDirectory(dir=APP) as tmp:
        stage = Path(tmp)
        changes = []
        for name, encoded in request["files"].items():
            path = Path(name)
            plugin = name in {"app/platform/webos/audio/qmldir", "app/platform/webos/audio/libnavigationaudio.so",
                               "app/platform/webos/center/libcenterfeed.so", "app/platform/webos/center/libcenterpixels.so"}
            if (path.parts[:1] != ("app",) or ".." in path.parts or
                    (not plugin and path.suffix not in {".qml", ".js"} and path.name != "qmldir")):
                raise ValueError("Invalid runtime path")
            target = APP / path
            if target.resolve() != APP.resolve() / path:
                raise ValueError("Unexpected symlink")
            data = base64.b64decode(encoded, validate=True)
            if target.is_file() and target.read_bytes() == data:
                continue
            new = stage / name
            new.parent.mkdir(parents=True, exist_ok=True)
            new.write_bytes(data)
            st = (target if target.exists() else APP / "app/main.qml").stat()
            os.chown(new, st.st_uid, st.st_gid)
            new.chmod(st.st_mode & 0o777)
            changes.append(target)
        backup = None
        old = set()
        if changes:
            backup = Path(tempfile.mkdtemp(prefix="qml-", dir=BACKUPS))
            for target in changes:
                if target.exists():
                    relative = target.relative_to(APP)
                    copy = backup / relative
                    copy.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(target, copy)
                    os.chown(copy, target.stat().st_uid, target.stat().st_gid)
                    old.add(relative)
        close()
        applied = []
        try:
            for target in changes:
                target.parent.mkdir(parents=True, exist_ok=True)
                os.replace(stage / target.relative_to(APP), target)
                applied.append(target)
            launch()
        except Exception:
            close()
            for target in reversed(applied):
                relative = target.relative_to(APP)
                if relative in old:
                    src = backup / relative
                    shutil.copy2(src, target)
                    os.chown(target, src.stat().st_uid, src.stat().st_gid)
                else:
                    target.unlink()
            launch()
            raise
        print("Launcher active.", len(changes), "files updated.", "Backup: " + str(backup) if backup else "")


if __name__ == "__main__":
    BACKUPS.mkdir(parents=True, exist_ok=True)
    with (BACKUPS / ".qml-deploy.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        main()
