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
from typing import NamedTuple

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

class Service(NamedTuple):
    order: int
    command: str
    home: bool = False
    required: bool = False
    workdir: str = ""


# This registry is also executed standalone by the SSH and recovery entry points.
SERVICES = {
    "home": Service(60, "/usr/bin/python3 -Bu $data/shell/home.py", home=True, required=True),
    "apps": Service(61, "/bin/sh $data/inventory/start.sh", required=True),
    "audio": Service(61, "/usr/bin/python3 -Bu $data/audio/routes.py"),
    "shell": Service(62, "/usr/bin/python3 -Bu $data/shell/service.py", home=True, required=True),
    "snoopy": Service(63, "/usr/bin/python3 -B -m snoopy.webos_service", workdir="$app/screensaver"),
    "companion": Service(64, "/usr/bin/python3 -B $app/platform/webos/launcher_service.py $data/companion"),
    "resources": Service(65, "/bin/sh $data/inventory/resources.sh"),
    "maintenance": Service(66, "/usr/bin/python3 -Bu $app/platform/webos/maintenance/scheduler.py", required=True),
}
HOME_SERVICES = [name for name, spec in SERVICES.items() if spec.home]
SERVICE_HOOKS = {name: f"{spec.order}-tvos-suite-{name}" for name, spec in SERVICES.items()}
HOOKS = (RECOVERY, *SERVICE_HOOKS.values(), "70-tvos-suite-privacy")
COPIES = {"privacy/device_privacy.py": "platform/webos/device_privacy.py",
          "luna.py": "platform/webos/luna.py"}
for directory, modules in {
    "shell": ("home.py", "channel.py", "service.py", "selection.py", "cards.py", "remote.py",
              "volume.py", "saver.py", "saver_policy.py",
              "app_frames.py", "center_frames.py"),
    "inventory": ("start.sh", "resources.sh", "store_icons.py"),
    "audio": ("bus.py", "routes.py"),
    "maintenance": ("airplay_state.py",),
    "shelf": ("providers.py", "provider_kodi.py", "provider_webos.py", "provider_spotify.py"),
    "aerials": ("download.py", "catalog.json", "apple-root.pem"),
}.items():
    source = {"shelf": "shelf", "aerials": "screensaver/aerials"}.get(directory, "platform/webos/" + directory)
    for filename in modules:
        COPIES[f"{directory}/{filename}"] = f"{source}/{filename}"



def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def retired(name, previous):
    # Only the prior installation can authorize removal. Incoming manifests
    # never extend the write allowlist, even during a rename.
    if not previous or previous.get("id") != ID or name not in previous["files"]:
        return False
    group, sub = name.split("/", 1)
    if group == "hooks":
        return "/" not in sub and sub[0:2].isdigit() and sub[2:].startswith("-tvos-suite-")
    return (group == "support" and sub in previous.get("supportSources", {})
            and previous["files"][name] == previous["files"].get(
                "package/app/" + previous["supportSources"][sub]))


def target(name, previous=None):
    group, _, sub = name.partition("/")
    require(
        sub and all(s not in ("", ".", "..") for s in sub.split("/")) and "\\" not in name,
        "Invalid path: " + name,
    )
    if group == "package" and (
        sub.startswith(("app/", "assets/", "licenses/")) or sub in ("LICENSE", "NOTICE.md")
    ):
        root = APP
    elif group == "support" and (sub in COPIES or retired(name, previous)):
        root = DATA
    elif group == "hooks" and (sub in HOOKS or retired(name, previous)):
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
    (STATE / "transaction.py").unlink(missing_ok=True)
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
    previous = read(ACTIVE)
    old = previous.get("files", {})
    changes = {}
    for name in sorted(set(old) | set(m["files"])):
        actual = checksum(target(name, previous))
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
    previous = read(ACTIVE)
    total = sum(
        m["files"].get(n, {}).get("size", 0) + (target(n, previous).stat().st_size if changes[n] else 0)
        for n in changes
    )
    require(shutil.disk_usage(WORK).free > total + 32 * 1024**2, "Insufficient staging space")
    reserve = {}
    for name, old in changes.items():
        parent = target(name, previous).parent
        while not parent.exists():
            parent = parent.parent
        dev = parent.stat().st_dev
        size = m["files"].get(name, {}).get("size", 0)
        existing = target(name, previous).stat().st_size if old else 0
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
    m = {**m, "baseVersion": read(APP / "appinfo.json")["version"], "supportSources": dict(COPIES)}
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
    previous = read(ACTIVE)
    modes = {}
    for name, old in changes.items():
        if name in m["files"]:
            require(checksum(blob(name)) == m["files"][name]["sha256"], "Corrupt stage: " + name)
        if old:
            path = target(name, previous)
            modes[name] = stat.S_IMODE(path.stat().st_mode)
            atomic(backup(name), path.read_bytes())
            require(checksum(backup(name)) == old, "Source changed: " + name)
    return dict(pending, modes=modes, previous=previous)


def apply(tx):
    for name in tx["changes"]:
        entry = tx["manifest"]["files"].get(name)
        if entry:
            mode = 0o755 if name.endswith((".sh", "/snoopy/alpha64")) or name.startswith("hooks/") else 0o644
            if name.startswith("support/"):
                mode &= 0o700
            atomic(target(name), blob(name).read_bytes(), mode)
        else:
            remove(target(name, tx["previous"]))
    verify(tx["manifest"])


def stage_manager(tx, bootstrap):
    manager = STATE / "recover.py"
    require(not manager.is_symlink(), "Unexpected recovery link")
    require(digest(bootstrap) == tx["manifest"]["managerSha256"], "Manager differs from staged build")
    compile(bootstrap, "lifecycle.py", "exec")
    if manager.exists():
        old = manager.read_bytes()
        atomic(backup("manager"), old)
        tx["managerBefore"] = digest(old)
        tx["managerMode"] = stat.S_IMODE(manager.stat().st_mode)
    else:
        tx["managerBefore"] = None
    tx["managerAfter"] = digest(bootstrap)
    atomic(STATE / "transaction.py", bootstrap)


def commit(tx):
    # The boot hook continues to use the transaction engine until both
    # writes are durable. A cold boot before journal removal restores both.
    engine = (STATE / "transaction.py").read_bytes()
    require(digest(engine) == tx["managerAfter"], "Damaged transaction manager")
    atomic(STATE / "recover.py", engine)
    require(checksum(STATE / "recover.py") == tx["managerAfter"], "Manager write failed")
    save(ACTIVE, tx["manifest"])
    remove(JOURNAL)


def rollback(tx):
    if tx.get("managerBefore"):
        require(checksum(backup("manager")) == tx["managerBefore"], "Missing manager undo data")
    for name, old in tx["changes"].items():
        if old:
            require(checksum(backup(name)) == old, "Missing undo data: " + name)
    for name, old in tx["changes"].items():
        path = target(name, tx["previous"])
        if old:
            atomic(path, backup(name).read_bytes(), tx["modes"][name])
        elif path.exists():
            remove(path)
        require(checksum(path) == old, "Rollback failed: " + name)
    if "managerBefore" in tx:
        manager = STATE / "recover.py"
        if tx["managerBefore"] is None:
            manager.unlink(missing_ok=True)
        else:
            atomic(manager, backup("manager").read_bytes(), tx["managerMode"])
        require(checksum(manager) == tx["managerBefore"], "Manager rollback failed")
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


def stop_services(names=SERVICES):
    for name in reversed(list(names)):
        if active(name):
            run("systemctl", "stop", "tvos-suite-" + name + ".service", timeout=35)
            require(not active(name), name + " did not stop")


def start_services(names):
    for name in names:
        spec = SERVICES[name]
        if spec.home and not SELECTION.exists():
            continue
        try:
            if not active(name):
                run("sh", INIT / SERVICE_HOOKS[name], "transaction")
        except (OSError, subprocess.SubprocessError) as exc:
            if spec.required:
                raise
            print(f"Optional service {name} failed: {exc}", file=sys.stderr)
    for name in names:
        spec = SERVICES[name]
        if spec.required and (not spec.home or SELECTION.exists()):
            wait_for(lambda: active(name), 10, name + " unavailable")


def profile(action):
    res = run("python3", "-B", DATA / "shell/selection.py", action, timeout=30)
    return json.loads(res.stdout)


def restore_home():
    stop_services(HOME_SERVICES)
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


def home_ready():
    import socket
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as probe:
            probe.connect(str(CACHE / "home.sock"))
        return True
    except OSError:
        return False


def healthy(names):
    for name in names:
        if SERVICES[name].required:
            require(active(name), "Failed service: " + name)
    if "home" in names:
        # Remote support is optional. Verify the Home event loop independently.
        wait_for(home_ready, 10, "Home did not initialize")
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
    # SAM normally removes the package registration. Record the exact files we touched
    # so that only unchanged, application-specific leftovers can be cleaned up.
    save(STATE / "registration.json", {p.parent.name + "/" + p.name: checksum(p)
                                      for p in registration_files() if p.is_file()})


def activate(bootstrap, install=False, standby=False):
    require(not JOURNAL.exists(), "Recovery pending")
    require(not (STATE / "uninstall.json").exists(), "Resume uninstall first")
    if standby and (not read(PENDING).get("standby") or not standby_ready()):
        return {"deferred": True}
    tx = prepare()
    tx["services"] = [name for name in SERVICES if active(name)]
    tx["selected"] = SELECTION.exists()
    require(install or tx["selected"] or ACTIVE.exists(), "Use install for first setup")
    # A fresh installation presents setup without changing SAM or the idle app.
    reenable = install and ACTIVE.exists() and read(DATA / "setup.json").get("complete") is True
    names = [name for name in SERVICES if name not in HOME_SERVICES or reenable or tx["selected"]]
    require(not active("privacy"), "Wait for privacy configuration to finish")
    if standby and not standby_ready():
        return {"deferred": True}
    tx["expectedServices"] = names
    stage_manager(tx, bootstrap)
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
        start_services([name for name in names if name not in HOME_SERVICES])
        if not standby:
            try:
                present()
            except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
                stop_launcher()
                present()
        if reenable and not tx["selected"]:
            profile("enable")
        if "home" in names:
            start_services(HOME_SERVICES)
        healthy(names)
        if standby:
            # Keep undo files until the first natural presentation of Home.
            tx["trial"] = True
            save(JOURNAL, tx)
            return {"trial": tx["manifest"]["build"]}
        commit(tx)
    except BaseException:
        recover()
        raise
    cleanup()
    return {"installed": tx["manifest"]["build"], "services": names}


# Only dedicated suite directories belong to a full uninstall.
AIRPLAY = Path("/mnt/lg/appstore/tvos-suite-airplay")
LUNA_DEV = Path("/var/luna-service2-dev")
PRIVATE_TREES = (
    Path.home() / ".local/share" / ID,
    Path.home() / ".cache" / ID,
    Path.home() / ".config" / ID,
    Path("/media/internal/.tvos-suite/screensavers"),
    AIRPLAY,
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


def registration_files():
    return (LUNA_DEV / "manifests.d" / (ID + ".json"),
            LUNA_DEV / "client-permissions.d" / (ID + ".app.json"),
            LUNA_DEV / "roles.d" / (ID + ".app.json"))


def clear_registration():
    recorded = read(STATE / "registration.json")
    files = registration_files()
    remaining = [p for p in files if p.exists()]
    for path in remaining:
        require(path.resolve() == path and path.is_file()
                and recorded.get(path.parent.name + "/" + path.name) == checksum(path),
                "Unexpected registration file: " + str(path))
    if files[0] in remaining:
        luna("com.webos.service.bus/removeOneManifest", path=str(files[0]), prefix="")
    for path in remaining:
        path.unlink(missing_ok=True)


def restore_airplay(root):
    journal = DATA / "airplay-restore.json"
    if not journal.exists():
        return
    helper = root / "adapter/bridge.py"
    require(helper.resolve() == helper and helper.is_file()
            and read(root / "component.json") == {"id": "airplay", "format": 1},
            "AirPlay recovery helper unavailable")
    run("python3", "-B", helper, "--recover", DATA, timeout=35)
    require(not journal.exists(), "AirPlay restoration pending")


def uninstall():
    require(not JOURNAL.exists(), "Recover before uninstall")
    marker = STATE / "uninstall.json"
    pending = read(marker)
    require(not active("privacy"), "Wait for privacy configuration to finish")
    if not pending:
        manifest = read(ACTIVE)
        require(manifest.get("id") == ID, "Missing ownership manifest")
        owned = [name for name in manifest["files"] if name.startswith(("support/", "hooks/"))]
        for name in owned:
            target(name)
        status = restore_home()
        prior = status["selection"] or status["home"]
        require(prior and prior != ID, "No replacement Home")
        luna(SAM + "launch", id=prior)
        wait_for(lambda: foreground() == prior, 15, "Replacement Home did not open")
        services = [name for name in SERVICES if active(name)]
        stop_services()
        try:
            stop_launcher()
            restore_airplay(AIRPLAY)
            privacy = DATA / "privacy/device_privacy.py"
            if privacy.is_file():
                run("python3", "-B", privacy, "disable", timeout=45)
            cleanup()
            pending = {"id": ID, "home": prior, "files": owned}
            save(marker, pending)
        except BaseException:
            start_services(services)
            raise
    else:
        require(pending.get("id") == ID and not SELECTION.exists(), "Invalid uninstall state")
        stop_services()
        stop_launcher()
        restore_airplay(AIRPLAY)
    if (APP / "appinfo.json").is_file():
        require(read(APP / "appinfo.json").get("id") == ID, "Unexpected package")
        luna("com.webos.appInstallService/dev/remove", id=ID)
    wait_for(lambda: not (APP / "appinfo.json").exists(), 30, "IPK removal incomplete")
    clear_registration()
    for name in pending["files"]:
        require(name.startswith(("support/", "hooks/")), "Invalid uninstall path")
        target(name).unlink(missing_ok=True)
    for path in (*PRIVATE_TREES, CACHE):
        clear_owned(path)
    # Keep the retry marker until every destructive operation has succeeded.
    clear_owned(DATA, (DATA / "screensaver/photos", DATA / "backups", marker, DATA / ".lifecycle.lock"))
    remove(marker)
    STATE.rmdir()
    (DATA / ".lifecycle.lock").unlink(missing_ok=True)
    if not any(DATA.iterdir()):
        DATA.rmdir()
    return {"uninstalled": True, "home": pending["home"]}


def confirm_trial():
    tx = read(JOURNAL)
    if not tx.get("trial"):
        return
    try:
        wait_for(lambda: (STATE / "presented").exists(), 18, "No first frame after standby")
        require(running(), "Launcher exited during trial")
        verify(tx["manifest"])
        healthy(tx["expectedServices"])
        commit(tx)
    except Exception:
        recover()
        raise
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
        "uninstallPending": (STATE / "uninstall.json").exists(),
        "pending": read(PENDING).get("manifest", {}).get("build"),
        "queued": read(PENDING).get("standby", False),
        "trial": read(JOURNAL).get("trial", False),
        "recovery": JOURNAL.exists(),
        "selected": SELECTION.exists(),
        "setupComplete": read(DATA / "setup.json").get("complete") is True,
        "foreground": foreground(),
        "services": {name: active(name) for name in SERVICES},
        "remoteReady": active("home") and (CACHE / "remote-ready").is_file(),
    }


def dispatch(request, stream, bootstrap):
    action = request["action"]
    if (STATE / "uninstall.json").exists():
        require(action in ("status", "uninstall"), "Resume uninstall first")
    if action == "status":
        return status()
    if action == "plan":
        return plan(request["manifest"])
    if action == "verify":
        require(not JOURNAL.exists(), "Trial or recovery in progress")
        m = read(ACTIVE)
        require(m, "No installed manifest")
        verify(m)
        require(checksum(STATE / "recover.py") == m["managerSha256"], "Recovery manager differs")
        return status()
    if action == "confirm-trial":
        confirm_trial()
        return status()
    if action == "boot" and not JOURNAL.exists():
        # The IPK may have been removed from Homebrew Channel while powered off.
        if SELECTION.exists() and not (APP / "app/main.qml").is_file():
            run("python3", "-B", DATA / "shell/selection.py", "boot", timeout=40)
        return
    if action in ("recover", "boot"):
        recover()
        return {"recovered": True}
    require(not JOURNAL.exists(), "Run recover first")
    if action == "standby":
        require(ACTIVE.is_file(), "No managed installation")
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
            require(ACTIVE.is_file(), "First deployment must be interactive")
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
        resume = [name for name in HOME_SERVICES if active(name)]
        stop_services(resume)
        try:
            stop_launcher()
            present()
        finally:
            start_services(resume)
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
