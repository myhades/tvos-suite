"""On-device maintenance worker. Requests arrive on stdin, never in argv."""

import datetime
import fcntl
import json
import re
import shutil
import socket
import sqlite3
import sys
from contextlib import closing, suppress
from pathlib import Path

import archive
import media_cache
import user_data
import updates

BACKUPS = Path("/media/internal/Backups")
COMPONENT = Path("/mnt/lg/appstore/tvos-suite-airplay")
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


def airplay_build(tv):
    if (
        not COMPONENT.is_symlink()
        and (COMPONENT / "python/bin/python3.12").is_file()
        and (COMPONENT / "adapter/start.sh").is_file()
    ):
        with suppress(OSError, ValueError):
            manifest = tv.read(COMPONENT / "adapter/manifest.json")
            if manifest.get("id") == "airplay" and manifest.get("build"):
                return manifest["build"][:10]
    return None


def info(tv, page):
    if page == "airplay":
        return {"component": airplay_build(tv)}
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
    result.update(backups=backups(), component=None, managed=False, bytes=None)
    if page == "backups":
        return result
    with suppress(OSError, sqlite3.Error):
        result["cache"] = media_cache.size(tv.DATA, user_data.DB)
    result["component"] = airplay_build(tv)
    if result["component"]:
        with suppress(OSError):
            result["bytes"] = sum(
                p.stat().st_size
                for p in COMPONENT.rglob("*")
                if not p.is_symlink() and p.is_file()
            )
            result["managed"] = (COMPONENT / "component.json").is_file()
    return result


def perform(tv, req):
    op = req["action"]
    if op == "info":
        return info(tv, req.get("page"))
    tv.require(not tv.JOURNAL.exists(), "Pending update")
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
        return user_data.perform(tv, {"operation": "import", "archive": doc})
    if op == "restore":
        status = tv.restore_home()
        prior = status["selection"] or status["home"]
        tv.require(prior and prior != tv.ID, "Missing Home")
        tv.luna(tv.SAM + "launch", id=prior)
        return {"home": prior}
    if op == "uninstall":
        return tv.uninstall()
    if op == "remove":
        import component_manager

        return component_manager.perform(tv, {"operation": "remove-package"})
    tv.require(
        op == "reset" and user_data.DB.is_file() and not tv.active("privacy"),
        "Cannot reset",
    )
    updates.perform(tv, {"action": "auto-setting", "enabled": False})
    services = [name for name in tv.SERVICES if tv.active(name)]
    try:
        tv.stop_services()
        tv.stop_launcher()
        with closing(sqlite3.connect(user_data.DB)) as db, db:
            db.executemany("DELETE FROM kv WHERE k=?", [(k,) for k in user_data.KEYS])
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
        return perform(tv, req)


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
