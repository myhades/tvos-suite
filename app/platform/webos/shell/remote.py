"""Optional button overrides on the dedicated LG Magic Remote."""
import fcntl
from contextlib import closing
import hashlib
import json
import sqlite3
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
DB = (Path.home() / ".local/share/io.github.myhades.tvossuite/QML/OfflineStorage/Databases" /
      (hashlib.md5(b"tvos-suite").hexdigest() + ".sqlite"))

_last_mapping = {}
VOLUME_KEYS = {114: b"volume-down", 115: b"volume-up"}
FRAME_DIR = Path("/tmp/tvos-suite-app-frames")


# C5 Magic Remote driver: ABS_X/Y, REL_WHEEL and custom cursor events.
# Keep CURSOR_OFF (1199) and the wheel's ordinary Enter key intact.
CURSOR_ON, SHAKE, BTN_LEFT, ENTER = 1198, 1225, 272, 28


class PointerFilter:
    def __init__(self):
        self.refresh_at = 0
        self.disabled = False
        self.enter = False

    def filter(self, kind, code, value, now):
        if not ((kind == 1 and code in (CURSOR_ON, SHAKE, BTN_LEFT))
                or (kind == 3 and code in (0, 1)) or (kind == 2 and code == 8)):
            return code
        if now >= self.refresh_at:
            self.refresh_at = now + .35
            try:
                with closing(sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.005)) as db:
                    row = db.execute("SELECT v FROM kv WHERE k='prefs'").fetchone()
                self.disabled = bool(row and json.loads(row[0]).get("disablePointer") is True)
            except (OSError, sqlite3.Error, ValueError, TypeError, AttributeError):
                self.disabled = False
        if kind == 1 and code == BTN_LEFT:
            # When LG thinks its cursor is visible, OK may arrive as a click.
            if value == 1:
                self.enter = self.disabled
            mapped = ENTER if self.enter else code
            if value == 0:
                self.enter = False
            return mapped
        return None if self.disabled else code


def replace_volume():
    # Fail open to LG when the launcher or its audio service isn't available.
    try:
        failed = FRAME_DIR / "volume-failed"
        if failed.exists() and time.time() - failed.stat().st_mtime < 30:
            return False
        if not json.loads((FRAME_DIR / "running.json").read_text()).get("launcher"):
            return False
        with closing(sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.025)) as connection:
            row = connection.execute("SELECT v FROM kv WHERE k='prefs'").fetchone()
        return not row or json.loads(row[0]).get("replaceVolumeSlider") is not False
    except (OSError, sqlite3.Error, ValueError, TypeError, KeyError, AttributeError):
        return False


def mapping(button):
    # Read only on a new gesture, so an in-progress hold keeps its original mapping.
    fallback = _last_mapping.get(button, (False, DEFAULTS[button]))
    row = None
    if DB.is_file():
        try:
            with closing(sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.025)) as connection:
                row = connection.execute("SELECT v FROM kv WHERE k='remoteButtons'").fetchone()
        except sqlite3.Error:
            return fallback
    try:
        item = json.loads(row[0]).get(button,{}) if row else {}
        result = (item.get("enabled") is True, tuple(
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
    matches = []
    for d in Path("/sys/class/input").glob("event*"):
        try:
            if (d / "device/name").read_text().strip() == name:
                matches.append(d)
        except OSError:  # unrelated input device disappeared during enumeration
            continue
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


BACK = 412  # LG IR_KEY_BACK: XKB 420 minus 8


NOTICE_KEYS = {HOME: "home", BACK: "back", 103: "up", 108: "down", 105: "left",
               106: "right", 28: "ok", 352: "ok"}


def notice_key(code, directory=Path("/tmp/tvos-suite-app-frames"), *, probe=False):
    marker = directory / "notice-active"
    try:
        if not 0 <= time.time() - marker.stat().st_mtime < 2:
            return False
        token, _, mode = marker.read_text(encoding="ascii").partition(":")
        if code != BACK and mode != "full" and not (code == HOME and mode in ("door", "sleep")):
            return False
        if not 1 <= len(token) <= 32 or any(ch not in "0123456789abcdef" for ch in token):
            return False
        if probe:
            return True
        # Leave the heartbeat intact so a second Back can dismiss after collapse.
        name = f"{token}.{time.time_ns()}.{NOTICE_KEYS[code]}.notice-key"
        (directory / "commands" / name).touch()
        return True
    except (OSError, UnicodeError):
        return False


def run(channel):
    # Only this factory remote is routed. Never grab a USB keyboard, IR receiver,
    # VNC device, or the sibling used for output. Closing the fd restores LG input.
    with open(device(SOURCE), "rb", buffering=0) as source, open(device(OUTPUT), "r+b", buffering=0) as output:
        if not supports_remote(source, output):
            raise RuntimeError("Remote output capabilities differ")
        fcntl.ioctl(source, GRAB, 1)
        def emit(action):
            channel.send(action.encode("ascii"))

        def home_single(action):
            if not notice_key(HOME):
                emit("home-single:" + action)

        gestures = {
            "home": Gestures(emit, "home", home_single),
            "settings": Gestures(emit, "settings"),
        }
        pointer = PointerFilter()
        owned = {}
        notice_owned = set()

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
                        sec, usec, kind, code, value = EVENT.unpack(raw)
                        mapped = pointer.filter(kind, code, value, time.monotonic())
                        if mapped is None:
                            continue
                        if mapped != code:
                            code = mapped
                            raw = EVENT.pack(sec, usec, kind, code, value)
                        if kind == 0 and code == 3:  # SYN_DROPPED: release the grab
                            raise OSError("Remote event overflow")
                        button = "home" if code == HOME else "settings" if code in SETTINGS_KEYS else None
                        intercepted = False
                        if kind == 1 and value == 1 and code != HOME and code in NOTICE_KEYS and notice_key(code):
                            notice_owned.add(code)
                        if kind == 1 and code in notice_owned:
                            intercepted = True
                            if value == 0:
                                notice_owned.discard(code)
                        elif kind == 1 and code in VOLUME_KEYS:
                            if value == 1:
                                owned[code] = replace_volume()
                            intercepted = owned.get(code, False)
                            if intercepted and value in (1, 2):
                                try:
                                    channel.send(VOLUME_KEYS[code], socket.MSG_DONTWAIT)
                                except BlockingIOError:
                                    if value == 1:
                                        intercepted = owned[code] = False
                            if value == 0:
                                owned.pop(code, None)
                        elif kind == 1 and button:
                            g = gestures[button]
                            if value == 1 and code not in owned:
                                enabled,actions = mapping(button)
                                owned[code] = enabled or g.single is not None or (code == HOME and notice_key(code, probe=True))
                                if g.single is None: g.actions = actions
                            intercepted = owned.get(code,False)
                            if intercepted: g.key(value,time.monotonic())
                            if value == 0: owned.pop(code,None)
                        if not intercepted:
                            output.write(raw)
                for g in gestures.values(): g.advance(time.monotonic())


if __name__ == "__main__":
    import sys
    with socket.socket(fileno=int(sys.argv[1])) as control:
        run(control)
