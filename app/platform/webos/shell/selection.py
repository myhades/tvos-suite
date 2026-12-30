"""Select tvos-suite with SAM and systemprofile on recent webOS TVs."""
import json
import os
from pathlib import Path
import sys
import tempfile
import time

from app_frames import call
import chooser

APP = "io.github.myhades.tvossuite"
STOCK = "com.webos.app.home"
INSTALL = Path("/media/developer/apps/usr/palm/applications") / APP
PROFILE = Path("/var/webos-profile/override") / (APP + ".json")
DATA = Path("/var/lib/tvos-suite/shell")
STATE = DATA / "selection.json"
SAM = "com.webos.applicationManager/"
PROFILES = "com.webos.service.systemprofile/"


def checked(method, params=None):
    result = call(method, params)
    if not result.get("returnValue"):
        raise RuntimeError(f"{method}: {result.get('errorText', result.get('errorCode'))}")
    return result


def atomic(path, value, mode):
    fd, name = tempfile.mkstemp(dir=DATA if path != PROFILE else PROFILE.parent.parent)
    try:
        with os.fdopen(fd, "w") as out:
            json.dump(value, out)
            out.flush()
            os.fchmod(out.fileno(), mode)
            os.fsync(out.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def effective():
    p = checked(PROFILES + "getProfiles", {"names": ["defaultApps", "idleApp"]})["profiles"]
    setting = checked("com.webos.settingsservice/getSystemSettings",
                      {"category": "general", "keys": ["defaultApps"]})["settings"]["defaultApps"]
    return setting.get("home"), p["defaultApps"], p["idleApp"]


def select(app):
    if app == APP and chooser.installed():
        return
    checked(SAM + "setDefaultApp", {"category": "home", "appId": app})


def rescan():
    checked(PROFILES + "debug/rescan")


def absent():
    if (INSTALL/"app/main.qml").is_file() or not INSTALL.parent.is_dir():
        return False
    result = call(SAM + "getAppInfo", {"id": APP})
    message = str(result.get("errorText", "")).lower()
    return (result.get("returnValue") is False
            and (any(word in message for word in ("not exist", "not found", "not installed"))
                 or message == "invalid appid specified or unsupported application type: " + APP))


def status():
    record, default, idle = effective()
    return {"homeChooser": chooser.installed(), "selection": record, "home": default["categories"].get("home"),
            "idle": idle.get("appId") if idle.get("support") else None,
            "owned": PROFILE.is_file(), "enabled": STATE.is_file()}


def enable():
    if chooser.installed():
        disable()
        return
    info = checked(SAM + "getAppInfo", {"id": APP})["appInfo"]
    if "home" not in info.get("appCategory", []) or not (INSTALL/"app/main.qml").is_file():
        raise RuntimeError("Launcher missing or not a registered Home app")
    record, default, idle = effective()
    if not STATE.exists():
        if PROFILE.exists():
            raise RuntimeError("An unmanaged tvos-suite profile already exists")
        DATA.mkdir(parents=True, exist_ok=True, mode=0o700)
        prior = record or default["categories"].get("home") or STOCK
        atomic(STATE, {"previous": STOCK if prior == APP else prior}, 0o600)
    cats = dict(default["categories"])
    cats["home"] = APP
    body = {"defaultApps": {"support": True, "categories": cats},
            "idleApp": {"support": True, "appId": APP}}
    try:
        changed = json.loads(PROFILE.read_text()) != body
    except (FileNotFoundError, ValueError):
        changed = True
    if changed:
        atomic(PROFILE, body, 0o644)
    if changed or default["categories"].get("home") != APP or not idle.get("support") or idle.get("appId") != APP:
        rescan()
    if record != APP:
        select(APP)
    actual = status()
    if any(actual[k] != APP for k in ("selection", "home", "idle")):
        raise RuntimeError("Home selection did not read back: " + str(actual))


def disable():
    if not STATE.exists():
        return
    previous = json.loads(STATE.read_text())["previous"]
    record, _, _ = effective()
    # Home Chooser may have selected this same app. Never reverse its choice.
    if record == APP and not chooser.PROFILE.exists():
        if not call(SAM + "getAppInfo", {"id": previous}).get("returnValue"):
            previous = STOCK
        select(previous)
    PROFILE.unlink(missing_ok=True)
    rescan()
    STATE.unlink(missing_ok=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["boot"]:
        if not (INSTALL/"app/main.qml").is_file():
            time.sleep(15)
            if absent():
                disable()
                raise SystemExit(0)
        enable()
    elif sys.argv[1:] == ["enable"]:
        first = not STATE.exists()
        try:
            enable()
        except Exception:
            if first and STATE.exists():
                disable()
            raise
    elif sys.argv[1:] == ["disable"]:
        disable()
    elif sys.argv[1:] != ["status"]:
        raise SystemExit("expected enable, disable or status")
    print(json.dumps(status()))
