"""Home gestures on the dedicated LG Magic Remote. Other events pass straight through."""
import fcntl
import hashlib
import json
import sqlite3
import os
from pathlib import Path
import selectors
import socket
import struct
import time

EVENT = struct.Struct("@llHHi")
HOME = 773  # IR_KEY_HOME, XKB keycode 781 minus evdev's offset
SOURCE = "LGE M-RCU - Builtin [0]"
OUTPUT = "LGE M-RCU - Builtin [2]"
GRAB = 0x40044590
HOLD = .55
DOUBLE = .26


SETTINGS_KEYS = (139, 793)  # IR_KEY_MENU and IR_KEY_QMENU in the LG keymap
DEFAULTS = {"home": ("home", "center", "recents"), "settings": ("quick", "settings", "none")}
ACTIONS = frozenset(("none", "home", "recents", "center", "quick", "settings"))
DB = (Path.home() / ".local/share/com.myhades.tvossuite/QML/OfflineStorage/Databases" /
      (hashlib.md5(b"tvos-suite").hexdigest() + ".sqlite"))

_last_mapping = {}


def mapping(button):
    # Read only on a new gesture, so an in-progress hold keeps its original mapping.
    fallback = _last_mapping.get(button, (True, DEFAULTS[button]))
    row = None
    if DB.is_file():
        try:
            with sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.025) as connection:
                row = connection.execute("SELECT v FROM kv WHERE k='remoteButtons'").fetchone()
        except sqlite3.Error:
            return fallback
    try:
        item = json.loads(row[0]).get(button,{}) if row else {}
        result = (item.get("enabled") is not False, tuple(
            item.get(k) if item.get(k) in ACTIONS else default
            for k,default in zip(("single","long","double"),DEFAULTS[button])))
        _last_mapping[button] = result
        return result
    except (ValueError,TypeError,AttributeError):
        return fallback


class Gestures:
    def __init__(self, emit, button="home", emit_single=None):
        self.button = button
        self.actions = DEFAULTS[button]
        self.emit = emit
        self.emit_single = emit_single or emit
        self.down = self.single = None
        self.second = self.held = False

    def deadline(self):
        if self.down is not None and not self.held:
            return self.down + HOLD
        return self.single

    def advance(self, now):
        if self.down is not None and not self.held and now >= self.down + HOLD:
            self.held = True
            self.emit(self.actions[1])
        elif self.single is not None and now >= self.single:
            self.single = None
            self.emit_single(self.actions[0])

    def key(self, value, now):
        self.advance(now)
        if value == 1 and self.down is None:
            self.second = self.single is not None
            self.single = None
            self.held = False
            self.down = now
            if not self.second and any(a in ("home","recents") for a in self.actions):
                self.emit("prepare")
        elif value == 0 and self.down is not None:
            self.down = None
            if not self.held:
                if self.second:
                    self.emit(self.actions[2])
                else:
                    self.single = now + DOUBLE
            self.second = self.held = False


def device(name):
    matches = [d for d in Path("/sys/class/input").glob("event*")
               if (d / "device/name").read_text().strip() == name]
    if len(matches) != 1:
        raise RuntimeError("Dedicated Magic Remote unavailable: " + name)
    return Path("/dev/input") / matches[0].name


def bits(fd, event_type):
    cap = bytearray(256)
    fcntl.ioctl(fd, 0x81004520 + event_type, cap, True)
    return int.from_bytes(cap, "little")


def supports_remote(source, output):
    types = bits(source, 0)
    if not bits(source, 1) & (1 << HOME) or types & ~bits(output, 0):
        return False
    for kind in range(1, 32):
        if types & (1 << kind) and bits(source, kind) & ~bits(output, kind):
            return False
    axes = bits(source, 3)
    for axis in range(64):
        if axes & (1 << axis):
            cmd = 0x80184540 + axis
            if fcntl.ioctl(source, cmd, bytes(24))[4:] != fcntl.ioctl(output, cmd, bytes(24))[4:]:
                return False
    return True


def run(channel):
    # Only this factory remote is routed. Never grab a USB keyboard, IR receiver,
    # VNC device, or the sibling used for output. Closing the fd restores LG input.
    with open(device(SOURCE), "rb", buffering=0) as source, open(device(OUTPUT), "r+b", buffering=0) as output:
        if not supports_remote(source, output):
            raise RuntimeError("Remote output capabilities differ")
        fcntl.ioctl(source, GRAB, 1)
        def emit(action):
            channel.send(action.encode("ascii"))

        gestures = {
            "home": Gestures(emit, "home", lambda action: emit("home-single:" + action)),
            "settings": Gestures(emit, "settings"),
        }
        owned = {}

        with selectors.DefaultSelector() as events:
            events.register(source, selectors.EVENT_READ)
            events.register(channel, selectors.EVENT_READ)
            channel.send(b"ready")
            while True:
                deadline = min((g.deadline() for g in gestures.values() if g.deadline() is not None),default=None)
                timeout = None if deadline is None else max(0, deadline-time.monotonic())
                for key, _ in events.select(timeout):
                    if key.fileobj is channel:
                        return
                    data = source.read(EVENT.size * 64)
                    if not data or len(data) % EVENT.size:
                        raise OSError("Remote disconnected")
                    for offset in range(0, len(data), EVENT.size):
                        raw = data[offset:offset+EVENT.size]
                        _, _, kind, code, value = EVENT.unpack(raw)
                        if kind == 0 and code == 3:  # SYN_DROPPED: release the grab
                            raise OSError("Remote event overflow")
                        button = "home" if code == HOME else "settings" if code in SETTINGS_KEYS else None
                        intercepted = False
                        if kind == 1 and button:
                            g = gestures[button]
                            if value == 1 and code not in owned:
                                enabled,actions = mapping(button)
                                owned[code] = enabled or g.single is not None
                                if g.single is None: g.actions = actions
                            intercepted = owned.get(code,False)
                            if intercepted: g.key(value,time.monotonic())
                            if value == 0: owned.pop(code,None)
                        if not intercepted:
                            output.write(raw)
                            if kind == 1 and code in (114, 115) and value in (1, 2):
                                try:
                                    channel.send(b"volume-down" if code == 114 else b"volume-up", socket.MSG_DONTWAIT)
                                except BlockingIOError:
                                    pass
                for g in gestures.values(): g.advance(time.monotonic())


if __name__ == "__main__":
    import sys
    with socket.socket(fileno=int(sys.argv[1])) as control:
        run(control)
