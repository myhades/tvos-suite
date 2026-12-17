"""Event-driven Home, return frames and recent tasks. Run as tvos-suite-shell.service."""
import concurrent.futures
from contextlib import closing
import ctypes
import fcntl
import json
import os
from pathlib import Path
import re
import selectors
import socket
import sqlite3
import stat
import subprocess
import sys
import time

from app_frames import CACHE, HOME, SAM, call, publish, sample, update_recents
from center_frames import CenterFrames
from home_profile import APP, INSTALL, STATE, absent, disable, select
from home_remote import DB, replace_volume
import saver_policy

MAX_TASKS = 24
RUNNING = "com.webos.applicationManager/running"
POWER = saver_policy.POWER
SETTINGS = "com.webos.settingsservice/getSystemSettings"
WINDOWS = saver_policy.WINDOWS
REMOTE = Path(__file__).with_name("home_remote.py")


def external(app):
    return (isinstance(app, str) and re.fullmatch(r"[a-zA-Z0-9_.-]+", app)
            and app not in HOME and app != saver_policy.NATIVE_APP
            and not app.startswith("com.webos.app.starfish_flutter_systemui"))


def subscribe(uri, **options):
    params = {"subscribe": True, **options}
    if uri == SETTINGS and not options:
        params.update(category="general", keys=["defaultApps"])
    return subprocess.Popen(["luna-send", "-i", "luna://" + uri, json.dumps(params)],
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)


def launch(app, kind=None, origin=None, frame=None):
    params = {"activateType": kind, "t": int(time.time()*1000)} if kind else {}
    if origin is not None:
        params["origin"] = origin
    if frame is not None:
        params["returnFrame"] = frame
    reply = call("com.webos.applicationManager/launch", {"id": app, "params": params})
    if not reply.get("returnValue"):
        raise RuntimeError("SAM refused to launch " + app)


class WarmHome:
    """Preload once per wake or eviction, without competing with SAM for focus."""
    def __init__(self):
        self.due = None
        self.last = None
        self.attempts = 0

    def update(self, now, asleep, running, eligible):
        if asleep or (running and self.last is not None and now - self.last >= 90):
            self.last = None
            self.attempts = 0
        if asleep or running is not False or not eligible:
            self.due = None
        elif self.last is None:
            if self.due is None:
                self.due = now + .45
        elif self.due is None:
            # Back off after rapid reclaims. A second failure must not disable
            # background notifications for the rest of the power cycle.
            self.due = max(now + .45, self.last + (15 if self.attempts < 2 else 90))

    def fire(self, now):
        if self.due is None or now < self.due:
            return
        self.due = None
        if self.last is None or now - self.last >= 90:
            self.attempts = 0
        self.attempts += 1
        self.last = now
        try:
            # A Home key may already be launching the card. Never send a
            # background relaunch to a running instance or retry in normal mode.
            apps = call(RUNNING)
            if not apps.get("returnValue") or any(a.get("id") == APP for a in apps["running"]):
                return
            result = call("com.webos.applicationManager/launch", {
                "id": APP, "preload": "full", "noSplash": True, "spinner": False,
                "params": {"activateType": "shellWarm"},
            })
            if not result.get("returnValue"):
                print("Home preload declined", flush=True)
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
            print("Home preload unavailable:", error, flush=True)


def camera_remote_mode():
    try:
        with sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True, timeout=.025) as connection:
            row = connection.execute("SELECT v FROM kv WHERE k='cameraRemoteMode'").fetchone()
        return json.loads(row[0]) if row else ""
    except (sqlite3.Error, ValueError, TypeError):
        return ""


def watch_directory(directory):
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK)
    if fd < 0:
        raise OSError(ctypes.get_errno(), "inotify_init1")
    if libc.inotify_add_watch(fd, os.fsencode(directory), 0x40|0x80|0x100|0x200) < 0:
        os.close(fd)
        raise OSError(ctypes.get_errno(), f"watch {directory}")
    return fd


# The authenticated VNC relay uses F13..F16 for Home and F17/F18 for volume.
# Subscribe only to those six keys on its named virtual device. Do not grab it.
RELAY_VOLUME = {187: "volume-down", 188: "volume-up"}
RELAY_KEYS = {183: "prepare", 184: "home", 185: "center", 186: "recents"}


def relay_input():
    for d in Path("/sys/class/input").glob("event*"):
        try:
            if (d / "device/name").read_text().strip() != "vramvnc injector":
                continue
            fd = os.open("/dev/input/" + d.name, os.O_RDONLY | os.O_NONBLOCK)
        except OSError:
            continue
        try:
            import struct
            mask = (ctypes.c_ubyte * 96)()
            for code in (*RELAY_KEYS, *RELAY_VOLUME):
                mask[code // 8] |= 1 << (code % 8)
            fcntl.ioctl(fd, 0x40104593, struct.pack("=IIQ", 1, len(mask), ctypes.addressof(mask)))
            return fd
        except OSError:
            os.close(fd)
    return None


def primary_card(windows):
    return next((w.get("appId") for w in windows if w.get("primary")
                 and w.get("windowType") == "_WEBOS_WINDOW_TYPE_CARD"
                 and w.get("displayId", 0) == 0), None)


def read_tasks():
    try:
        return [v for v in json.loads((CACHE / "tasks.json").read_text())["apps"] if external(v)]
    except (KeyError, TypeError, OSError, ValueError):
        return []


def safe_sample(app):
    if not external(app):
        return None
    try:
        # The remote gesture worker and a manual saver request share capture.
        with (CACHE/"capture.lock").open("ab") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return sample(app)
    except (ValueError, OSError, subprocess.SubprocessError):
        return None


class ReturnCover:
    """Hold the outgoing card until the compositor maps this visit's still."""
    def __init__(self, directory):
        self.directory = directory
        self.deadline = None
        self.marker = None
        self.owner = ""
        self.image = ""

    def cancel(self):
        if self.marker:
            self.marker.unlink(missing_ok=True)
        self.marker = self.deadline = None

    def begin(self, owner, image):
        self.cancel()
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
            return
        if now < self.deadline and not any(
                w.get("appId") == APP and not w.get("displayId")
                and w.get("windowType") == "_WEBOS_WINDOW_TYPE_FLOATING" for w in windows):
            return
        self.cancel()
        launch(APP, "home", self.owner, self.image)


def saver_settings():
    try:
        with closing(sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.025)) as connection:
            row = connection.execute("SELECT v FROM kv WHERE k='prefs'").fetchone()
        prefs = json.loads(row[0]) if row else {}
        minutes = prefs.get("saverMinutes", 2)
        return (minutes * 60 if type(minutes) is int and minutes in (2, 5, 10, 15, 30)
                and prefs.get("saverSelection") != "Disabled" else 0,
                prefs.get("saverDuringAudio") is not False)
    except (sqlite3.Error, ValueError, AttributeError):
        # No persisted preferences before the first launcher session.
        return (120, True) if not DB.is_file() else (0, False)


def request_screen_saver(automatic=False):
    windows = call(WINDOWS).get("foregroundAppInfo", [])
    owner = primary_card(windows)
    requests = CACHE / "commands"
    if not STATE.is_file() or not requests.is_dir() or not (external(owner) or automatic and owner == APP):
        return
    if not saver_policy.may_present(call(POWER), windows):
        return
    if any(w.get("appId") == APP and w.get("windowType") == "_WEBOS_WINDOW_TYPE_OVERLAY" for w in windows):
        return
    if automatic:
        seconds, allow_audio = saver_settings()
        if not seconds:
            return
        media = call(saver_policy.MEDIA)
        kind = saver_policy.playback(owner, APP, media, call(saver_policy.VIDEO),
                                     call(saver_policy.PIPELINES))
        if kind != "idle" and not (allow_audio and kind == "audio"):
            return
    else:
        try:
            media = call(saver_policy.MEDIA)
        except (OSError, ValueError, subprocess.SubprocessError):
            media = {}
    token = f"{time.monotonic_ns()}.saver"
    running = call(RUNNING).get("running", [])
    snapshot = safe_sample(owner) if owner != APP else None
    windows = call(WINDOWS).get("foregroundAppInfo", [])
    if primary_card(windows) != owner or not saver_policy.may_present(call(POWER), windows):
        return
    for path in requests.glob("*.saver*"):
        path.unlink(missing_ok=True)
    publish(CACHE/"saver.json", {"token": token, "app": owner, "image": snapshot or "",
                                "automatic": automatic,
                                "mediaPlaying": (automatic and kind == "audio") or saver_policy.media_playing(media, APP),
                                "expires": round(time.time()*1000)+12000})
    if owner == APP or any(v.get("id") == APP for v in running):
        (requests/token).touch()
    else:
        launch(APP, "shellSaver")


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
ARC_KEYS = {"volume-up": 0x01000072, "volume-down": 0x01000070}


def arc_marker(directory, previous, value):
    # The private EIM subscription belongs to the shell. Encode the latest
    # report in the filename so QML can also read it after a cold start.
    level = value if type(value) is int and 0 <= value <= 100 else "unknown"
    marker = directory / f"{level}.arc-level"
    if marker != previous:
        if previous is None:
            marker.touch()
        else:
            previous.replace(marker)
    return marker


def adjust_volume(kind, queued):
    # Serialize repeats independently of frames and Home gestures. Never replay
    # a timed-out command: the receiver may already have applied it.
    failed = CACHE / "volume-failed"
    if time.monotonic() - queued > .45:
        return
    if failed.exists():
        if time.time() - failed.stat().st_mtime < 30:
            return
        failed.unlink(missing_ok=True)
    try:
        status = call("com.webos.service.audio/master/getVolume").get("volumeStatus") or {}
        if time.monotonic() - queued > .45:
            return
        if (status.get("soundOutput") in ("external_arc", "external_earc")
                and status.get("externalDeviceControl") is True
                and status.get("volumeSyncable") is False):
            result = call("com.webos.service.eim/cec/sendKeyEvent", {"key": ARC_KEYS[kind]})
        else:
            # Public volumeUp/Down also ask LG to draw its own HUD.
            # Bind the silent step to the output whose level we just read.
            route = status.get("soundOutput")
            level = status.get("volume")
            maximum = status.get("maxVolume", 100)
            if (not isinstance(route, str) or not route or type(level) is not int
                    or type(maximum) is not int or not 0 <= level <= maximum <= 100):
                raise ValueError("Invalid master volume")
            target = min(maximum, max(0, level + (1 if kind == "volume-up" else -1)))
            if target == level:
                return
            result = call("com.webos.service.audio/master/setVolume",
                          {"soundOutput": route, "volume": target, "uiDisplay": False})
        if result.get("returnValue"):
            return
    except (OSError, ValueError, subprocess.SubprocessError, AttributeError):
        pass
    failed.touch()
    print("Audio command failed, returning volume keys to LG", flush=True)


def update_task(script, action):
    path = (INSTALL / "app/platform/webos/maintenance" if action == "automatic" else Path("/var/lib/tvos-suite/lifecycle")) / script
    if not path.is_file():
        return
    try:
        subprocess.Popen(["systemd-run", "--no-block", "--collect",
                          "--unit=tvos-suite-" + action, sys.executable, "-B", str(path), action],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError as exc:
        print("Update worker unavailable:", exc, flush=True)


def run():
    os.umask(0o077)
    CACHE.mkdir(exist_ok=True, mode=0o700)
    info = CACHE.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError("Invalid app frame cache directory")
    requests = CACHE / "commands"
    requests.mkdir(exist_ok=True)
    returning = ReturnCover(requests)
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
    warm = WarmHome()
    device = None
    remote = None
    asleep = True
    power_state = {}
    windows_state = []
    recent_due = missing_due = verify_center = None
    command = None
    closing_center = False
    saver_token = None
    subscriptions = []
    installed_fd = watch_directory(INSTALL.parent)
    inputs_fd = watch_directory("/dev/input")
    relay_fd = None
    idle_proc = None
    idle_config = 0
    updates_due = time.monotonic() + 90
    idle_due = time.monotonic()
    idle_attempt = None
    native_marker = requests / "active.native-saver"
    with selectors.DefaultSelector() as sel:
        def native_saver_changed():
            if saver_policy.native_active(power_state, windows_state):
                if not native_marker.exists():
                    native_marker.touch()
                    unhook()
            elif native_marker.exists():
                native_marker.unlink(missing_ok=True)
                if not asleep:
                    hook()

        def stop_idle():
            nonlocal idle_proc, idle_config
            if idle_proc:
                sel.unregister(idle_proc.stdout)
                idle_proc.terminate()
                idle_proc.wait()
                idle_proc = None
            idle_config = 0

        def configure_idle():
            nonlocal idle_proc, idle_config
            seconds = 0 if asleep or native_marker.exists() else saver_settings()[0]
            if seconds == idle_config:
                return
            stop_idle()
            if seconds:
                idle_proc = subscribe(saver_policy.NOP, interval=seconds)
                idle_config = seconds
                sel.register(idle_proc.stdout, selectors.EVENT_READ, "saver-idle")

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

        def connect_relay():
            nonlocal relay_fd
            if relay_fd is None:
                relay_fd = relay_input()
                if relay_fd is not None:
                    sel.register(relay_fd, selectors.EVENT_READ, "relay")

        def disconnect_relay():
            nonlocal relay_fd
            if relay_fd is not None:
                sel.unregister(relay_fd)
                os.close(relay_fd)
                relay_fd = None

        def unhook():
            nonlocal remote, device
            if device:
                sel.unregister(device)
                device.close()
                device = None
            if remote:
                try:
                    remote.wait(timeout=.5)
                except subprocess.TimeoutExpired:
                    remote.terminate()
                    remote.wait()
                remote = None
            (CACHE/"remote-ready").unlink(missing_ok=True)

        def hook():
            nonlocal remote, device
            if remote:
                return
            device, child = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
            try:
                remote = subprocess.Popen([sys.executable, str(REMOTE), str(child.fileno())],
                                          pass_fds=(child.fileno(),))
            finally:
                child.close()
            sel.register(device, selectors.EVENT_READ, "remote")

        def foreground(app):
            nonlocal active, tasks, recent_due
            if app == active:
                return
            active = app
            if app == APP and Path("/var/lib/tvos-suite/lifecycle/transaction.json").is_file():
                update_task("recover.py", "confirm-trial")
            if external(app):
                tasks = ([app] + [v for v in tasks if v != app])[:MAX_TASKS]
                visits[app] = time.monotonic_ns()//1000
                publish(CACHE/"tasks.json", {"apps":tasks, "visits":{v:visits.get(v,0) for v in tasks}})
                publish(CACHE/"foreground.json", {"id":app, "visit":visits[app]})
            elif app in HOME:
                recent_due = time.monotonic()+.35

        def action(kind, home_single=False):
            nonlocal prepared, capture, pending_app, command, verify_center, closing_center
            nonlocal volume_marker, camera_marker
            if kind == "ready":
                (CACHE/"remote-ready").touch()
                return
            if asleep or native_marker.exists() or not STATE.is_file():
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
                    returning.begin(owner, image)
                else:
                    launch(APP, "home", owner if external(owner) else "", image if external(owner) else None)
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
            sel.register(inputs_fd, selectors.EVENT_READ, "inputs")
            connect_relay()
            for method in (SAM, POWER, RUNNING, SETTINGS, WINDOWS, ARC_VOLUME):
                proc = subscribe(method)
                subscriptions.append(proc)
                sel.register(proc.stdout, selectors.EVENT_READ, method)
            native_settings = subscribe(SETTINGS, category="option", keys=["screenSaverTimer"])
            subscriptions.append(native_settings)
            sel.register(native_settings.stdout, selectors.EVENT_READ, "saver-timing")
            power_scope = {"app_id": APP, "category": "tvos-suite"}
            last_power = None
            reload_deadline = None
            try:
                call("com.webos.settingsservice/setSystemSettings",
                     {**power_scope, "settings": {"powerRequest": "idle"}})
                power_requests = subscribe(SETTINGS, **power_scope, keys=["powerRequest"])
                subscriptions.append(power_requests)
                sel.register(power_requests.stdout, selectors.EVENT_READ, "standby")
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                print("Standby listener unavailable:", error, flush=True)
            while STATE.is_file():
                deadlines = [d for d in (recent_due, missing_due, verify_center, idle_due, updates_due, warm.due, returning.deadline, reload_deadline) if d is not None]
                timeout = max(0,min(deadlines)-time.monotonic()) if deadlines else None
                for key,_ in sel.select(timeout):
                    which = key.data
                    if which == "standby":
                        line = key.fileobj.readline()
                        reply = json.loads(line) if line else {}
                        if not reply.get("returnValue"):
                            sel.unregister(key.fileobj)
                            continue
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
                    elif which == "inputs":
                        os.read(inputs_fd,65536)
                        connect_relay()
                        if not asleep and not native_marker.exists() and remote is None:
                            hook()
                    elif which == "relay":
                        from home_remote import EVENT
                        try:
                            events = os.read(relay_fd, EVENT.size * 32)
                        except OSError:
                            events = b""
                        if not events:
                            disconnect_relay()
                            connect_relay()
                        for _, _, event_type, code, value in EVENT.iter_unpack(events):
                            if event_type == 1 and value == 1 and code in RELAY_VOLUME:
                                if not asleep and not native_marker.exists():
                                    if replace_volume():
                                        action(RELAY_VOLUME[code])
                                    else:
                                        method = "volumeDown" if code == 187 else "volumeUp"
                                        audio_jobs.submit(call, "com.webos.audio/" + method)
                            elif event_type == 1 and value == 1 and code in RELAY_KEYS:
                                from home_remote import HOME as HOME_KEY, mapping, notice_key
                                if code in (183, 184) and notice_key(HOME_KEY, probe=code == 183):
                                    continue
                                enabled,actions = mapping("home")
                                if code == 183:
                                    if enabled and any(v in ("home","recents") for v in actions): action("prepare")
                                elif enabled:
                                    action(actions[{184:0,185:1,186:2}[code]], home_single=code == 184)
                                elif code == 184:
                                    action("home")
                    elif which == "remote":
                        if device is None or key.fileobj is not device:
                            continue
                        msg = device.recv(40)
                        if msg:
                            kind = msg.decode("ascii")
                            prefix, separator, mapped = kind.partition(":")
                            if prefix == "home-single" and separator:
                                action(mapped, home_single=True)
                            else:
                                action(kind)
                        else:
                            unhook()
                            print("Magic Remote unavailable; Home is handled by SAM", flush=True)
                    elif which == ARC_VOLUME:
                        line = key.fileobj.readline()
                        try:
                            report = json.loads(line) if line else {}
                            if not line or report.get("returnValue") is False:
                                sel.unregister(key.fileobj)
                            # EIM returns {"Volume": n}, without a returnValue.
                            arc_level = arc_marker(requests, arc_level, report.get("Volume"))
                        except (OSError, ValueError, AttributeError):
                            arc_level = None
                    elif which == "saver-idle":
                        line = key.fileobj.readline()
                        reply = json.loads(line) if line else {}
                        if not reply.get("returnValue"):
                            stop_idle()
                        elif reply.get("status") in ("expired", "removed"):
                            stop_idle()
                            idle_due = time.monotonic()
                            if (reply["status"] == "expired" and not asleep and not native_marker.exists()
                                    and (idle_attempt is None or idle_attempt.done())):
                                idle_attempt = idle_jobs.submit(request_screen_saver, True)
                    elif which == "saver-timing":
                        line = key.fileobj.readline()
                        if not line:
                            sel.unregister(key.fileobj)
                        else:
                            reply = json.loads(line)
                            if reply.get("returnValue"):
                                publish_native_minutes(reply)
                    else:
                        line = key.fileobj.readline()
                        if which == WINDOWS and not line:
                            sel.unregister(key.fileobj)
                            center_frames.observe(None, False)
                            continue
                        if not line:
                            raise RuntimeError("Subscription closed: "+which)
                        reply = json.loads(line)
                        if which == WINDOWS and not reply.get("returnValue"):
                            center_frames.observe(None, False)
                            continue
                        if not reply.get("returnValue"):
                            raise RuntimeError("Subscription refused: "+which)
                        if which == WINDOWS:
                            windows_state = reply.get("foregroundAppInfo", [])
                            native_saver_changed()
                            refresh_center_frames()
                        elif which == SAM:
                            foreground(reply.get("appId",""))
                        elif which == RUNNING:
                            ids = [v["id"] for v in reply.get("running", []) if external(v.get("id"))]
                            launcher_running = any(v.get("id")==APP for v in reply.get("running", []))
                            publish(CACHE/"running.json", {"apps": ids, "launcher": launcher_running})
                        elif which == SETTINGS:
                            defaults = reply.get("settings", {}).get("defaultApps")
                            if isinstance(defaults, dict) and not defaults.get("home") and STATE.exists():
                                select(APP)
                        elif which == POWER:
                            if (reply.get("state") == "Active Standby"
                                    and power_state.get("state") != "Active Standby"):
                                update_task("next.py", "standby")
                            power_state = reply
                            native_saver_changed()
                            if reply.get("state") and asleep != (reply["state"] != "Active"):
                                asleep = reply["state"] != "Active"
                                idle_due = time.monotonic()
                                refresh_center_frames()
                                if asleep:
                                    unhook()
                                elif not native_marker.exists():
                                    hook()
                now = time.monotonic()
                if now >= updates_due:
                    updates_due = now + (300 if asleep else 3600)
                    if not asleep and Path("/var/lib/tvos-suite/automatic-updates").is_file():
                        update_task("service.py", "automatic")
                returning.observe(now, windows_state, asleep or native_marker.exists() or bool(saver_token))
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
                card = primary_card(windows_state)
                warm.update(now, asleep, launcher_running,
                            bool(reload_deadline is None and card and card != APP and active != APP and not saver_token
                                 and not missing_due and not native_marker.exists()))
                warm.fire(now)
                if now >= idle_due:
                    configure_idle()
                    idle_due = now+5
                if missing_due is not None and now >= missing_due:
                    if absent():
                        unhook()
                        disable()
                        Path("/var/lib/webosbrew/init.d/62-tvos-suite-shell").unlink(missing_ok=True)
                        return
                    missing_due = None if (INSTALL/"app/main.qml").is_file() else now+15
                if recent_due is not None and now >= recent_due:
                    jobs.submit(update_recents)
                    recent_due = None
                if verify_center is not None and now >= verify_center:
                    # Never activate a resident launcher to deliver an overlay command.
                    # Cold start only if the OS actually reclaimed it mid-delivery.
                    (requests/command).unlink(missing_ok=True)
                    if (not asleep and not native_marker.exists() and launcher_running is False
                            and not closing_center and external(active) and pending_app == active):
                        launch(APP, "shellCenter")
                    verify_center = None
        finally:
            center_frames.close()
            stop_idle()
            disconnect_relay()
            unhook()
            os.close(installed_fd)
            os.close(inputs_fd)
            for p in subscriptions:
                p.terminate()
                p.wait()
            jobs.shutdown(wait=True)
            audio_jobs.shutdown(wait=True)
            idle_jobs.shutdown(wait=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["screen-saver"]:
        request_screen_saver()
    else:
        run()
