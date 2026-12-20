"""Shell overlays, return frames and recent tasks. Run as tvos-suite-shell.service."""
import concurrent.futures
from contextlib import closing
import json
import os
import re
import selectors
import sqlite3
import subprocess
import sys
import time

from app_frames import CACHE, HOME, SAM, call, publish, update_recents
from center_frames import CenterFrames
from selection import APP, INSTALL, STATE, absent, disable, remove_home_hooks
from cards import RUNNING, external, launch, primary_card, safe_sample
from saver import request_screen_saver, saver_settings
from remote import DB
from channel import CORE, SHELL, HOME_TIMEOUT, SETTINGS, endpoint, init_cache, receive, send, Subscriptions, watch_directory
from volume import adjust_volume, arc_marker
import saver_policy

MAX_TASKS = 24
POWER = saver_policy.POWER
WINDOWS = saver_policy.WINDOWS


def camera_remote_mode():
    try:
        with closing(sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True, timeout=.025)) as connection:
            row = connection.execute("SELECT v FROM kv WHERE k='cameraRemoteMode'").fetchone()
        return json.loads(row[0]) if row else ""
    except (sqlite3.Error, ValueError, TypeError):
        return ""


def read_tasks():
    try:
        return [v for v in json.loads((CACHE / "tasks.json").read_text())["apps"] if external(v)]
    except (KeyError, TypeError, OSError, ValueError):
        return []


class ReturnCover:
    """Hold the outgoing card until the compositor maps this visit's still."""
    def __init__(self, directory, respond):
        self.respond = respond
        self.directory = directory
        self.deadline = None
        self.marker = None
        self.owner = ""
        self.image = ""

    def cancel(self):
        if self.marker:
            self.marker.unlink(missing_ok=True)
        self.marker = self.deadline = None

    def begin(self, owner, image, token):
        self.cancel()
        self.token = token
        self.owner = owner
        self.image = image if image in (owner+"-0.jpg", owner+"-1.jpg") else ""
        self.marker = self.directory / f"{time.monotonic_ns()}.return"
        self.deadline = time.monotonic() + .45
        publish(self.directory.parent/"return.json", {
            "token": self.marker.name, "app": owner, "image": self.image,
            "expires": round(time.time()*1000)+450,
        })
        self.marker.touch()

    def observe(self, now, windows, blocked):
        if self.deadline is None:
            return
        owner = primary_card(windows)
        if blocked or (owner and owner != self.owner):
            self.cancel()
            self.respond(self.token, None, None)
            return
        if now < self.deadline and not any(
                w.get("appId") == APP and not w.get("displayId")
                and w.get("windowType") == "_WEBOS_WINDOW_TYPE_FLOATING" for w in windows):
            return
        self.cancel()
        self.respond(self.token, self.owner, self.image)


def fresh_home_request(token, previous, asleep, action):
    # The settings subscription replays its last value on every service start.
    return (previous is not None and token != previous and not asleep and isinstance(token, str)
            and re.fullmatch(action + r":[0-9]{13}", token) is not None
            and 0 <= time.time()*1000-int(token.split(":")[1]) < 4000)


def request_reboot(token, previous, asleep):
    if not fresh_home_request(token, previous, asleep, "reboot"):
        return
    try:
        if call(SAM).get("appId") != APP:
            return
        subprocess.run(["systemctl", "--no-block", "reboot"], check=True, timeout=4)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print("Device restart refused:", error, flush=True)


def begin_reload(token, previous, asleep):
    if not fresh_home_request(token, previous, asleep, "reload"):
        return None
    try:
        if call(SAM).get("appId") != APP:
            return None
        if call("com.webos.applicationManager/closeByAppId", {"id": APP}).get("returnValue"):
            return time.monotonic() + 6
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print("Reload refused:", error, flush=True)
    return None


def request_standby(token, previous, asleep):
    # The first settings reply is persisted state. Never replay it at boot.
    if (previous is None or token == previous or asleep or not isinstance(token, str)
            or not re.fullmatch(r"[0-9]{13}", token) or not 0 <= time.time()*1000-int(token) < 4000):
        return
    try:
        result = call("com.webos.service.tvpower/power/powerOff", {"reason": "remoteKey"})
        if not result.get("returnValue"):
            print("Standby refused:", result.get("errorText"), flush=True)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print("Standby request failed:", error, flush=True)


ARC_VOLUME = "com.webos.service.eim/getArcVolume"
# EIM expects Qt keys, not evdev codes. It emits both CEC press and release.
def run():
    init_cache()
    requests = CACHE / "commands"
    for pattern in ("*.return", "*.center", "*.volume", "*.arc-level", "*.hud", "*.panel", "*.saver", "*.wake"):
        for path in requests.glob(pattern):
            path.unlink()
    volume_marker = None
    arc_level = None
    (CACHE/"volume-failed").unlink(missing_ok=True)
    (CACHE/"running.json").unlink(missing_ok=True)
    audio_jobs = concurrent.futures.ThreadPoolExecutor(max_workers=1)
    camera_marker = None
    jobs = concurrent.futures.ThreadPoolExecutor(max_workers=1)
    idle_jobs = concurrent.futures.ThreadPoolExecutor(max_workers=1)
    center_frames = CenterFrames()
    tasks = read_tasks()
    try:
        initial = update_recents() or []
        tasks = list(dict.fromkeys(tasks + [v for v in initial if external(v)]))[:MAX_TASKS]
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    visits = {}
    publish(CACHE/"tasks.json", {"apps": tasks, "visits": visits})
    active = ""
    prepared = None
    capture = None
    pending_app = ""
    launcher_running = None
    asleep = True
    power_state = {}
    windows_state = []
    recent_due = missing_due = verify_center = None
    command = None
    closing_center = False
    saver_token = None
    installed_fd = watch_directory(INSTALL.parent)
    idle_config = 0
    idle_due = time.monotonic()
    idle_attempt = None
    with selectors.DefaultSelector() as sel, Subscriptions(sel) as bus, endpoint(SHELL) as sock:
        def respond(token, owner=None, frame=None):
            send(sock, CORE, token, owner, frame)

        returning = ReturnCover(requests, respond)
        sel.register(sock, selectors.EVENT_READ, "gesture")

        def blocked():
            return asleep or saver_policy.native_active(power_state, windows_state)

        def stop_idle():
            nonlocal idle_config
            bus.remove("saver-idle")
            idle_config = 0

        def configure_idle():
            nonlocal idle_config
            seconds = 0 if blocked() else saver_settings()[0]
            if seconds == idle_config:
                return
            stop_idle()
            if seconds:
                bus.add("saver-idle", saver_policy.NOP, interval=seconds)
                idle_config = seconds

        def publish_native_minutes(reply):
            settings = reply.get("settings", {})
            try:
                minutes = int(settings["screenSaverTimer"])
            except (KeyError, TypeError, ValueError):
                return
            marker = requests / f"{max(0, minutes)}.native-saver-time"
            if not marker.exists():
                marker.touch()
            for path in requests.glob("*.native-saver-time"):
                if path != marker:
                    path.unlink(missing_ok=True)

        def refresh_center_frames():
            nonlocal saver_token
            card = primary_card(windows_state)
            overlay = any(w.get("appId") == APP and w.get("displayId", 0) == 0
                          and w.get("windowType") == "_WEBOS_WINDOW_TYPE_OVERLAY" for w in windows_state)
            floating = any(w.get("appId") == APP and w.get("displayId", 0) == 0
                           and w.get("windowType") == "_WEBOS_WINDOW_TYPE_FLOATING" for w in windows_state)
            # Recents excludes the stock Home, but its graphics follow the same
            # per-card capture decision as any other background for our HUD.
            owner = card if card and card != APP and re.fullmatch(r"[a-zA-Z0-9_.-]+", card) else None
            if not overlay or asleep:
                if saver_token:
                    (requests/saver_token).unlink(missing_ok=True)
                    (requests/(saver_token+".wake")).unlink(missing_ok=True)
                saver_token = None
            elif not saver_token:
                try:
                    saver = json.loads((CACHE/"saver.json").read_text())
                    token = saver.get("token", "")
                    if (re.fullmatch(r"[0-9]+\.saver", token) and saver.get("app") == card and
                            saver.get("expires", 0) >= round(time.time()*1000)):
                        saver_token = token
                        # Each request may claim a single overlay.
                        (CACHE/"saver.json").unlink(missing_ok=True)
                except (OSError, ValueError, TypeError):
                    pass
            center_frames.observe(owner if not asleep else None, overlay, floating)

        def foreground(app):
            nonlocal active, tasks, recent_due
            if app == active:
                return
            active = app
            if external(app):
                tasks = ([app] + [v for v in tasks if v != app])[:MAX_TASKS]
                visits[app] = time.monotonic_ns()//1000
                publish(CACHE/"tasks.json", {"apps":tasks, "visits":{v:visits.get(v,0) for v in tasks}})
                publish(CACHE/"foreground.json", {"id":app, "visit":visits[app]})
            elif app in HOME:
                recent_due = time.monotonic()+.35

        def action(token, kind, home_single):
            nonlocal prepared, capture, pending_app, command, verify_center, closing_center
            nonlocal volume_marker, camera_marker
            if blocked() or not STATE.is_file():
                return
            if kind in ("volume-up", "volume-down"):
                audio_jobs.submit(adjust_volume, kind, time.monotonic())
            if saver_token:
                if kind not in ("none", "prepare"):
                    (requests/(saver_token+".wake")).touch()
                return
            if launcher_running is not False and (home_single or kind in ("home", "recents")):
                camera_mode = camera_remote_mode()
                if (camera_mode == "pip" and home_single or
                        camera_mode == "camera" and kind in ("home", "recents")):
                    windows = call("com.webos.surfacemanager/getForegroundAppInfo").get("foregroundAppInfo", [])
                    owner = primary_card(windows) or active
                    present = owner == APP or any(
                        w.get("appId") == APP and not w.get("displayId") and
                        w.get("windowType") in ("_WEBOS_WINDOW_TYPE_OVERLAY", "_WEBOS_WINDOW_TYPE_FLOATING")
                        for w in windows
                    )
                    if present:
                        if camera_marker:
                            camera_marker.unlink(missing_ok=True)
                        camera_marker = requests / f"{time.monotonic_ns()}.camera-key"
                        publish(CACHE/"camera-key.json", {
                            "token": camera_marker.name, "action": "pin" if camera_mode == "pip" else kind,
                            "origin": owner if external(owner) else "", "expires": round(time.time()*1000)+3000,
                        })
                        camera_marker.touch()
                        prepared = None
                        return
            if kind in ("quick", "settings"):
                app = "com.webos.app.quicksettings" if kind == "quick" else "com.palm.app.settings"
                call("com.webos.applicationManager/launch", {"id":app,"params":{} if kind=="quick" else {"target":"general"}})
                return
            if kind == "none":
                return
            if kind in ("volume-up", "volume-down"):
                marker = requests / f"{time.time_ns() // 1000000}-{time.monotonic_ns()}-{kind[7:]}.volume"
                marker.touch()
                if volume_marker:
                    volume_marker.unlink(missing_ok=True)
                volume_marker = marker
                return
            if returning.deadline is not None and kind in ("prepare", "home"):
                return
            if kind == "prepare":
                pending_app = primary_card(windows_state) or active
                prepared = None
                if external(pending_app) and (capture is None or capture.done()):
                    capture = prepared = jobs.submit(safe_sample, pending_app)
                return
            if kind == "home":
                owner = primary_card(windows_state) or active
                # Never substitute a previous visit's thumbnail on timeout or DRM.
                image = ""
                if prepared and pending_app == owner:
                    try:
                        image = prepared.result(timeout=.14) or ""
                    except concurrent.futures.TimeoutError:
                        pass
                if (external(owner) and launcher_running and not any(
                        w.get("appId") == APP for w in windows_state)):
                    returning.begin(owner, image, token)
                    prepared = None
                    return True
                else:
                    prepared = None
                    respond(token, owner if external(owner) else "", image if external(owner) else None)
                    return True
            elif kind == "center":
                # SAM reports activation, including focus on our own overlay. The
                # primary card underneath it is the owner of this gesture.
                windows = call("com.webos.surfacemanager/getForegroundAppInfo").get("foregroundAppInfo", [])
                card = primary_card(windows)
                if not card:
                    return
                closing_center = any(w.get("appId") == APP and w.get("windowType") == "_WEBOS_WINDOW_TYPE_OVERLAY"
                                     for w in windows)
                if command:
                    (requests/command).unlink(missing_ok=True)
                command = f"{time.monotonic_ns()}.center"
                pending_app = card
                publish(CACHE/"center.json", {"token": command, "app": card, "expires": round(time.time()*1000)+12000})
                if external(card) and not closing_center:
                    center_frames.prepare(card, command)
                if launcher_running is False and card != APP and not closing_center:
                    launch(APP, "shellCenter")
                    verify_center = None
                else:
                    (requests/command).touch()
                    verify_center = time.monotonic() + 5
            elif kind == "recents":
                if prepared and pending_app == active:
                    try:
                        prepared.result(timeout=.18)
                    except concurrent.futures.TimeoutError:
                        pass
                windows = call("com.webos.surfacemanager/getForegroundAppInfo").get("foregroundAppInfo", [])
                owner = primary_card(windows) or active
                launch(APP, "recents", owner if external(owner) else "")
            prepared = None

        try:
            sel.register(installed_fd, selectors.EVENT_READ, "install")
            for method in (SAM, POWER, RUNNING, WINDOWS, ARC_VOLUME):
                bus.add(method)
            bus.add("saver-timing", SETTINGS, category="option", keys=["screenSaverTimer"])
            power_scope = {"app_id": APP, "category": "tvos-suite"}
            last_power = None
            reload_deadline = None
            try:
                call("com.webos.settingsservice/setSystemSettings",
                     {**power_scope, "settings": {"powerRequest": "idle"}})
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                print("Power request initialization failed:", error, flush=True)
            bus.add("standby", SETTINGS, **power_scope, keys=["powerRequest"])
            while STATE.is_file():
                deadlines = [d for d in (recent_due, missing_due, verify_center, idle_due, returning.deadline, reload_deadline) if d is not None]
                timeout = max(0,min(deadlines)-time.monotonic()) if deadlines else None
                for key, reply in bus.events(timeout):
                    which = key if isinstance(key, str) else key.data
                    if which == "gesture":
                        message = receive(sock, CORE)
                        if message:
                            token, kind, single = message
                            if time.monotonic_ns() - token < HOME_TIMEOUT * 1_000_000_000:
                                if asleep and kind == "home":
                                    respond(token, "")
                                elif not action(token, kind, single) and kind == "home":
                                    respond(token)
                        continue
                    if isinstance(key, str) and reply is None:
                        if which == "standby":
                            last_power = None
                        elif which == WINDOWS:
                            windows_state = []
                            center_frames.observe(None, False)
                        elif which == POWER:
                            asleep = True
                            idle_due = time.monotonic()
                            refresh_center_frames()
                        elif which == RUNNING:
                            launcher_running = None
                            (CACHE / "running.json").unlink(missing_ok=True)
                        elif which == ARC_VOLUME:
                            arc_level = arc_marker(requests, arc_level, None)
                        elif which == SAM:
                            active = ""
                        continue
                    if which == "standby":
                        token = reply.get("settings", {}).get("powerRequest", "")
                        if reload_deadline is None:
                            if isinstance(token, str) and token.startswith("reboot:"):
                                request_reboot(token, last_power, asleep)
                            else:
                                reload_deadline = begin_reload(token, last_power, asleep)
                                if reload_deadline is None:
                                    request_standby(token, last_power, asleep)
                        last_power = token
                        continue
                    if which == "install":
                        os.read(installed_fd,65536)
                        missing_due = time.monotonic()+15 if not (INSTALL/"app/main.qml").is_file() else None
                    elif which == ARC_VOLUME:
                        arc_level = arc_marker(requests, arc_level, reply.get("Volume"))
                    elif which == "saver-idle":
                        if reply.get("status") in ("expired", "removed"):
                            stop_idle()
                            idle_due = time.monotonic()
                            if (reply["status"] == "expired" and not blocked()
                                    and (idle_attempt is None or idle_attempt.done())):
                                idle_attempt = idle_jobs.submit(request_screen_saver, True)
                    elif which == "saver-timing":
                        publish_native_minutes(reply)
                    else:
                        if which == WINDOWS:
                            windows_state = reply.get("foregroundAppInfo", [])
                            refresh_center_frames()
                        elif which == SAM:
                            foreground(reply.get("appId",""))
                        elif which == RUNNING:
                            ids = [v["id"] for v in reply.get("running", []) if external(v.get("id"))]
                            launcher_running = any(v.get("id")==APP for v in reply.get("running", []))
                            publish(CACHE/"running.json", {"apps": ids, "launcher": launcher_running})
                        elif which == POWER:
                            power_state = reply
                            if reply.get("state") and asleep != (reply["state"] != "Active"):
                                asleep = reply["state"] != "Active"
                                idle_due = time.monotonic()
                                refresh_center_frames()
                now = time.monotonic()
                returning.observe(now, windows_state, blocked() or bool(saver_token))
                # Wait for the old process to leave SAM before relaunching.
                # Never reuse a previous settings request after sleep or restart.
                if reload_deadline is not None:
                    if asleep or not STATE.is_file():
                        reload_deadline = None
                    elif launcher_running is False or now >= reload_deadline:
                        reload_deadline = None
                        try:
                            launch(APP, "reload")
                        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
                            print("Reload failed:", error, flush=True)
                if now >= idle_due:
                    configure_idle()
                    idle_due = now+5
                if missing_due is not None and now >= missing_due:
                    if absent():
                        disable()
                        remove_home_hooks()
                        return
                    missing_due = None if (INSTALL/"app/main.qml").is_file() else now+15
                if recent_due is not None and now >= recent_due:
                    jobs.submit(update_recents)
                    recent_due = None
                if verify_center is not None and now >= verify_center:
                    # Never activate a resident launcher to deliver an overlay command.
                    # Cold start only if the OS actually reclaimed it mid-delivery.
                    (requests/command).unlink(missing_ok=True)
                    if (not blocked() and launcher_running is False
                            and not closing_center and external(active) and pending_app == active):
                        launch(APP, "shellCenter")
                    verify_center = None
        finally:
            center_frames.close()
            stop_idle()
            os.close(installed_fd)
            jobs.shutdown(wait=True)
            audio_jobs.shutdown(wait=True)
            idle_jobs.shutdown(wait=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["screen-saver"]:
        request_screen_saver()
    else:
        run()
