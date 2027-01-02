"""On-device maintenance worker. Requests arrive on stdin, never in argv."""

import datetime
import errno
import tempfile
import fcntl
import json
import shutil
import socket
import sqlite3
import subprocess
import sys
import time
from contextlib import suppress
from pathlib import Path

import backup_archive as archive
import airplay_state
import media_cache
import setup
import user_data
import updates

BACKUPS = archive.BACKUPS
COMPONENT = airplay_state.ROOT


def backups():
    return archive.backups(BACKUPS)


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
        "prerelease": installed.get("prerelease", ""),
        "build": installed.get("build") or installed.get("commit", "")[:10],
        "name": socket.gethostname(),
        "free": shutil.disk_usage(tv.DATA).free,
    }
    if page == "updates":
        result["lastCheck"] = updates.last_check(tv)
        result["automatic"] = (tv.DATA / "automatic-updates").exists()
        result["beta"] = (tv.DATA / "beta-updates").is_file()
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
    if page == "maintenance":
        with suppress(OSError, ValueError, RuntimeError, subprocess.SubprocessError):
            result["defaultHome"] = tv.default_home()
    result.update(bytes=None, managed=False, component=None, latestComponent=False)
    if page not in ("airplay-home", "speaker-component"):
        result["backups"] = []
        with suppress(OSError, ValueError):
            result["backups"] = backups()
        if page == "backups":
            return result
        with suppress(OSError, sqlite3.Error):
            result["cache"] = media_cache.size(tv, user_data.DB)
    with suppress(OSError, ValueError):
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
    if op == "setup-finish":
        return setup.finish(tv, req)
    if op == "restore":
        tv.require(not tv.home_managed(), "Use Home Chooser to change Home")
    if op == "set-home" and tv.home_managed():
        return {"error": "home-chooser"}
    if op in ("repair-services", "set-home"):
        tv.require(setup.state(tv)["complete"], "Finish setup first")
        if op == "repair-services":
            tv.repair_services()
        else:
            selected = tv.SELECTION.exists()
            try:
                setup.select_home(tv, True)
            except Exception:
                if not selected and tv.SELECTION.exists():
                    tv.restore_home()
                if tv.home_managed():
                    return {"error": "home-chooser"}
                raise
        # The chooser can arrive while the system applies the selection.
        active = tv.default_home()
        if op == "set-home" and not active:
            return {"error": "home-chooser" if tv.home_managed() else "failed"}
        return {"defaultHome": active}
    if op == "restart-launcher":
        cover = tv.MaintenanceCover()
        try:
            tv.finish_progress(time.monotonic())
            tv.require(tv.foreground() == tv.ID, "Launcher no longer active")
            cover.start()
            tv.stop_launcher()
            tv.present(after_update=True, **cover.launch_args())
        finally:
            cover.close()
        return {"returnValue": True}
    if op in ("restart-device", "power-off"):
        tv.require(not tv.SELECTION.exists(), "Use the active Home service")
        if op == "restart-device":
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
        try:
            archive.store(path, user_data.export(tv, stream=True), req["password"])
        except OSError as exc:
            if isinstance(exc, archive.NoSpace) or exc.errno == errno.ENOSPC:
                return {"error":"storage"}
            raise
        return {"path": str(path), "backups": backups()}
    if op in ("import", "setup-verify"):
        path = archive.backup_paths(BACKUPS).get(req["file"])
        tv.require(path is not None, "Unknown backup")
        try:
            with tempfile.TemporaryDirectory(dir=tv.LIBRARY, prefix=".import-") as stage:
                with path.open("rb") as src:
                    doc = archive.unpack(src, req["password"], Path(stage))
                return restore_backup(tv, req, doc)
        except OSError as exc:
            if isinstance(exc, archive.NoSpace) or exc.errno == errno.ENOSPC:
                return {"error":"storage"}
            raise
        except archive.AuthenticationError:
            if op == "setup-verify":
                return {"verification": "password"}
            raise
    if op == "restore":
        started = time.monotonic()
        status = tv.restore_home()
        prior = status["selection"] or status["home"]
        tv.require(prior and prior != tv.ID, "Missing Home")
        tv.finish_progress(started)
        tv.luna(tv.SAM + "launch", id=prior)
        tv.wait_for(lambda: tv.foreground() == prior, 15, "System Home did not open")
        tv.stop_launcher()
        return {"home": prior}
    if op == "uninstall":
        return tv.uninstall()
    if op == "remove":
        import airplay_manager

        return airplay_manager.perform(tv, {"operation": "remove-package"})
    tv.require(op == "reset", "Unknown maintenance action")
    return tv.reset()


def restore_backup(tv, req, doc):
    op = req["action"]
    if op == "setup-verify":
        user_data.validate(tv, doc)
        return {"verification": "ready"}
    request = {"operation": "import", "archive": doc}
    finish = req.get("finishSetup") is True
    current = setup.state(tv) if finish else None
    if finish:
        tv.require(current["ready"] and not current["complete"], "Setup not pending")
    use_home = doc.get("useHome", False)
    tv.require(type(use_home) is bool, "Invalid Home choice")
    privacy = (tv.DATA / "privacy/enabled").exists()

    marker = tv.DATA / "setup.json"
    previous_marker = marker.read_bytes() if finish and marker.is_file() else None
    privacy_changed = False

    def complete():
        nonlocal privacy_changed
        if finish:
            setup.select_home(tv, use_home)
        if privacy != (tv.DATA / "privacy/enabled").exists():
            privacy_changed = True
            setup.apply_privacy(tv, not privacy)
        if finish:
            tv.save(marker, {"complete": True})

    def rollback():
        # restore() already put the files and DB back. Reconcile system effects
        # before restarting any service that consumes the restored settings.
        try:
            if finish:
                if previous_marker is None:
                    marker.unlink(missing_ok=True)
                else:
                    tv.atomic(marker, previous_marker)
                if current["selected"] != tv.SELECTION.exists():
                    setup.select_home(tv, current["selected"])
        finally:
            if privacy_changed:
                setup.set_privacy(tv, privacy)

    return user_data.perform(tv, request, before_commit=complete, on_rollback=rollback)


def main():
    sys.path.insert(0, "/var/lib/tvos-suite/lifecycle")
    import recover as tv

    automatic = sys.argv[1:] == ["automatic"]
    req = {"action": "automatic"} if automatic else json.load(sys.stdin)
    if req["action"] == "info" and req.get("page") == "transfer":
        return tv.read(tv.STATE / "transfer.json")
    if req["action"] == "info" and req.get("page") == "updates":
        return info(tv, "updates")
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
        # An atomic preference change must not contend with a running download.
        if req["action"] == "restrictions":
            return user_data.passcode(req)
        if req["action"] == "beta-setting":
            return updates.set_beta(tv, req["enabled"])
        if req["action"] == "cancel-transfer":
            state = tv.read(tv.STATE / "transfer.json")
            if state.get("token") != req.get("transferToken"):
                state = tv.read(tv.STATE / "software.json")
            tv.require(
                state.get("token") and state["token"] == req["transferToken"] and state["progress"] < 100,
                "Transfer ended",
            )
            tv.save(tv.STATE / "cancel.json", {"token": state["token"]})
            return {"requested": True}
    with (tv.DATA / ".lifecycle.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        result = perform(tv, req)
    # A nightly download may finish after the TV entered standby.
    if req["action"] in ("automatic", "update") and result.get("queued") and result.get("automatic") and tv.in_standby():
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
