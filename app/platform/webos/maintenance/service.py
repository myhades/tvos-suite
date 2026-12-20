"""On-device maintenance worker. Requests arrive on stdin, never in argv."""

import datetime
import fcntl
import json
import re
import shutil
import socket
import sqlite3
import subprocess
import sys
from contextlib import closing, suppress
from pathlib import Path

import backup_archive as archive
import airplay_state
import media_cache
import setup
import user_data
import updates

BACKUPS = Path("/media/internal/Backups")
COMPONENT = airplay_state.ROOT
NAME = re.compile(r"[\w .()-]{1,140}\.tvossuite")


def backups():
    if BACKUPS.resolve() != BACKUPS:
        return []
    return sorted(
        (
            p.name
            for p in BACKUPS.glob("*.tvossuite")
            if NAME.fullmatch(p.name) and not p.is_symlink() and p.is_file()
        ),
        reverse=True,
    )


def info(tv, page):
    if page == "setup":
        return dict(setup.state(tv), backups=backups(),
                    automatic=(tv.DATA / "automatic-updates").exists(),
                    privacy=(tv.DATA / "privacy/enabled").exists())
    if page == "airplay":
        return airplay_state.status(COMPONENT)
    installed = tv.read(tv.ACTIVE)
    result = {
        "version": installed.get("version"),
        "build": installed.get("build") or installed.get("commit", "")[:10],
        "name": socket.gethostname(),
        "free": shutil.disk_usage(tv.DATA).free,
    }
    if page == "updates":
        result["lastCheck"] = updates.last_check(tv)
        result["automatic"] = (tv.DATA / "automatic-updates").exists()
        return result
    if page == "about":
        with suppress(Exception):
            props = tv.luna(
                "com.webos.service.tv.systemproperty/getSystemInfo",
                keys=["modelName", "sdkVersion", "firmwareVersion"],
            )
            result["model"] = props.get("modelName")
            if props.get("sdkVersion"):
                result["os"] = "SDK " + props["sdkVersion"]
        with suppress(OSError, ValueError):
            fields = dict(
                line.split("=", 1)
                for line in Path("/etc/os-release").read_text().splitlines()
                if "=" in line
            )
            if "webos" in fields.get("NAME", "").lower() and fields.get("VERSION_ID"):
                result["os"] = fields["VERSION_ID"].strip('"')
        with suppress(Exception):
            prefs = tv.luna(
                "com.webos.service.systemservice/getPreferences", keys=["deviceName"]
            )
            result["name"] = prefs.get("deviceName") or result["name"]
        return result
    result.update(backups=backups(), bytes=None)
    if page == "backups":
        return result
    with suppress(OSError, sqlite3.Error):
        result["cache"] = media_cache.size(tv.DATA, user_data.DB)
    result.update(airplay_state.status(COMPONENT, tv.STATE))
    if result["managed"]:
        with suppress(OSError):
            result["bytes"] = sum(
                p.stat().st_size
                for p in COMPONENT.rglob("*")
                if not p.is_symlink() and p.is_file()
            )

    return result


def perform(tv, req):
    op = req["action"]
    if op == "info":
        return info(tv, req.get("page"))
    tv.require(not tv.JOURNAL.exists(), "Pending update")
    tv.require(op == "uninstall" or not (tv.DATA / "lifecycle/uninstall.json").exists(), "Removal pending")
    if op == "setup-save":
        tv.save(tv.DATA / "setup.json", setup.checkpoint(tv, req))
        return setup.state(tv)
    if op == "setup-finish":
        return setup.finish(tv, req.get("useHome"))
    if op in ("restart-launcher", "restart-device", "power-off"):
        tv.require(not tv.SELECTION.exists(), "Use the active Home service")
        if op == "restart-launcher":
            tv.stop_launcher()
            tv.present()
        elif op == "restart-device":
            tv.run("systemctl", "--no-block", "reboot", timeout=4)
        else:
            tv.luna("com.webos.service.tvpower/power/powerOff", reason="remoteKey")
        return {"returnValue": True}
    if op in updates.ACTIONS:
        return updates.perform(tv, req)
    if op == "clear":
        return {"cache": media_cache.clear(tv, user_data.DB)}
    if op == "export":
        tv.require(BACKUPS.resolve() == BACKUPS, "Unexpected backup path")
        BACKUPS.mkdir(mode=0o700, parents=True, exist_ok=True)
        path = BACKUPS / datetime.datetime.now().strftime(
            "tvOS-Suite-%Y%m%d-%H%M%S-%f.tvossuite"
        )
        data = archive.seal(user_data.export(tv), req["password"])
        tv.require(len(data) <= 64 * 1024**2, "Oversized backup")
        tv.atomic(path, data)
        return {"path": str(path), "backups": backups()}
    if op == "import":
        tv.require(req["file"] in backups(), "Unknown backup")
        path = BACKUPS / req["file"]
        tv.require(path.stat().st_size <= 64 * 1024 * 1024, "Oversized backup")
        doc = archive.unseal(path.read_bytes(), req["password"])
        request = {"operation": "import", "archive": doc}
        if "resumeStep" not in req:
            return user_data.perform(tv, request)
        progress = setup.checkpoint(tv, {"step": req["resumeStep"]})

        def resume():
            tv.save(tv.DATA / "setup.json", dict(progress, imported=True))

        return user_data.perform(tv, request, after_import=resume)
    if op == "restore":
        status = tv.restore_home()
        prior = status["selection"] or status["home"]
        tv.require(prior and prior != tv.ID, "Missing Home")
        tv.luna(tv.SAM + "launch", id=prior)
        return {"home": prior}
    if op == "uninstall":
        return tv.uninstall()
    if op == "remove":
        import airplay_manager

        return airplay_manager.perform(tv, {"operation": "remove-package"})
    tv.require(
        op == "reset" and user_data.DB.is_file() and not tv.active("privacy"),
        "Cannot reset",
    )
    if (tv.DATA / "privacy/enabled").exists():
        tv.run(sys.executable, "-B", tv.DATA / "privacy/device_privacy.py", "disable", timeout=45)
    updates.perform(tv, {"action": "auto-setting", "enabled": False})
    services = [name for name in tv.SERVICES if tv.active(name)]
    try:
        tv.stop_services()
        tv.stop_launcher()
        with closing(sqlite3.connect(user_data.DB)) as db, db:
            db.executemany("DELETE FROM kv WHERE k=?", [(k,) for k in user_data.KEYS])
        (tv.DATA / "setup.json").unlink(missing_ok=True)
    finally:
        tv.start_services(services)
    tv.present()
    return {"reset": True}


def main():
    sys.path.insert(0, "/var/lib/tvos-suite/lifecycle")
    import recover as tv

    automatic = sys.argv[1:] == ["automatic"]
    req = {"action": "automatic"} if automatic else json.load(sys.stdin)
    if req["action"] == "info" and req.get("page") == "transfer":
        return tv.read(tv.STATE / "transfer.json")
    if not automatic and req["action"] != "info":
        scope = tv.luna(
            "com.webos.settingsservice/getSystemSettings",
            app_id=tv.ID,
            category="tvos-suite",
            keys=["powerRequest"],
        )
        tv.require(
            scope["settings"]["powerRequest"] == "maintenance:" + req["token"]
            and tv.foreground() == tv.ID,
            "Inactive request",
        )
        if req["action"] == "cancel-transfer":
            state = tv.read(tv.STATE / "transfer.json")
            tv.require(
                state.get("token") == req["transferToken"] and state["progress"] < 100,
                "Transfer ended",
            )
            tv.save(tv.STATE / "cancel.json", {"token": state["token"]})
            return {"requested": True}
    with (tv.DATA / ".lifecycle.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        result = perform(tv, req)
    # A nightly download may finish after the TV entered standby.
    if automatic and result.get("queued") and tv.in_standby():
        subprocess.run([sys.executable, "-B", str(tv.STATE / "next.py"), "standby"], check=True)
    return result


if __name__ == "__main__":
    try:
        result = main()
    except InterruptedError:
        result = {"cancelled": True}
    except BlockingIOError:
        result = {"error": "busy"}
    except Exception:  # noqa: BLE001 - never echo request data to the UI
        result = {"error": "failed"}
    print(json.dumps(result))
