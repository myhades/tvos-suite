"""LG privacy policy. Only owned runtime changes are undone. No network filtering."""
import fcntl
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

DATA = Path("/var/lib/tvos-suite/privacy")
RUN = Path("/run/tvos-suite-privacy")
ENABLED = DATA / "enabled"
PENDING = DATA / "pending"
DISABLE = DATA / "DISABLE"
JOURNAL = RUN / "changes.json"
BLOCK = RUN / "unavailable"
SETTINGS = "com.webos.settingsservice/"
SAM = "com.webos.applicationManager/"
APPS = ("netflix", "amazon", "com.disney.disneyplus-prod", "youtube.leanback.v4", "com.apple.appletv")
# Do not include contentminer, rec-info-adapter, LG Home, voice, or discovery.
GROUPS = {
    "ads": ((), ("acr2", "admanager", "adoverlay-service", "livepick-plus", "sportsalarm")),
    "reports": (("remotelogger", "service-logger", "rdxd", "uploadd"), ("uploadd",)),
    "channels": (("dmost",), ()),
}
OPTIONS = {
    "option": dict(livePlus="off", livePromotion="off", webOSPromotionVideo="off",
                   promotionStreamer="off", lgChannelAutoStart="off"),
    "general": dict(lmt="on", sportsAlarm="off", homePromotion="off", screenSaverAd="off", aiNudge="off"),
    "other": dict(contentRecommendation="off"),
}


def run(*args, check=True, timeout=5):
    return subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          check=check, timeout=timeout)


def luna(method, payload=None):
    # luna-send can exit immediately on EOF when launched by a service.
    master, slave = os.openpty()
    try:
        proc = subprocess.run(["luna-send", "-n", "1", "-w", "2400", "luna://" + method,
                               json.dumps(payload or {})], stdin=slave, capture_output=True, timeout=3)
        return json.loads(proc.stdout)
    finally:
        os.close(slave)
        os.close(master)


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def supported():
    info = luna("com.webos.service.tv.systemproperty/getSystemInfo",
                {"keys": ["firmwareVersion", "sdkVersion", "modelName"]})
    return (info.get("sdkVersion") == "11.2.0" and info.get("firmwareVersion") == "43.21.96"
            and info.get("modelName", "").startswith("OLED77C5PCA"))


def settings(category, keys):
    return luna(SETTINGS + "getSystemSettings", {"category": category, "keys": list(keys)}).get("settings", {})


def once():
    if (DATA / "configured").exists():
        return
    for category, target in OPTIONS.items():
        current = settings(category, target)
        changes = {k: v for k, v in target.items() if current.get(k) != v}
        if changes:
            require(set(changes) <= current.keys(), "unsupported setting in " + category)
            luna(SETTINGS + "setSystemSettings", {"category": category, "settings": changes})
            require(settings(category, changes) == changes, "setting not applied in " + category)
    (DATA / "configured").touch()


def baseline():
    sizes = {}
    for app in APPS:
        result = luna(SAM + "getContents", {"launchPointId": app + "_default"})
        if result.get("returnValue") and isinstance(result.get("contents"), list):
            sizes[app] = len(result["contents"])
    return sizes


def check_feeds(before):
    after = baseline()
    lost = [app for app, count in before.items() if app not in after or (count and not after[app])]
    require(not lost, "missing recommendations: " + ", ".join(lost))
    return after


def active(unit):
    return run("systemctl", "is-active", unit + ".service", check=False).stdout.strip() == "active"


def healthy():
    return (any(active(n) for n in ("tvos-suite-shell", "atlauncher-shell"))
            and all(active(n) for n in ("ls-hubd", "sam", "surface-manager-daemon", "settings-service",
                                        "contentminer", "rec-info-adapter")))


def record(changes):
    tmp = JOURNAL.with_suffix(".new")
    tmp.write_text(json.dumps(changes))
    tmp.replace(JOURNAL)


def mounted(path):
    return any(line.split()[4] == str(path) for line in Path("/proc/self/mountinfo").read_text().splitlines())


def restrict(group, changes):
    units, dynamic = GROUPS[group]
    # Some Luna services can be activated even when their systemd unit is masked.
    for name in dynamic:
        path = Path("/usr/sbin") / name
        require(path.is_file() and not path.is_symlink() and not mounted(path), "unexpected executable: " + name)
        changes["mounts"].append(name)
        record(changes)
        run("mount", "--bind", str(BLOCK), str(path))
        require(path.samefile(BLOCK), "mount failed: " + name)
    owned = []
    for unit in units:
        state = run("systemctl", "show", unit+".service", "-p", "LoadState", "--value").stdout.strip()
        if state in ("masked", "not-found"):
            continue
        require(state == "loaded", "unit conflict: " + unit)
        changes["units"][unit] = active(unit)
        owned.append(unit+".service")
    record(changes)
    if owned:
        run("systemctl", "stop", *owned, timeout=12)
    for name in dynamic:
        if name not in changes["mounts"] or name in units:
            continue
        for pid in run("pidof", name, check=False).stdout.split():
            try:
                if os.readlink("/proc/" + pid + "/exe") == "/usr/sbin/" + name:
                    os.kill(int(pid), signal.SIGTERM)
            except FileNotFoundError:
                pass
    time.sleep(.6)
    require(not any(active(u) for u in units), "still active: " + group)
    for name in dynamic:
        require(not run("pidof", name, check=False).stdout.strip(), "still running: " + name)


def restore():
    if not JOURNAL.exists():
        return
    changes = json.loads(JOURNAL.read_text())
    errors = []
    for name in reversed(changes["mounts"]):
        path = Path("/usr/sbin") / name
        if mounted(path) and path.samefile(BLOCK):
            if run("umount", str(path), check=False).returncode:
                errors.append(name)
    restart = [n+".service" for n, running in changes["units"].items() if running]
    if restart:
        run("systemctl", "start", "--no-block", *restart)
    # LS2 starts its dynamic executables on demand with their proper service identity.
    require(not errors, "restore failed: " + ", ".join(errors))
    JOURNAL.unlink()
    (RUN / "active").unlink(missing_ok=True)


HOOK = Path("/var/lib/webosbrew/init.d/70-tvos-suite-privacy")
SCRIPT = DATA / "device_privacy.py"
HOOK_BODY = """#!/bin/sh
dir=/var/lib/tvos-suite/privacy
[ -f "$dir/enabled" ] && [ ! -e "$dir/DISABLE" ] && [ -f "$dir/device_privacy.py" ] || exit 0
systemd-run --no-block --collect --unit=tvos-suite-privacy --property=RuntimeMaxSec=180 \\
    /usr/bin/python3 "$dir/device_privacy.py" boot >/dev/null 2>&1 || :
"""


def install(path, content):
    tmp = path.with_suffix(".new")
    tmp.write_bytes(content)
    tmp.chmod(0o755)
    tmp.replace(path)


def execute(action):
    if action == "install":
        install(SCRIPT, Path(__file__).read_bytes())
        install(HOOK, HOOK_BODY.encode())
        return
    if action == "audit":
        print(json.dumps({"supported": supported(), "healthy": healthy(), "feeds": baseline(),
                          "options": {c: settings(c, keys) for c, keys in OPTIONS.items()}}))
        return
    if action == "status":
        print(json.dumps({"enabled": ENABLED.exists() and not DISABLE.exists(),
                          "active": (RUN / "active").exists(), "configured": (DATA / "configured").exists()}))
        return
    if action in ("disable", "restore") or PENDING.exists():
        ENABLED.unlink(missing_ok=True)
        restore()
        PENDING.unlink(missing_ok=True)
        require(action in ("disable", "restore"), "previous run interrupted, disabled")
        return
    require(action in ("enable", "apply", "boot"), "unknown action")
    if action == "boot" and (not ENABLED.exists() or DISABLE.exists()):
        return
    PENDING.touch()
    try:
        require(not DISABLE.exists() and supported() and healthy(), "unsupported or not ready")
        before = baseline()
        require(bool(before), "recommendation API unavailable")
        if not (RUN / "active").exists():
            restore()
            BLOCK.touch(mode=0o600)
            changes = {"units": {}, "mounts": []}
            for group in GROUPS:
                restrict(group, changes)
                require(healthy(), "system service unavailable")
                print(group, check_feeds(before), flush=True)
            require(not any(active(u) for units, _ in GROUPS.values() for u in units), "service restarted")
            (RUN / "active").touch()
        if action == "enable":
            once()
            check_feeds(before)
            ENABLED.touch()
        PENDING.unlink()
    except BaseException:
        ENABLED.unlink(missing_ok=True)
        restore()
        PENDING.unlink(missing_ok=True)
        raise


def main(action):
    os.umask(0o077)
    DATA.mkdir(mode=0o700, parents=True, exist_ok=True)
    RUN.mkdir(mode=0o700, exist_ok=True)
    if action == "boot":
        for _ in range(40):
            if not ENABLED.exists() or DISABLE.exists():
                return
            time.sleep(2)
            if healthy():
                time.sleep(8)
                break
    with (RUN / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
        execute(action)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) == 2 else "status")
