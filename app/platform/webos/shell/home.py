"""Home activation and remote ownership. No inventory, captures or UI dependencies."""
import concurrent.futures
import ctypes
import fcntl
import os
from pathlib import Path
import selectors
import socket
import subprocess
import sys
import time

from app_frames import CACHE, call
from cards import RUNNING, launch, primary_card
from channel import CORE, SHELL, HOME_TIMEOUT, SETTINGS, endpoint, init_cache, receive, send, Subscriptions, watch_directory
from remote import replace_volume
from selection import APP, INSTALL, STATE, STOCK, enable, select
from volume import RELAY_VOLUME
import saver_policy

POWER = saver_policy.POWER
WINDOWS = saver_policy.WINDOWS
REMOTE = Path(__file__).with_name("remote.py")


class WarmHome:
    """Preload once per wake or eviction, without competing with SAM for focus."""
    def __init__(self):
        self.generation = 0
        self.due = None
        self.last = None
        self.attempts = 0

    def update(self, now, asleep, running, eligible):
        if asleep or (running and self.last is not None and now - self.last >= 90):
            self.last = None
            self.attempts = 0
        if asleep or running is not False or not eligible:
            self.generation += 1
            self.due = None
        elif self.last is None:
            if self.due is None:
                self.due = now + .45
        elif self.due is None:
            # Back off after rapid reclaims. A second failure must not disable
            # background notifications for the rest of the power cycle.
            self.due = max(now + .45, self.last + (15 if self.attempts < 2 else 90))

    def fire(self, now, executor=None):
        if self.due is None or now < self.due:
            return
        self.due = None
        if self.last is None or now - self.last >= 90:
            self.attempts = 0
        self.attempts += 1
        self.last = now
        if executor is None:
            self.preload()
        else:
            executor.submit(self.preload, self.generation)

    def preload(self, generation=None):
        try:
            # A Home key may already be launching the card. Never send a
            # background relaunch to a running instance or retry in normal mode.
            apps = call(RUNNING)
            if not apps.get("returnValue") or any(a.get("id") == APP for a in apps["running"]):
                return
            if generation is not None and generation != self.generation:
                return
            result = call("com.webos.applicationManager/launch", {
                "id": APP, "preload": "full", "noSplash": True, "spinner": False,
                "params": {"activateType": "shellWarm"},
            })
            if not result.get("returnValue"):
                print("Home preload declined", flush=True)
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
            print("Home preload unavailable:", error, flush=True)


# The authenticated VNC relay uses F13..F16 for Home and F17/F18 for volume.
# Subscribe only to those six keys on its named virtual device. Do not grab it.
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



class Activation:
    """Only Home may activate the card. Shell can prepare a frame or consume the gesture."""
    def __init__(self, sock, fallback):
        self.sock = sock
        self.fallback = fallback
        self.cancel()

    def cancel(self):
        self.origin = self.token = self.deadline = None
        self.attempts = 0

    def request(self, kind, single, origin=None):
        if self.token:
            if kind in ("prepare", "home"):
                return
            if kind in ("recents", "center", "quick", "settings"):
                self.cancel()
        token = time.monotonic_ns()
        delivered = send(self.sock, SHELL, token, kind, single)
        if kind == "home":
            self.origin = origin
            self.token = token
            self.deadline = time.monotonic() + HOME_TIMEOUT
            if not delivered:
                self.finish(token, "", None)
        elif not delivered and kind in ("volume-up", "volume-down"):
            call("com.webos.audio/" + ("volumeUp" if kind == "volume-up" else "volumeDown"))
        elif not delivered and kind == "recents":
            launch(APP, "recents")

    def finish(self, token, owner, frame):
        if not self.token or token != self.token or self.attempts:
            return
        if owner is None:
            self.cancel()
            return
        self.origin = self.origin or owner
        self._launch(owner, frame)
        if self.origin == APP:
            # Still send the gesture to the existing card for in-app navigation.
            self.cancel()

    def _launch(self, owner, frame):
        self.attempts += 1
        try:
            launch(APP, "home", owner, frame)
        except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
            print("Home activation failed:", error, flush=True)
            self.deadline = time.monotonic() + .35
        else:
            # Acknowledgement from SAM does not imply a visible card.
            self.deadline = time.monotonic() + (5 if self.attempts == 1 else 3)

    def observe(self, card):
        if not self.token or not card:
            return
        if card == APP or (self.origin and card != self.origin):
            self.cancel()

    def expire(self, now):
        if self.deadline is None or now < self.deadline:
            return
        if not self.attempts:
            self.finish(self.token, "", None)
            return
        # One bounded check per timeout covers a missed compositor event.
        # Avoid switching apps when the active screen cannot be established.
        try:
            power = call(POWER)
            reply = call(WINDOWS)
            windows = reply.get("foregroundAppInfo", [])
            if (not reply.get("returnValue") or not saver_policy.may_present(power, windows)):
                self.cancel()
                return
        except (OSError, ValueError, subprocess.SubprocessError):
            self.cancel()
            return
        self.observe(primary_card(windows))
        if not self.token:
            return
        if self.attempts == 1:
            self._launch("", None)
        else:
            self.cancel()
            self.fallback()


def run():
    init_cache()
    (CACHE / "remote-ready").unlink(missing_ok=True)
    warm = WarmHome()
    remote = device = relay_fd = None
    asleep = True
    power_state = {}
    windows = []
    running = None
    inputs_fd = watch_directory("/dev/input")
    selection_fd = watch_directory(STATE.parent)
    with selectors.DefaultSelector() as sel, Subscriptions(sel) as bus, endpoint(CORE) as sock, concurrent.futures.ThreadPoolExecutor(2) as jobs:
        bypass = False

        def fallback():
            nonlocal bypass
            bypass = True
            unhook()
            print("Home did not become visible, returning control to LG", flush=True)
            launch(STOCK)

        activation = Activation(sock, fallback)
        native_marker = CACHE / "commands/active.native-saver"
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
            if remote or bypass:
                return
            device, child = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
            try:
                remote = subprocess.Popen([sys.executable, str(REMOTE), str(child.fileno())],
                                          pass_fds=(child.fileno(),))
            finally:
                child.close()
            sel.register(device, selectors.EVENT_READ, "remote")


        def action(kind, home_single=False):
            if kind == "ready":
                (CACHE / "remote-ready").touch()
            elif not asleep and not native_marker.exists() and STATE.is_file():
                if kind == "home":
                    warm.generation += 1
                activation.request(kind, home_single, primary_card(windows))

        try:
            sel.register(selection_fd, selectors.EVENT_READ, "selection")
            sel.register(sock, selectors.EVENT_READ, "response")
            sel.register(inputs_fd, selectors.EVENT_READ, "inputs")
            connect_relay()
            for method in (POWER, WINDOWS, RUNNING):
                bus.add(method)
            bus.add(SETTINGS, category="general", keys=["defaultApps"])
            # Never serialize input readiness behind the system profile round trips.
            def check_profile():
                for delay in (0, 1, 3):
                    if delay:
                        time.sleep(delay)
                    if not STATE.is_file():
                        return
                    try:
                        enable()
                        return
                    except (OSError, ValueError, RuntimeError, KeyError, subprocess.SubprocessError) as error:
                        print("Home profile unavailable:", error, flush=True)

            profile = jobs.submit(check_profile)
            while STATE.is_file():
                deadlines = [d for d in (warm.due, activation.deadline) if d is not None]
                timeout = max(0, min(deadlines) - time.monotonic()) if deadlines else None
                for key, reply in bus.events(timeout):
                    which = key if isinstance(key, str) else key.data
                    if which == "selection":
                        os.read(selection_fd, 65536)
                        if not STATE.is_file():
                            return
                    elif which == "response":
                        reply = receive(sock, SHELL)
                        if reply:
                            activation.finish(*reply)
                    elif which == "inputs":
                        os.read(inputs_fd,65536)
                        connect_relay()
                        if not asleep and not native_marker.exists() and remote is None:
                            hook()
                    elif which == "relay":
                        from remote import EVENT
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
                                        jobs.submit(call, "com.webos.audio/" + method)
                            elif event_type == 1 and value == 1 and code in RELAY_KEYS:
                                from remote import HOME as HOME_KEY, mapping, notice_key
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
                    else:
                        if reply is None:
                            if which == POWER:
                                asleep = True
                                activation.cancel()
                                unhook()
                            elif which == RUNNING:
                                running = None
                            elif which == WINDOWS:
                                windows = []
                            continue
                        if which == RUNNING:
                            running = any(a.get("id") == APP for a in reply.get("running", []))
                        elif which == SETTINGS:
                            defaults = reply.get("settings", {}).get("defaultApps")
                            if isinstance(defaults, dict) and not defaults.get("home") and profile.done():
                                jobs.submit(select, APP)
                        elif which == POWER:
                            power_state = reply
                            if reply.get("state") == "Active Standby":
                                bypass = False
                            asleep = reply.get("state") != "Active"
                        elif which == WINDOWS:
                            windows = reply.get("foregroundAppInfo", [])
                        if which in (POWER, WINDOWS):
                            native = saver_policy.native_active(power_state, windows)
                            if native:
                                native_marker.touch()
                            else:
                                native_marker.unlink(missing_ok=True)
                            if which == WINDOWS:
                                activation.observe(primary_card(windows))
                            if asleep or native:
                                activation.cancel()
                                unhook()
                            else:
                                hook()
                now = time.monotonic()
                activation.expire(now)
                card = primary_card(windows)
                eligible = (card and card != APP and not bypass and not activation.token and
                            not any(v.get("appId") == APP for v in windows) and
                            not native_marker.exists() and (INSTALL / "app/main.qml").is_file())
                warm.update(now, asleep, running, eligible)
                warm.fire(now, jobs)
        finally:
            disconnect_relay()
            unhook()
            os.close(inputs_fd)
            os.close(selection_fd)


if __name__ == "__main__":
    run()
