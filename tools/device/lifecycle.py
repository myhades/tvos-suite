"""On-device update transaction. Manifests come from the installer, signed releases or the trusted SSH CLI."""

import hashlib
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ID = "com.myhades.tvossuite"
APP = Path("/media/developer/apps/usr/palm/applications") / ID
DATA = Path("/var/lib/tvos-suite")
INIT = Path("/var/lib/webosbrew/init.d")
STATE = DATA / "lifecycle"
WORK = Path("/mnt/lg/appstore/.tvos-suite-update")
ACTIVE = STATE / "installed.json"
JOURNAL = STATE / "transaction.json"
PENDING = WORK / "pending.json"
RECOVERY = "60-tvos-suite-recovery"
SERVICES = {
    "apps": "61-tvos-suite-apps",
    "shell": "62-tvos-suite-shell",
    "snoopy": "63-tvos-suite-snoopy",
    "companion": "64-tvos-suite-companion",
}
HOOKS = (RECOVERY, *SERVICES.values(), "70-tvos-suite-privacy")
COPIES = {
    "apps-watch.sh": "platform/webos/apps-watch.sh",
    "audio_bus.py": "platform/webos/audio_bus.py",
    "audio_routes.py": "platform/webos/audio_routes.py",
    "storeicons.py": "platform/webos/storeicons.py",
    "kodi.py": "shelf/kodi.py",
    "kodi_play.py": "shelf/kodi_play.py",
    "providers.py": "shelf/providers.py",
    "aerial-download.py": "screensaver/download.py",
    "apple-root.pem": "screensaver/apple-root.pem",
    "aerials.json": "screensaver/aerials.json",
    "privacy/device_privacy.py": "platform/webos/device_privacy.py",
}
for filename in (
    "app_frames.py",
    "center_frames.py",
    "home_profile.py",
    "home_remote.py",
    "home_session.py",
    "saver_policy.py",
    "home-service.sh",
):
    COPIES["shell/" + filename] = "platform/webos/" + filename


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def target(name):
    group, _, sub = name.partition("/")
    require(
        sub and all(s not in ("", ".", "..") for s in sub.split("/")) and "\\" not in name,
        "Invalid path: " + name,
    )
    if group == "package" and (
        sub.startswith(("app/", "assets/", "licenses/")) or sub in ("LICENSE", "NOTICE.md")
    ):
        root = APP
    elif group == "support" and sub in COPIES:
        root = DATA
    elif group == "hooks" and sub in HOOKS:
        root = INIT
    else:
        raise ValueError("Unmanaged path: " + name)
    path = root / sub
    require(not root.is_symlink() and path.resolve() == root.resolve() / sub, "Unexpected link: " + name)
    require(not path.exists() or path.is_file(), "Expected regular file: " + name)
    return path


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    return json.loads(path.read_bytes()) if path.exists() else {}


def sync_dir(path):
    fd = os.open(path, os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def atomic(path, data, mode=0o600):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".suite-")
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            os.fchmod(fd, mode)
            os.fsync(fd)
        os.replace(tmp, path)
        sync_dir(path.parent)
    finally:
        Path(tmp).unlink(missing_ok=True)


def save(path, data):
    atomic(path, json.dumps(data, sort_keys=True).encode())


def remove(path):
    path.unlink(missing_ok=True)
    sync_dir(path.parent)


def checksum(path):
    return digest(path.read_bytes()) if path.is_file() else None


def private(path):
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    require(
        not path.is_symlink() and path.stat().st_uid == os.geteuid() and not path.stat().st_mode & 0o077,
        "Unsafe working directory: " + str(path),
    )


def cleanup():
    require(not JOURNAL.exists(), "Recovery still pending")
    if WORK.exists():
        private(WORK)
        marker = WORK / ".owner"
        require(
            not WORK.is_mount()
            and not marker.is_symlink()
            and marker.is_file()
            and marker.read_bytes() == ID.encode(),
            "Unrecognized staging directory",
        )
        shutil.rmtree(WORK)
    (STATE / "next.py").unlink(missing_ok=True)
    (STATE / "presented").unlink(missing_ok=True)


def check_manifest(m):
    require(m["format"] == 1 and m["id"] == ID, "Incompatible manifest")
    info = read(APP / "appinfo.json")
    # SAM owns the base package. A managed runtime can advance independently.
    active_manifest = read(ACTIVE)
    base = active_manifest.get("baseVersion", active_manifest.get("version"))
    require(
        info.get("id") == ID and (
            info.get("version") == m["version"]
            or (active_manifest.get("id") == ID and info.get("version") == base)
        ),
        "Install the matching base IPK before deploying this runtime",
    )
    files = m["files"]
    require("package/app/main.qml" in files, "Missing launcher")
    require("package/app/platform/webos/qml_permissions.py" in files, "Missing QML permission helper")
    for name, entry in files.items():
        target(name)
        require(len(entry["sha256"]) == 64 and entry["size"] >= 0, "Invalid manifest entry")
    for dst, src in COPIES.items():
        require(files["support/" + dst] == files["package/app/" + src], "Service copy mismatch: " + dst)
    for service in HOOKS:
        require("hooks/" + service in files, "Missing startup hook")


def plan(m):
    check_manifest(m)
    old = read(ACTIVE).get("files", {})
    changes = {}
    for name in sorted(set(old) | set(m["files"])):
        actual = checksum(target(name))
        desired = m["files"].get(name, {}).get("sha256")
        if actual != desired:
            require(desired or actual == old[name]["sha256"], "Modified obsolete file: " + name)
            changes[name] = actual
    return changes


def blob(name):
    return WORK / "payload" / digest(name.encode())


def stage(m, expected, stream, standby=False, repair=False):
    require(not JOURNAL.exists(), "Recover the interrupted transaction first")
    changes = plan(m)
    require(changes == expected, "TV changed while preparing, re-plan")
    cleanup()
    private(WORK)
    atomic(WORK / ".owner", ID.encode())
    total = sum(
        m["files"].get(n, {}).get("size", 0) + (target(n).stat().st_size if changes[n] else 0)
        for n in changes
    )
    require(shutil.disk_usage(WORK).free > total + 32 * 1024**2, "Insufficient staging space")
    reserve = {}
    for name, old in changes.items():
        parent = target(name).parent
        while not parent.exists():
            parent = parent.parent
        dev = parent.stat().st_dev
        size = m["files"].get(name, {}).get("size", 0)
        existing = target(name).stat().st_size if old else 0
        reserve[dev] = reserve.get(dev, 0) + max(0, size - existing)
        overhead = total if dev == WORK.stat().st_dev else 0
        require(
            shutil.disk_usage(parent).free >= reserve[dev] + overhead + max(size, existing) + 8 * 1024**2,
            "Insufficient target space: " + str(parent),
        )
    for name in sorted(changes):
        entry = m["files"].get(name)
        if not entry:
            continue
        data = stream.read(entry["size"])
        require(len(data) == entry["size"] and digest(data) == entry["sha256"], "Bad upload: " + name)
        if name.endswith(".py"):
            compile(data, name, "exec")
        if name.endswith(".sh") or name.startswith("hooks/"):
            subprocess.run(["sh", "-n"], input=data, check=True)
        if name.endswith("/snoopy/alpha64"):
            require(data[:5] == b"\x7fELF\x02" and data[18:20] == b"\xb7\x00", "Expected AArch64 ELF: " + name)
        if name.endswith(".so"):
            require(data[:5] == b"\x7fELF\x01" and data[18:20] == b"\x28\x00", "Expected ARM ELF: " + name)
        atomic(blob(name), data)
    m = {**m, "baseVersion": read(APP / "appinfo.json")["version"]}
    save(PENDING, {"manifest": m, "changes": changes, "standby": standby, "repair": repair})
    return {"staged": m["build"], "changed": len(changes)}


def verify(m):
    bad = plan(m)
    require(not bad, "Runtime differs: " + ", ".join(list(bad)[:8]))


def backup(name):
    return WORK / "undo" / digest(name.encode())


def prepare():
    pending = read(PENDING)
    require(pending, "No staged deployment")
    m, changes = pending["manifest"], pending["changes"]
    require(plan(m) == changes, "Live files changed since staging")
    modes = {}
    for name, old in changes.items():
        if name in m["files"]:
            require(checksum(blob(name)) == m["files"][name]["sha256"], "Corrupt stage: " + name)
        if old:
            path = target(name)
            modes[name] = stat.S_IMODE(path.stat().st_mode)
            atomic(backup(name), path.read_bytes())
            require(checksum(backup(name)) == old, "Source changed: " + name)
    return dict(pending, modes=modes, previous=read(ACTIVE))


def apply(tx):
    for name in tx["changes"]:
        entry = tx["manifest"]["files"].get(name)
        if entry:
            mode = 0o755 if name.endswith((".sh", "/snoopy/alpha64")) or name.startswith("hooks/") else 0o644
            if name.startswith("support/"):
                mode &= 0o700
            atomic(target(name), blob(name).read_bytes(), mode)
        else:
            remove(target(name))
    verify(tx["manifest"])


def rollback(tx):
    for name, old in tx["changes"].items():
        if old:
            require(checksum(backup(name)) == old, "Missing undo data: " + name)
    for name, old in tx["changes"].items():
        path = target(name)
        if old:
            atomic(path, backup(name).read_bytes(), tx["modes"][name])
        elif path.exists():
            remove(path)
        require(checksum(path) == old, "Rollback failed: " + name)
    if tx["previous"]:
        save(ACTIVE, tx["previous"])
    else:
        remove(ACTIVE)


SAM = "com.webos.applicationManager/"
CACHE = Path("/tmp/tvos-suite-app-frames")
SELECTION = DATA / "shell/selection.json"


def run(*args, check=True, timeout=20, stdin=subprocess.DEVNULL):
    return subprocess.run(args, stdin=stdin, capture_output=True, text=True, timeout=timeout, check=check)


def luna(method, **params):
    # Keep stdin open until the bus reply arrives. Some builds exit on EOF.
    rd, wr = os.pipe()
    try:
        result = run(
            "luna-send", "-w", "5000", "-n", "1", "luna://" + method, json.dumps(params), timeout=7, stdin=rd
        )
    finally:
        os.close(rd)
        os.close(wr)
    reply = json.loads(result.stdout)
    require(reply.get("returnValue"), method + " failed: " + str(reply.get("errorText")))
    return reply


def foreground():
    return luna(SAM + "getForegroundAppInfo").get("appId")


def active(name):
    return (
        run("systemctl", "is-active", "--quiet", "tvos-suite-" + name + ".service", check=False).returncode
        == 0
    )


def wait_for(test, seconds, message):
    until = time.monotonic() + seconds
    while not test():
        require(time.monotonic() < until, message)
        time.sleep(0.25)


def running():
    return any(p.get("id") == ID for p in luna(SAM + "running").get("running", []))


def stop_launcher():
    if running():
        luna(SAM + "closeByAppId", id=ID)
        wait_for(lambda: not running(), 9, "Launcher still running")


def stop_services():
    for name in ("shell", "apps", "companion", "snoopy"):
        if active(name):
            run("systemctl", "stop", "tvos-suite-" + name + ".service", timeout=35)
            require(not active(name), name + " did not stop")


def start_services(names):
    for name in names:
        if name == "shell" and not SELECTION.exists():
            continue
        if not active(name):
            run("sh", INIT / SERVICES[name], "transaction")
    for name in names:
        if name != "shell" or SELECTION.exists():
            wait_for(lambda: active(name), 10, name + " unavailable")


def profile(action):
    res = run("python3", "-B", DATA / "shell/home_profile.py", action, timeout=30)
    return json.loads(res.stdout)


def restore_home():
    if active("shell"):
        run("systemctl", "stop", "tvos-suite-shell.service")
    status = profile("disable")
    require(all(status[k] != ID for k in ("selection", "home", "idle")), "Home still points to suite")
    return status


def present():
    # The QML root acknowledges only after a frame swap and another event loop turn.
    import secrets
    from http.server import BaseHTTPRequestHandler, HTTPServer

    nonce = secrets.token_hex(16)

    class Probe(BaseHTTPRequestHandler):
        timeout = 1

        def do_GET(self):
            if self.path != "/presented/" + nonce:
                self.send_error(404)
                return
            self.server.presented = True
            self.send_response(204)
            self.end_headers()

        def log_message(self, *args):
            pass

    with HTTPServer(("127.0.0.1", 47992), Probe) as server:
        server.presented = False
        server.timeout = 0.5
        server.socket.settimeout(0.5)
        luna(SAM + "launch", id=ID, params={"suiteProbe": nonce})
        deadline = time.monotonic() + 18
        while not server.presented:
            require(time.monotonic() < deadline, "No first-frame confirmation")
            server.handle_request()
    time.sleep(1)
    require(running() and foreground() == ID, "Home did not stay visible")


def healthy(names):
    for name in names:
        require(active(name), "Failed service: " + name)
    if "shell" in names:
        if luna("com.webos.service.tvpower/power/getPowerState").get("state") == "Active":
            wait_for(lambda: (CACHE / "remote-ready").is_file(), 10, "Remote did not initialize")
        status = profile("status")
        require(all(status[k] == ID for k in ("home", "idle", "selection")), "Home not selected")


def recover():
    tx = read(JOURNAL)
    if not tx:
        return
    stop_services()
    stop_launcher()
    if not tx["selected"] and SELECTION.exists():
        restore_home()
    try:
        rollback(tx)
        start_services(tx["services"])
        if tx["selected"]:
            healthy(tx["services"])
    except Exception:
        if SELECTION.exists():
            restore_home()
        raise
    remove(JOURNAL)
    cleanup()


def in_standby():
    # Screen Off and Screen Saver can both accompany ongoing audio.
    return luna("com.webos.service.tvpower/power/getPowerState").get("state") == "Active Standby"


def standby_ready():
    return in_standby() and not running() and not active("privacy")


def ensure_qml_permissions():
    run("python3", "-B", APP / "app/platform/webos/qml_permissions.py", timeout=55)


def activate(bootstrap, install=False, standby=False):
    require(not JOURNAL.exists(), "Recovery pending")
    if standby and (not read(PENDING).get("standby") or not standby_ready()):
        return {"deferred": True}
    tx = prepare()
    tx["services"] = [name for name in SERVICES if active(name)]
    tx["selected"] = SELECTION.exists()
    require(install or tx["selected"] or ACTIVE.exists(), "Use install for first setup")
    names = [name for name in SERVICES if name != "shell" or install or tx["selected"]]
    require(not active("privacy"), "Wait for privacy configuration to finish")
    # Keep recovery outside the IPK, independent of all Qt and AirPlay binaries.
    atomic(STATE / "recover.py", bootstrap)
    if standby and not standby_ready():
        return {"deferred": True}
    (STATE / "presented").unlink(missing_ok=True)
    recovery = "hooks/" + RECOVERY
    if recovery in tx["changes"]:
        atomic(target(recovery), blob(recovery).read_bytes(), 0o755)
    save(JOURNAL, tx)
    try:
        stop_services()
        if standby:
            require(standby_ready(), "Power state changed before activation")
        else:
            stop_launcher()
        apply(tx)
        if install or tx["repair"]:
            ensure_qml_permissions()
        for directory in ("photos", "aerials", "thumbnails"):
            (DATA / "screensaver" / directory).mkdir(parents=True, exist_ok=True)
        start_services([name for name in names if name != "shell"])
        if not standby:
            try:
                present()
            except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
                stop_launcher()
                present()
        if install and not tx["selected"]:
            profile("enable")
        if "shell" in names:
            if CACHE.is_dir() and not CACHE.is_symlink():
                (CACHE / "remote-ready").unlink(missing_ok=True)
            start_services(["shell"])
        healthy(names)
        if standby:
            # Keep undo files until the first natural presentation of Home.
            tx["trial"] = True
            save(JOURNAL, tx)
            return {"trial": tx["manifest"]["build"]}
        save(ACTIVE, tx["manifest"])
        remove(JOURNAL)
    except BaseException:
        recover()
        raise
    cleanup()
    return {"installed": tx["manifest"]["build"], "services": names}


# Only dedicated suite directories belong to a full uninstall.
PRIVATE_TREES = (
    Path.home() / ".local/share" / ID,
    Path.home() / ".cache" / ID,
    Path.home() / ".config" / ID,
    Path("/media/internal/.tvos-suite/screensavers"),
    Path("/mnt/lg/appstore/tvos-suite-airplay"),
    Path("/run/tvos-suite-privacy"),
)


def clear_owned(path, keep=()):
    if path in keep or not os.path.lexists(path):
        return
    if path.is_symlink() or not path.is_dir():
        path.unlink()
        return
    require(not path.is_mount(), "Refusing to erase mounted storage: " + str(path))
    for child in path.iterdir():
        clear_owned(child, keep)
    if not any(path.iterdir()):
        path.rmdir()


def uninstall():
    require(not JOURNAL.exists(), "Recover before uninstall")
    require(read(ACTIVE), "Missing ownership manifest")
    require(not active("privacy"), "Wait for privacy configuration to finish")
    status = restore_home()
    prior = status["selection"] or status["home"]
    require(prior and prior != ID, "No replacement Home")
    luna(SAM + "launch", id=prior)
    wait_for(lambda: foreground() == prior, 15, "Replacement Home did not open")
    stop_services()
    stop_launcher()
    privacy = DATA / "privacy/device_privacy.py"
    if privacy.is_file():
        run("python3", "-B", privacy, "disable", timeout=45)
    if (APP / "appinfo.json").is_file():
        require(read(APP / "appinfo.json").get("id") == ID, "Unexpected package")
        luna("com.webos.appInstallService/dev/remove", id=ID)
    wait_for(lambda: not (APP / "appinfo.json").exists(), 30, "IPK removal incomplete")
    for name in read(ACTIVE)["files"]:
        if name.startswith(("support/", "hooks/")):
            target(name).unlink(missing_ok=True)
    cleanup()
    for path in (*PRIVATE_TREES, CACHE):
        clear_owned(path)
    # The photo input folder and exported copies are user documents.
    clear_owned(DATA, (DATA / "screensaver/photos", DATA / "backups"))
    return {"uninstalled": True, "home": prior}


def confirm_trial():
    tx = read(JOURNAL)
    if not tx.get("trial"):
        return
    try:
        wait_for(lambda: (STATE / "presented").exists(), 18, "No first frame after standby")
        require(running(), "Launcher exited during trial")
        verify(tx["manifest"])
        healthy(tx["services"])
    except Exception:
        recover()
        raise
    save(ACTIVE, tx["manifest"])
    remove(JOURNAL)
    cleanup()


def install_local():
    # The package manager has registered the base IPK. Verify bundled content
    # before writing anything outside the app directory or selecting Home.
    import io

    bundle = APP / "bootstrap"
    manifest = read(bundle / "runtime.json")
    require(not ACTIVE.exists(), "Use a runtime update for an existing installation")
    changes = plan(manifest)
    payload = io.BytesIO()
    for name in sorted(changes):
        group, sub = name.split("/", 1)
        require(group in ("hooks", "support"), "Base package mismatch: " + name)
        source = bundle / name if group == "hooks" else APP / "app" / COPIES[sub]
        payload.write(source.read_bytes())
    payload.seek(0)
    stage(manifest, changes, payload)
    return activate((bundle / "lifecycle.py").read_bytes(), install=True)


def status():
    return {
        "installed": read(ACTIVE).get("build"),
        "pending": read(PENDING).get("manifest", {}).get("build"),
        "queued": read(PENDING).get("standby", False),
        "trial": read(JOURNAL).get("trial", False),
        "recovery": JOURNAL.exists(),
        "selected": SELECTION.exists(),
        "foreground": foreground(),
        "services": {name: active(name) for name in SERVICES},
    }


def dispatch(request, stream, bootstrap):
    action = request["action"]
    if action == "status":
        return status()
    if action == "plan":
        return plan(request["manifest"])
    if action == "verify":
        require(not JOURNAL.exists(), "Trial or recovery in progress")
        m = read(ACTIVE)
        require(m, "No installed manifest")
        verify(m)
        return status()
    if action == "confirm-trial":
        confirm_trial()
        return status()
    if action == "boot" and not JOURNAL.exists():
        # The IPK may have been removed from Homebrew Channel while powered off.
        if SELECTION.exists() and not (APP / "app/main.qml").is_file():
            run("python3", "-B", DATA / "shell/home_profile.py", "boot", timeout=40)
        return
    if action in ("recover", "boot"):
        recover()
        return {"recovered": True}
    require(not JOURNAL.exists(), "Run recover first")
    if action == "standby":
        require(SELECTION.is_file() and ACTIVE.is_file(), "No managed Home installation")
        pending = read(PENDING)
        if pending.get("automatic") and not (DATA / "automatic-updates").exists():
            cleanup()
            return {"cancelled": True}
        if pending.get("standby") and in_standby() and not active("privacy") and running():
            # The launcher can remain prewarmed after power-off. Never close another app.
            if not in_standby():
                return {"deferred": True}
            stop_launcher()
        return activate(bootstrap, standby=True)
    if action == "install-local":
        return install_local()
    if action == "stage":
        standby = request.get("standby", False)
        if standby:
            require(ACTIVE.is_file() and SELECTION.is_file(), "First deployment must be interactive")
        try:
            result = stage(
                request["manifest"], request["changes"], stream, standby, request.get("repair", False)
            )
        except Exception:
            if not PENDING.exists():
                cleanup()
            raise
        if standby:
            atomic(STATE / "next.py", bootstrap)
        return result
    if action in ("install", "activate"):
        require(
            request.get("build") == read(PENDING).get("manifest", {}).get("build"), "Staged build has changed"
        )
        return activate(bootstrap, install=action == "install")
    if action == "cancel":
        cleanup()
        return {"cancelled": True}
    if action == "disable":
        cleanup()
        return restore_home()
    if action == "uninstall":
        require(request.get("erase_data") is True, "Confirm removal of all suite data")
        return uninstall()
    if action == "reload":
        shell = active("shell")
        if shell:
            run("systemctl", "stop", "tvos-suite-shell.service")
        try:
            stop_launcher()
            present()
        finally:
            if shell:
                start_services(["shell"])
        return status()
    raise ValueError(action)


def main(request, stream, bootstrap):
    if request["action"] in ("plan", "status", "verify"):
        return dispatch(request, stream, bootstrap)
    import fcntl

    private(DATA)
    private(STATE)
    with (DATA / ".lifecycle.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return dispatch(request, stream, bootstrap)


if __name__ == "__main__":
    os.umask(0o022)
    if len(sys.argv) == 2 and sys.argv[1] in (
        "boot",
        "recover",
        "status",
        "verify",
        "install-local",
        "disable",
        "activate",
        "cancel",
        "standby",
        "confirm-trial",
    ):
        print(
            json.dumps(
                main(
                    {"action": sys.argv[1], "build": read(PENDING).get("manifest", {}).get("build")},
                    None,
                    Path(__file__).read_bytes(),
                )
            )
        )
    elif len(sys.argv) == 1 and "BOOTSTRAP_SOURCE" in globals():
        stream = sys.stdin.buffer
        request = json.loads(stream.readline())
        print(json.dumps(main(request, stream, globals()["BOOTSTRAP_SOURCE"])))
    else:
        raise SystemExit("Expected a lifecycle command")
