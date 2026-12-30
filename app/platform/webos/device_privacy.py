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
# Leave admanager available. Some video apps wait for getAdid at launch.
# Keep LivePick and LG Channels untouched: both can provide user-facing features.
GROUPS = {
    "recognition": ((), ("acr2",)),
    "ads": ((), ("adoverlay-service",)),
    "sports": ((), ("sportsalarm",)),
    "reports": (("remotelogger", "service-logger"), ()),
    "diagnostics": (("rdxd", "uploadd"), ("uploadd",)),
}
FAILURES = (OSError, RuntimeError, ValueError, subprocess.SubprocessError)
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


def settings(category, keys):
    result = luna(SETTINGS + "getSystemSettings", {"category": category, "keys": list(keys)})
    values = result.get("settings") if isinstance(result, dict) else None
    return values if isinstance(values, dict) else {}


def available_options(category, target):
    # Some releases reject an entire query when one of the keys is missing.
    try:
        values = settings(category, target)
    except FAILURES:
        return {}
    if not values and len(target) > 1:
        for key in target:
            try:
                values.update(settings(category, [key]))
            except FAILURES:
                continue
    return {k: v for k, v in values.items() if k in target and v in ("on", "off")}


def supported():
    if DISABLE.exists():
        return False
    # No model or firmware list. This read-only check also works after a Re:New upgrade.
    if any(path.is_file() and not path.is_symlink() and (not mounted(path) or (BLOCK.exists() and path.samefile(BLOCK)))
           for path in (Path("/usr/sbin") / name for name in ("acr2", "adoverlay-service"))):
        return True
    if any((Path(folder) / (unit + ".service")).is_file()
           for folder in ("/lib/systemd/system", "/usr/lib/systemd/system")
           for unit in ("remotelogger", "service-logger", "rdxd", "uploadd")):
        return True
    return any(available_options(category, target) for category, target in OPTIONS.items())


def configure(before=None):
    # These are user preferences. Respect subsequent edits on boot and disable.
    applied = 0
    for category, target in OPTIONS.items():
        current = available_options(category, target)
        for key, old in current.items():
            value = target[key]
            if old != value:
                try:
                    luna(SETTINGS + "setSystemSettings", {"category": category, "settings": {key: value}})
                    require(settings(category, [key]).get(key) == value, "change not applied")
                    if key == "contentRecommendation" and before:
                        try:
                            check_feeds(before)
                        except FAILURES:
                            # Keep third-party app shelves when the firmware couples
                            # this switch to both LG Home and app recommendations.
                            luna(SETTINGS + "setSystemSettings", {"category": category, "settings": {key: old}})
                            raise
                except FAILURES as error:
                    print("Skipping", category, key, error, file=sys.stderr)
                    continue
            applied += 1
    if applied:
        (DATA / "configured").touch()
    return applied


def baseline(apps=APPS):
    sizes = {}
    for app in apps:
        try:
            result = luna(SAM + "getContents", {"launchPointId": app + "_default"})
        except FAILURES:
            continue
        if isinstance(result, dict) and result.get("returnValue") and isinstance(result.get("contents"), list):
            sizes[app] = len(result["contents"])
    return sizes


def check_feeds(before):
    after = baseline(before) if before else {}
    lost = [app for app, count in before.items() if app not in after or (count and not after[app])]
    require(not lost, "missing recommendations: " + ", ".join(lost))
    return after


def active(unit):
    return run("systemctl", "is-active", unit + ".service", check=False).stdout.strip() == "active"


def healthy():
    # Privacy can be enabled during setup, including with the system Home.
    # Only the OS services used by this policy must be running.
    return all(active(n) for n in ("ls-hubd", "sam", "surface-manager-daemon", "settings-service"))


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
        if not path.is_file() or path.is_symlink() or mounted(path):
            continue
        changes["mounts"].append(name)
        record(changes)
        run("mount", "--bind", str(BLOCK), str(path))
        require(path.samefile(BLOCK), "mount failed: " + name)
    owned = []
    for unit in units:
        if unit in dynamic and unit not in changes["mounts"]:
            continue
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
    if not (any(name in changes["mounts"] for name in dynamic) or owned):
        return
    time.sleep(.6)
    require(not any(active(u) for u in units if u in changes["units"]), "still active: " + group)
    for name in dynamic:
        if name not in changes["mounts"]:
            continue
        require(not run("pidof", name, check=False).stdout.strip(), "still running: " + name)


def undo(changes):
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


def restore():
    if JOURNAL.exists():
        undo(json.loads(JOURNAL.read_text()))
        JOURNAL.unlink()
    (RUN / "active").unlink(missing_ok=True)


def apply_groups(before):
    protected = [u for u in ("contentminer", "rec-info-adapter") if active(u)]
    changes = {"units": {}, "mounts": []}
    for group in GROUPS:
        # Keep a complete crash journal, but only undo this group on failure.
        prior = {"units": changes["units"].copy(), "mounts": changes["mounts"][:]}
        try:
            restrict(group, changes)
            if changes == prior:
                continue
            require(healthy() and all(active(u) for u in protected), "system service unavailable")
            if group in ("ads", "sports", "recognition"):
                check_feeds(before)
        except FAILURES as error:
            undo({"units": {k:v for k,v in changes["units"].items() if k not in prior["units"]},
                  "mounts": changes["mounts"][len(prior["mounts"]):]})
            changes = prior
            record(changes)
            print("Skipping", group, error, file=sys.stderr)
    require(healthy() and all(active(u) for u in protected), "system service unavailable")
    return bool(changes["units"] or changes["mounts"])


def execute(action):
    if action == "audit":
        print(json.dumps({"supported": supported(), "healthy": healthy(), "feeds": baseline(),
                          "options": {c: available_options(c, keys) for c, keys in OPTIONS.items()}}))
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
        runtime = (RUN / "active").exists()
        before = baseline() if not runtime or action == "enable" else {}
        if not runtime:
            restore()
            BLOCK.touch(mode=0o600)
            runtime = apply_groups(before)
            if runtime:
                (RUN / "active").touch()
        if action == "enable":
            configured = configure(before)
            require(configured or runtime, "No supported privacy controls")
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
