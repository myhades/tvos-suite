"""On-device update transaction. Manifests come from the installer, signed releases or the trusted SSH CLI."""

import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import NamedTuple

ID = "io.github.myhades.tvossuite"
APP = Path("/media/developer/apps/usr/palm/applications") / ID
DATA = Path("/var/lib/tvos-suite")
LIBRARY = Path("/media/internal/tvos_suite")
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
    "shell": Service(62, "/usr/bin/python3 -Bu $data/shell/service.py", home=True),
    "snoopy": Service(63, "/usr/bin/python3 -B -m snoopy.webos_service", workdir="$app/screensaver"),
    "companion": Service(64, "/usr/bin/python3 -B $app/platform/webos/launcher_service.py $data/companion", required=True),
    "resources": Service(65, "/bin/sh $data/inventory/resources.sh"),
    "maintenance": Service(66, "/usr/bin/python3 -Bu $app/platform/webos/maintenance/scheduler.py"),
}
HOME_SERVICES = [name for name, spec in SERVICES.items() if spec.home]
SERVICE_HOOKS = {name: f"{spec.order}-tvos-suite-{name}" for name, spec in SERVICES.items()}
HOOKS = (RECOVERY, *SERVICE_HOOKS.values(), "70-tvos-suite-privacy")
COPIES = {"privacy/device_privacy.py": "platform/webos/device_privacy.py",
          "luna.py": "platform/webos/luna.py"}
for directory, modules in {
    "shell": ("home.py", "chooser.py", "channel.py", "service.py", "selection.py", "cards.py", "remote.py",
              "volume.py", "saver.py", "saver_policy.py",
              "app_frames.py", "center_frames.py"),
    "inventory": ("start.sh", "resources.sh", "store_icons.py"),
    "audio": ("bus.py", "routes.py"),
    "maintenance": ("airplay_state.py",),
    "shelf": ("adapters.py", "converters.py", "defaults.json", "providers.py", "provider_apple.py", "provider_kodi.py", "provider_webos.py", "provider_spotify.py"),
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


def hook_source(path):
    # This directory survives SAM replacing or removing the IPK. In particular,
    # the recovery hook must still work when the package no longer exists.
    source = STATE / "hooks" / path.name
    require(source.resolve() == source and not source.is_symlink()
            and (not source.exists() or source.is_file()), "Unsafe startup script: " + path.name)
    return source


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
    expected = root.resolve() / sub
    if group == "hooks":
        source = hook_source(path)
        if path.is_symlink():
            require(os.readlink(path) == str(source), "Unexpected startup link: " + name)
            expected = source
    require(not root.is_symlink() and path.resolve() == expected, "Unexpected link: " + name)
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
    (STATE / "software.json").unlink(missing_ok=True)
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
        path = target(name, previous)
        actual = checksum(path)
        desired = m["files"].get(name, {}).get("sha256")
        if actual and name not in old and previous and not name.startswith("package/"):
            require(actual == desired, "Unowned file at new destination: " + name)
        migrate = desired and name.startswith("hooks/") and not path.is_symlink()
        if actual != desired or migrate:
            require(desired or actual == old[name]["sha256"], "Modified obsolete file: " + name)
            changes[name] = actual
    return changes


def blob(name):
    return WORK / "payload" / digest(name.encode())


def stage(m, expected, stream, standby=False, repair=False, package=None):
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
        if package and name.startswith("package/"):
            continue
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
    m = {**m, "baseVersion": read(APP / "appinfo.json")["version"],
         "supportSources": dict(COPIES), "serviceHooks": dict(SERVICE_HOOKS)}
    pending = {"manifest": m, "changes": changes, "standby": standby, "repair": repair}
    if package:
        # Homebrew owns the application tree. The transaction owns hooks, helper
        # copies, and the short-lived installer needed even if SAM replaces us.
        path, expected_hash, helper, manager = package
        m["baseVersion"] = m["version"]
        atomic(WORK / "ipk.py", helper)
        os.replace(path, WORK / "next.ipk")
        sync_dir(WORK)
        pending["ipk"] = {"sha256": expected_hash, "helper": digest(helper)}
        # Older updaters call this new manager with their own IPK reader.
        # Stage the new cover before confirmation, while the old card is intact.
        if all("package/" + n in m["files"] for n in COVER_FILES):
            from types import SimpleNamespace
            reader = SimpleNamespace(ID=ID, require=require)
            assets = package_tools(pending).contents(reader, WORK / "next.ipk", set(COVER_FILES))
            for n, data in assets.items():
                require(digest(data) == m["files"]["package/" + n]["sha256"], "Damaged cover")
                atomic(WORK / "cover" / n, data)
        if standby:
            pending["automatic"] = True
            atomic(STATE / "next.py", manager)
    save(PENDING, pending)
    return {"staged": m["build"], "changed": len(changes)}


def verify(m):
    bad = plan(m)
    require(not bad, "Runtime differs: " + ", ".join(list(bad)[:8]))


def backup(name):
    return WORK / "undo" / digest(name.encode())


def package_tools(tx):
    import types
    data = (WORK / "ipk.py").read_bytes()
    require(digest(data) == tx["ipk"]["helper"], "Damaged package helper")
    module = types.ModuleType("transaction_ipk")
    exec(compile(data, "ipk.py", "exec"), module.__dict__)
    return module


def register_package(tx, undo=False):
    name = "previous.ipk" if undo else "next.ipk"
    expected = tx["ipk"]["previous" if undo else "sha256"]
    version = (tx["previous"] if undo else tx["manifest"])["baseVersion"]
    package_tools(tx).register(WORK / name, expected, ID)
    require(read(APP / "appinfo.json").get("version") == version
            and luna(SAM + "getAppInfo", id=ID)["appInfo"].get("version") == version,
            "Package registration differs")
    ensure_qml_permissions()


def prepare():
    pending = read(PENDING)
    require(pending, "No staged deployment")
    m, changes = pending["manifest"], pending["changes"]
    require(plan(m) == changes, "Live files changed since staging")
    previous = read(ACTIVE)
    if pending.get("ipk"):
        helper = package_tools(pending)
        require(helper.file_hash(WORK / "next.ipk") == pending["ipk"]["sha256"], "Damaged IPK")
        require(previous.get("baseVersion") == read(APP / "appinfo.json")["version"],
                "Registered version changed")
        pending["ipk"]["previous"] = helper.preserve(APP, ID, previous, WORK)
        installed_size = sum(e["size"] for n, e in m["files"].items() if n.startswith("package/"))
        require(shutil.disk_usage(WORK).free > installed_size + 64 * 1024**2,
                "Insufficient package installation space")
        require(shutil.disk_usage("/tmp").free > max((WORK / n).stat().st_size
                for n in ("next.ipk", "previous.ipk")) + 32 * 1024**2, "Insufficient Homebrew space")
    modes, links = {}, []
    for name, old in changes.items():
        if pending.get("ipk") and name.startswith("package/"):
            continue
        if name in m["files"]:
            require(checksum(blob(name)) == m["files"][name]["sha256"], "Corrupt stage: " + name)
        if old:
            path = target(name, previous)
            if path.is_symlink():
                links.append(name)
            modes[name] = stat.S_IMODE(path.stat().st_mode)
            atomic(backup(name), path.read_bytes())
            require(checksum(backup(name)) == old, "Source changed: " + name)
    return dict(pending, modes=modes, links=links, previous=previous)


def install_hook(path, data):
    source = hook_source(path)
    private(source.parent)
    atomic(source, data, 0o755)
    if path.is_symlink():
        return  # target() already checked this link
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(".suite-" + os.urandom(8).hex())
    temporary.symlink_to(source)
    try:
        os.replace(temporary, path)
        sync_dir(path.parent)
    finally:
        temporary.unlink(missing_ok=True)


def discard_file(path):
    if path.is_symlink():
        require(path.parent == INIT, "Unexpected link during removal")
        remove(path)
        hook_source(path).unlink(missing_ok=True)
    elif path.exists():
        remove(path)


def install_file(name, data):
    if name.startswith("hooks/"):
        install_hook(target(name), data)
        return
    mode = 0o755 if name.endswith((".sh", "/snoopy/alpha64")) else 0o644
    if name.startswith("support/"):
        mode &= 0o700
    atomic(target(name), data, mode)


def qml_cache_files():
    # Qt uses XDG_CACHE_HOME/<application>/qmlcache, alongside non-QML data.
    folder = DATA / "cache" / ID / "qmlcache"
    if folder.resolve() != folder or not folder.is_dir() or folder.is_mount():
        return
    for path in folder.iterdir():
        if path.suffix in (".qmlc", ".jsc") and not path.is_symlink() and path.is_file():
            yield path


def invalidate_qml_cache():
    # A rollback can restore a different source with the same package mtime.
    # Cache maintenance must never prevent recovery or activating a valid IPK.
    try:
        for path in qml_cache_files():
            path.unlink(missing_ok=True)
    except OSError as exc:
        print("Could not clear QML cache:", exc, file=sys.stderr)


def apply(tx):
    for name in tx["changes"]:
        entry = tx["manifest"]["files"].get(name)
        if tx.get("ipk") and name.startswith("package/"):
            # SAM removes files from its old package, but developer deployments
            # can also have owned files which SAM has never seen.
            if not entry:
                path = target(name, tx["previous"])
                if path.exists():
                    require(checksum(path) == tx["changes"][name], "Obsolete file changed")
                    remove(path)
            continue
        if entry:
            install_file(name, blob(name).read_bytes())
        else:
            discard_file(target(name, tx["previous"]))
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
    # The UI resumes reading the download queue as soon as the journal disappears.
    if tx.get("software"):
        (STATE / "software.json").unlink(missing_ok=True)
    remove(JOURNAL)


def rollback(tx):
    if tx.get("managerBefore"):
        require(checksum(backup("manager")) == tx["managerBefore"], "Missing manager undo data")
    changes = {name: old for name, old in tx["changes"].items()
               if not (tx.get("ipk") and name.startswith("package/"))}
    for name, old in changes.items():
        if old:
            require(checksum(backup(name)) == old, "Missing undo data: " + name)
    if tx.get("registrationStarted"):
        register_package(tx, undo=True)
    for name, old in changes.items():
        path = target(name, tx["previous"])
        if old and name in tx.get("links", []):
            install_hook(path, backup(name).read_bytes())
        elif old:
            atomic(path, backup(name).read_bytes(), tx["modes"][name])
            if name.startswith("hooks/"):
                hook_source(path).unlink(missing_ok=True)
        else:
            discard_file(path)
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


def luna(method, *, timeout=5, **params):
    # Keep stdin open until the bus reply arrives. Some builds exit on EOF.
    rd, wr = os.pipe()
    try:
        result = run(
            "luna-send", "-w", str(timeout * 1000), "-n", "1", "luna://" + method, json.dumps(params),
            timeout=timeout + 2, stdin=rd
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


def finish_progress(started):
    # Keep the spinner visible for at least two seconds, including preparation.
    remaining = 2 - (time.monotonic() - started)
    if remaining > 0:
        time.sleep(remaining)


def stop_launcher():
    if running():
        luna(SAM + "closeByAppId", id=ID)
        wait_for(lambda: not running(), 9, "Launcher still running")


def stop_services(names=SERVICES):
    for name in reversed(list(names)):
        if active(name):
            run("systemctl", "stop", "tvos-suite-" + name + ".service", timeout=35)
            require(not active(name), name + " did not stop")


def installed_hooks(manifest):
    hooks = manifest.get("serviceHooks", SERVICE_HOOKS)
    for name, hook in hooks.items():
        require(re.fullmatch(r"[a-z][a-z0-9-]*", name)
                and re.fullmatch(r"[0-9]{2}-tvos-suite-" + name, hook)
                and (not manifest or "hooks/" + hook in manifest["files"]),
                "Invalid installed service hook")
    return hooks


def resume_previous(tx):
    hooks = installed_hooks(tx["previous"])
    if hooks == SERVICE_HOOKS:
        start_services(tx["services"])
    else:
        # A renamed service may no longer exist in this manager. Only restart
        # previously running services from their restored, owned scripts.
        for name in tx["services"]:
            key = "hooks/" + hooks[name]
            path = target(key, tx["previous"])
            require(checksum(path) == tx["previous"]["files"][key]["sha256"],
                    "Previous hook changed: " + name)
            if not active(name):
                run("sh", path, "transaction")
        for name in tx["services"]:
            wait_for(lambda: active(name), 10, name + " unavailable after rollback")
    if tx["selected"]:
        healthy([n for n in tx["services"] if n in SERVICES])


def start_services(names):
    for name in names:
        spec = SERVICES[name]
        if spec.home and not SELECTION.exists():
            continue
        try:
            if not active(name):
                run("sh", INIT / SERVICE_HOOKS[name], "transaction")
        except (OSError, subprocess.SubprocessError, RuntimeError) as exc:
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


def home_managed():
    # Standalone transaction and recovery run without the package on sys.path.
    return ((APP.parent / "org.webosbrew.homechooser").is_dir()
            or Path("/var/webos-profile/override/org.webosbrew.homechooser.json").exists())


def default_home():
    if home_managed():
        return False
    status = profile("status")
    return (status["selection"] or status["home"]) == ID


def restore_home():
    stop_services(HOME_SERVICES)
    status = profile("disable")
    if status.get("homeChooser") is True:
        # Uninstall can return to stock Home without changing the chooser's selection.
        require(not SELECTION.exists() and not status.get("owned"), "Profile still owned")
        return {"home": "com.webos.app.home", "selection": None, "idle": None}
    require(all(status[k] != ID for k in ("selection", "home", "idle")), "Home still points to suite")
    return status


COVER_FILES = ("app/platform/webos/MaintenanceCover.qml", "app/setup/SetupMark.qml",
               "app/setup/UpdateMark.qml", "app/setup/greeting/SetupMark.js",
               "assets/ui/settings-device-mark.png")


class MaintenanceCover:
    """Optional, transaction-owned window. Never block recovery on the renderer."""
    process = directory = None

    def advance(self, value):
        if self.directory and self.updating:
            try:
                atomic(Path(self.directory.name) / "app/platform/webos/progress", str(value).encode())
            except OSError:
                self.close()

    def start(self, manifest=None):
        self.updating = bool(manifest)
        if not Path("/usr/bin/qml-runner").is_file():
            return
        try:
            self.directory = tempfile.TemporaryDirectory(prefix="suite-cover-", dir="/tmp")
            root = Path(self.directory.name)
            main = COVER_FILES[0]
            for name in COVER_FILES:
                data = ((WORK / "cover" if manifest else APP) / name).read_bytes()
                if manifest and digest(data) != manifest["files"]["package/" + name]["sha256"]:
                    self.close()
                    return
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_bytes(data)
            (root / "app/platform/webos/progress").write_bytes(b"25" if manifest else b"0")
            env = dict(os.environ, XDG_RUNTIME_DIR="/tmp/xdg", QT_QPA_PLATFORM="wayland-egl",
                       WAYLAND_DISPLAY="wayland-0", QML_XHR_ALLOW_FILE_WRITE="1", QML_XHR_ALLOW_FILE_READ="1",
                       QML_DISABLE_DISK_CACHE="1", XDG_CACHE_HOME=str(root))
            self.process = subprocess.Popen(
                ["/usr/bin/qml-runner", "--main", str(root / main)], cwd=root, env=env,
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                start_new_session=True)
            if not self.wait("black", 3):
                self.close()
        except (OSError, subprocess.SubprocessError):
            self.close()

    def wait(self, name, timeout):
        until = time.monotonic() + timeout
        while self.process and self.process.poll() is None and time.monotonic() < until:
            if (Path(self.directory.name) / "app/platform/webos" / name).is_file():
                return True
            time.sleep(.04)
        return False

    def close(self):
        if self.process:
            if self.process.poll() is None:
                self.process.terminate()
                try:
                    self.process.wait(timeout=1)
                except subprocess.TimeoutExpired:
                    self.process.kill()
                    self.process.wait()
            self.process = None
        if self.directory:
            self.directory.cleanup()
            self.directory = None

    def launch_args(self):
        return {"cover": self} if self.process and self.process.poll() is None else {}


def present(after_reset=False, after_update=False, cover=None):
    # The QML root acknowledges only after a frame swap and another event loop turn.
    import secrets
    from http.server import BaseHTTPRequestHandler, HTTPServer

    nonce = secrets.token_hex(16)

    class Probe(BaseHTTPRequestHandler):
        timeout = 1

        def do_GET(self):
            if cover and self.path == "/mark/" + nonce:
                # The replacement has submitted the same opaque white mark.
                # Hold the animation until the shared minimum has elapsed.
                if after_update:
                    cover.advance(100)
                cover.wait("ready", 8)
                cover.close()
                self.send_response(204)
                self.end_headers()
                return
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
        params = {"suiteProbe": nonce}
        if cover:
            params["coverProbe"] = nonce
        if after_reset:
            params["afterReset"] = True
        if after_update:
            params["afterUpdate"] = True
        luna(SAM + "launch", id=ID, params=params)
        # Reset and update acknowledge after the black pause and white mark.
        deadline = time.monotonic() + (40 if after_update else 25 if after_reset else 18)
        while not server.presented:
            require(time.monotonic() < deadline, "No first-frame confirmation")
            server.handle_request()
    time.sleep(1)
    require(running() and foreground() == ID, "Home did not stay visible")


def home_ready(channel="home"):
    import socket
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as probe:
            probe.connect(str(CACHE / (channel + ".sock")))
        return True
    except OSError:
        return False


def healthy(names, *, standby=False):
    if standby:
        # Only the scheduler can confirm this trial after the next natural wake.
        wait_for(lambda: active("maintenance"), 10, "Standby confirmation unavailable")
    for name in names:
        if SERVICES[name].required:
            require(active(name), "Failed service: " + name)
    if "home" in names:
        # Remote support is optional. Verify the Home event loop independently.
        wait_for(home_ready, 10, "Home did not initialize")
        status = profile("status")
        require(all(status[k] == ID for k in ("home", "idle", "selection")), "Home not selected")


def recover(keep_card=False):
    tx = read(JOURNAL)
    if not tx:
        return
    stop_services(installed_hooks(tx["previous"]) | SERVICE_HOOKS)
    if not keep_card:
        stop_launcher()
    if not tx["selected"] and SELECTION.exists():
        restore_home()
    try:
        rollback(tx)
        if not keep_card:
            invalidate_qml_cache()
        resume_previous(tx)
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


def prepare_media_folders():
    require(LIBRARY.resolve() == LIBRARY and not LIBRARY.is_mount(), "Unexpected library path")
    for folder in ("profiles", "photos", "apps", "converters", "config", "backups"):
        path = LIBRARY / folder
        require(not path.is_symlink() and not path.is_mount(), "Unexpected library folder")
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
    for folder in ("aerials", "thumbnails"):
        (DATA / "screensaver" / folder).mkdir(parents=True, exist_ok=True)


def activate(bootstrap, install=False, standby=False, first_launch=False):
    started = time.monotonic()
    require(not JOURNAL.exists(), "Recovery pending")
    require(not (STATE / "uninstall.json").exists(), "Resume uninstall first")
    if standby and (not read(PENDING).get("standby") or not standby_ready()):
        return {"deferred": True}
    cover = MaintenanceCover()
    try:
        if not standby and not first_launch:
            pending = read(PENDING)
            if pending.get("software"):
                finish_progress(started)
                cover.start(pending["manifest"])
        return activate_prepared(bootstrap, install, standby, first_launch, cover)
    finally:
        cover.close()


def activate_prepared(bootstrap, install, standby, first_launch, cover):
    tx = prepare()
    if first_launch:
        require(install and not standby and not tx["previous"] and not SELECTION.exists()
                and not tx.get("ipk"), "First launch requires a fresh package")
    previous_hooks = installed_hooks(tx["previous"])
    tx["services"] = [name for name in previous_hooks if active(name)]
    if SELECTION.exists() and home_managed():
        restore_home()
    tx["selected"] = SELECTION.exists()
    require(install or tx["selected"] or ACTIVE.exists(), "Use install for first setup")
    # A fresh installation presents setup without changing SAM or the idle app.
    names = [name for name in SERVICES if name not in HOME_SERVICES or tx["selected"]]
    require(not active("privacy"), "Wait for privacy configuration to finish")
    if standby and not standby_ready():
        return {"deferred": True}
    tx["expectedServices"] = names
    stage_manager(tx, bootstrap)
    (STATE / "presented").unlink(missing_ok=True)
    recovery = "hooks/" + RECOVERY
    save(JOURNAL, tx)
    try:
        if recovery in tx["changes"]:
            install_file(recovery, blob(recovery).read_bytes())
        # A foreground software update is requested over the companion
        # connection. Keep that connection alive until its card has closed.
        stopping = previous_hooks | SERVICE_HOOKS
        keep_request = tx.get("software") and not standby
        if keep_request:
            stopping.pop("companion", None)
        stop_services(stopping)
        if standby:
            require(standby_ready(), "Power state changed before activation")
        elif not first_launch:
            stop_launcher()
            if keep_request:
                stop_services(["companion"])
        if tx.get("ipk"):
            tx["registrationStarted"] = True
            save(JOURNAL, tx)
            cover.advance(70)
            register_package(tx)
        cover.advance(88)
        apply(tx)
        if not first_launch:
            invalidate_qml_cache()
        if not tx.get("ipk") and (install or tx["repair"]):
            ensure_qml_permissions()
        prepare_media_folders()
        start_services([name for name in names if name not in HOME_SERVICES])
        if first_launch:
            # Keep the card the user just opened. Its ordinary first-frame
            # acknowledgement arrives through the loopback companion service.
            wait_for(lambda: (STATE / "presented").is_file(), 30, "Setup did not become interactive")
            require(running(), "Setup exited during initialization")
        elif not standby:
            cover.advance(96)
            launch = {"after_update": True} if tx.get("software") else {}
            try:
                present(**launch, **cover.launch_args())
            except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
                stop_launcher()
                present(**launch, **cover.launch_args())
        if "home" in names:
            start_services(HOME_SERVICES)
        healthy(names, standby=standby)
        if standby:
            # Keep undo files until the first natural presentation of Home.
            tx["trial"] = True
            save(JOURNAL, tx)
            return {"trial": tx["manifest"]["build"]}
        commit(tx)
    except BaseException:
        cover.close()
        recover(keep_card=first_launch)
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


def clear_user_data(keep):
    # Backups survive reset and removal. All imported media belongs to the installation.
    require(LIBRARY.resolve() == LIBRARY and not LIBRARY.is_mount(), "Unexpected library path")
    require(not LIBRARY.exists() or LIBRARY.is_dir(), "Unexpected library file")
    backups = LIBRARY / "backups"
    if os.path.lexists(backups):
        require(not backups.is_symlink() and backups.is_dir() and not backups.is_mount(),
                "Unexpected backup folder")
    clear_owned(LIBRARY, {backups})
    require(not LIBRARY.exists() or all(child == backups for child in LIBRARY.iterdir()),
            "User files remain after cleanup")
    for path in (*PRIVATE_TREES, CACHE):
        clear_owned(path)
    clear_owned(DATA, {*keep, DATA / ".lifecycle.lock"})


def reset():
    cover = MaintenanceCover()
    try:
        return _reset(cover)
    finally:
        cover.close()


def _reset(cover):
    started = time.monotonic()
    require(not JOURNAL.exists() and not (STATE / "uninstall.json").exists()
            and not (STATE / "removed.json").exists(), "Installation pending")
    require(not active("privacy"), "Wait for privacy configuration to finish")
    require(not (DATA / "screensaver").is_symlink(), "Unexpected screen saver link")
    manifest = read(ACTIVE)
    check_manifest(manifest)
    keep = {ACTIVE, STATE / "recover.py", STATE / "registration.json"}
    keep.update(target("support/" + name) for name in COPIES)
    keep.update(hook_source(INIT / name) for name in HOOKS)
    if SELECTION.exists():
        restore_home()
    try:
        # Keep the foreground progress screen and its request channel alive
        # while restoring the device and removing the large optional media.
        stop_services([name for name in SERVICES if name != "companion"])
        restore_airplay(AIRPLAY)
        run("python3", "-B", DATA / "privacy/device_privacy.py", "disable", timeout=45)
        cleanup()
        clear_owned(AIRPLAY)
        clear_owned(DATA / "screensaver/aerials")
        # Qt retains the SQLite connection even after the last JS reference
        # is gone. Close the card before deleting the entire database tree.
        finish_progress(started)
        cover.start()
        stop_launcher()
        stop_services(["companion"])
        # A fresh install has no completion marker, credentials or optional packages.
        remove(DATA / "setup.json")
        clear_user_data(keep)
        prepare_media_folders()
    finally:
        start_services([name for name in SERVICES if name not in HOME_SERVICES])
    present(after_reset=True, **cover.launch_args())
    return {"reset": True}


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


def package_absent():
    # Do not mistake an unmounted developer volume or an incomplete rescan for removal.
    hbc = "org.webosbrew.hbchannel"
    if not (APP.parent / hbc / "appinfo.json").is_file() or os.path.lexists(APP) or (
        APP.parent.parent / "packages" / ID / "packageinfo.json"
    ).exists():
        return False
    try:
        apps = luna(SAM + "listApps").get("apps") or []
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
        return False  # SAM may still be starting during boot recovery.
    ids = {app.get("id") for app in apps if isinstance(app, dict)}
    return hbc in ids and ID not in ids


def external_remove():
    marker = STATE / "removed.json"
    tx = read(JOURNAL)
    require(not tx or tx.get("trial"), "Deployment in progress")
    manifest = tx["manifest"] if tx else read(ACTIVE)
    if not (STATE / "uninstall.json").exists():
        require(manifest.get("id") == ID, "Missing ownership manifest")
    # Only an explicit SAM uninstall event can start this path. An ordinary
    # boot with a missing IPK can restore Home but never initiates erasure.
    wait_for(package_absent, 30, "Package removal not confirmed")
    if not marker.exists():
        save(marker, {"id": ID})
    require(read(marker).get("id") == ID, "Invalid removal record")
    if tx:
        # The user removed the trial package. Retire its undo transaction
        # using the hashes of the currently installed hooks, never reinstall it.
        commit(tx)
    wait_for(lambda: not active("privacy"), 190, "Privacy task still running")
    require(package_absent(), "Package reinstalled during removal")
    return uninstall(external=True)


def uninstall(homebrew=False, external=False):
    require(not JOURNAL.exists(), "Recover before uninstall")
    marker = STATE / "uninstall.json"
    pending = read(marker)
    require(not active("privacy"), "Wait for privacy configuration to finish")
    if not pending:
        manifest = read(ACTIVE)
        require(manifest.get("id") == ID, "Missing ownership manifest")
        owned = [name for name in manifest["files"] if name.startswith(("support/", "hooks/"))]
        for name in owned:
            path = target(name, manifest)
            if name.startswith("hooks/"):
                require(checksum(path) in (None, manifest["files"][name]["sha256"]),
                        "Modified startup hook: " + name)
        status = restore_home()
        prior = status["selection"] or status["home"]
        require(prior and prior != ID, "No replacement Home")
        if not external:
            luna(SAM + "launch", id=prior)
            wait_for(lambda: foreground() == prior, 15, "Replacement Home did not open")
        services = [name for name in installed_hooks(manifest) if active(name)]
        try:
            stop_services(services)
            if not external:
                stop_launcher()
            restore_airplay(AIRPLAY)
            privacy = DATA / "privacy/device_privacy.py"
            if privacy.is_file():
                run("python3", "-B", privacy, "disable", timeout=45)
            cleanup()
            pending = {"id": ID, "home": prior, "files": owned,
                       "hooks": {k: manifest["files"][k]["sha256"] for k in owned if k.startswith("hooks/")}}
            save(marker, pending)
        except BaseException:
            if not external:
                resume_previous({"services": services, "previous": manifest, "selected": False})
            raise
    else:
        require(pending.get("id") == ID and not SELECTION.exists(), "Invalid uninstall state")
        stop_services()
        if not external:
            stop_launcher()
        restore_airplay(AIRPLAY)
    if external:
        require(package_absent(), "Package reinstalled during removal")
    elif (APP / "appinfo.json").is_file():
        require(read(APP / "appinfo.json").get("id") == ID, "Unexpected package")
        if homebrew:
            luna("org.webosbrew.hbchannel.service/uninstall", id=ID, timeout=45)
        else:
            luna("com.webos.appInstallService/dev/remove", id=ID)
    wait_for(lambda: not (APP / "appinfo.json").exists(), 30, "IPK removal incomplete")
    # C5 leaves an empty package metadata directory after dev/remove.
    # Never traverse or delete entries managed by the package installer.
    registration = APP.parent.parent / "packages" / ID
    if APP.name == ID and registration.resolve() == registration and registration.is_dir():
        try:
            registration.rmdir()  # succeeds only while empty
        except OSError:
            pass
    clear_registration()
    # Private support files are removed with DATA. Shared init.d is never swept.
    recovery_hook = None
    for name, expected in pending["hooks"].items():
        require(name.startswith("hooks/"), "Invalid uninstall path")
        path = target(name, {"id": ID, "files": pending["hooks"]})
        require(checksum(path) in (None, expected), "Modified startup hook: " + name)
        if name == "hooks/" + RECOVERY:
            recovery_hook = path
        else:
            path.unlink(missing_ok=True)
    # Keep boot recovery available while erasing potentially large cache trees.
    manager, removal = STATE / "recover.py", STATE / "removed.json"
    keep = {marker, manager, removal}
    if recovery_hook and recovery_hook.is_symlink():
        keep.add(hook_source(recovery_hook))
    clear_user_data(keep)
    if recovery_hook:
        discard_file(recovery_hook)
        if (STATE / "hooks").is_dir():
            (STATE / "hooks").rmdir()
    manager.unlink(missing_ok=True)
    removal.unlink(missing_ok=True)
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


def bundled_service(name):
    group, sub = name.split("/", 1)
    require(group in ("hooks", "support"), "Base package mismatch: " + name)
    source = APP / "bootstrap" / name if group == "hooks" else APP / "app" / COPIES[sub]
    return source.read_bytes()


def repair_services():
    check_platform()
    manifest = read(ACTIVE)
    check_manifest(manifest)
    replacements = {}
    for name, entry in manifest["files"].items():
        if not name.startswith(("hooks/", "support/")):
            continue
        path = target(name)
        if checksum(path) == entry["sha256"] and (
            not name.startswith("hooks/") or (path.is_symlink() and os.access(path, os.X_OK))
        ):
            continue
        data = bundled_service(name)
        require(digest(data) == entry["sha256"], "Bundled service differs: " + name)
        replacements[name] = data
    for name, data in replacements.items():
        install_file(name, data)
    # Keep the companion connection that owns this request. Restart the
    # input and overlay workers together, even if a hung process looks active.
    # The saved opt-in survives a lost system profile. Restore System Home
    # removes it, so repair must never select Home without this record.
    if SELECTION.is_file() and home_managed():
        restore_home()
    selected = SELECTION.is_file()
    if selected:
        profile("enable")
    names = [name for name in SERVICES if selected or name not in HOME_SERVICES]
    stop_services(HOME_SERVICES)
    start_services(names)
    healthy(names)
    if selected:
        wait_for(lambda: home_ready("shell"), 10, "Overlay did not initialize")


def install_local(first_launch=False):
    # The package manager has registered the base IPK. Verify bundled content
    # before writing anything outside the app directory or selecting Home.
    import io

    bundle = APP / "bootstrap"
    manifest = read(bundle / "runtime.json")
    require(not ACTIVE.exists(), "Use a runtime update for an existing installation")
    changes = plan(manifest)
    payload = io.BytesIO()
    for name in sorted(changes):
        payload.write(bundled_service(name))
    payload.seek(0)
    stage(manifest, changes, payload)
    return activate((bundle / "lifecycle.py").read_bytes(), install=True, first_launch=first_launch)


def compatible_release(info):
    version = info.get("VERSION_ID", "")
    return (info.get("ID") == "starfish" and isinstance(version, str)
            and bool(re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", version))
            and int(version.split(".")[0]) >= 10)


def check_platform():
    # Also used by the standalone bootstrap before the package is installed.
    import platform
    if hasattr(platform, "freedesktop_os_release"):
        info = platform.freedesktop_os_release()
    else:
        info = {k: v.strip('"').strip("'") for k, v in
                (line.split("=", 1) for line in Path("/etc/os-release").read_text().splitlines()
                 if "=" in line and not line.startswith("#"))}
    require(compatible_release(info), "Requires webOS TV 25 or later")
    require(os.access("/usr/bin/qml-runner", os.X_OK), "System QML runtime unavailable")
    require(os.geteuid() == 0 and INIT.is_dir() and os.access(INIT, os.W_OK | os.X_OK),
            "Writable Homebrew startup hooks and root access required")
    require(all(shutil.which(name) for name in ("luna-send", "systemctl", "/usr/bin/python3", "/usr/bin/systemd-run")),
            "Missing system service tools")
    options = run("/usr/bin/systemd-run", "--help", timeout=4).stdout
    require(all(flag in options for flag in ("--collect", "--wait", "--no-block", "--property", "--pipe")),
            "Incompatible systemd-run")
    require(sys.version_info >= (3, 9), "Requires Python 3.9 or later")
    # These are mandatory for setup, settings and the signed update channel.
    import ctypes
    import sqlite3
    import ssl
    require(sqlite3.sqlite_version and ctypes.sizeof(ctypes.c_int) and ssl.OPENSSL_VERSION,
            "Incomplete Python runtime")


def first_launch():
    check_platform()
    require(read(APP.parent / "org.webosbrew.hbchannel/appinfo.json").get("id")
            == "org.webosbrew.hbchannel", "Rooted Homebrew Channel required")
    require(not any(p.exists() for p in (ACTIVE, JOURNAL, PENDING, SELECTION, STATE / "removed.json")),
            "Installation or maintenance already in progress")
    require(running() and read(APP / "appinfo.json").get("id") == ID, "Launcher unavailable")
    return install_local(first_launch=True)


def status():
    installed = read(ACTIVE)
    return {
        "installed": installed.get("build"),
        "baseVersion": read(APP / "appinfo.json").get("version"),
        "runtimeVersion": installed.get("version"),
        "uninstallPending": (STATE / "uninstall.json").exists() or (STATE / "removed.json").exists(),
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
    if action == "external-remove" or (action == "boot" and (STATE / "removed.json").exists()):
        return external_remove()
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
    if action == "first-launch":
        return first_launch()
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
        return uninstall(homebrew=request.get("homebrew", False))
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

    if request["action"] in ("stage", "install", "install-local", "activate", "standby"):
        check_platform()
    private(DATA)
    private(STATE)
    with (DATA / ".lifecycle.lock").open("a") as lock:
        # A removal event is delivered once, even if a maintenance task holds the lock.
        blocking = request["action"] == "external-remove"
        fcntl.flock(lock, fcntl.LOCK_EX if blocking else fcntl.LOCK_EX | fcntl.LOCK_NB)
        return dispatch(request, stream, bootstrap)


if __name__ == "__main__":
    os.umask(0o022)
    if len(sys.argv) == 2 and sys.argv[1] in (
        "boot",
        "recover",
        "status",
        "verify",
        "install-local",
        "first-launch",
        "external-remove",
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
