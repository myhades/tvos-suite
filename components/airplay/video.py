"""Temporary lip-sync for a single LG C5 Starfish video output.

Only touch the live output timing control, never decoder buffers or the
global scaler defaults. The driver owns the offset for the life of the VO.
"""
import ctypes
import os
from pathlib import Path
import platform
import stat

VO = Path("/proc/lxvo")
SET_DISPLAY_OFFSET = 0x7612  # LG liblxv lxvo_set_display_offset, milliseconds


def read_output():
    outputs = [p for p in VO.iterdir() if p.name[:1].isdigit() and not p.is_symlink()]
    if len(outputs) != 1:
        return None
    path = outputs[0]
    info = dict(line.split("=", 1) for line in (path / "status").read_text().splitlines() if "=" in line)
    return path.name, info


KODI = "org.xbmc.kodi"
KODI_VO = "/var/palm/jail/org.xbmc.kodi/dev/vo"
APP_OUTPUTS = {
    KODI: ("kodi-webos", KODI_VO),
    "netflix": ("netflix", "/var/palm/jail/netflix/dev/vo"),
}


def is_vo(path, app_id):
    allowed = ("/dev/vo", APP_OUTPUTS[app_id][1]) if app_id in APP_OUTPUTS else ("/dev/vo",)
    if os.readlink(path) not in allowed:
        return False
    device = os.stat(path)
    return stat.S_ISCHR(device.st_mode) and device.st_rdev == os.stat("/dev/vo").st_rdev


def owner(app_id):
    # The control belongs to the existing playback instance. Opening /dev/vo
    # directly would create a new, unrelated presentation queue.
    result = []
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            name = (proc / "comm").read_text().strip()
            if app_id in APP_OUTPUTS:
                if name != APP_OUTPUTS[app_id][0]:
                    continue
            elif not name.startswith("starfish-media"):
                continue
            for entry in (proc / "fd").iterdir():
                if is_vo(entry, app_id):
                    result.append((int(proc.name), int(entry.name)))
        except (FileNotFoundError, PermissionError, ProcessLookupError):
            continue
    return result[0] if len(result) == 1 else None


def write_offset(identity, old, target):
    if platform.machine() not in ("armv7l", "armv8l", "aarch64"):
        return False
    import fcntl
    pid, number = identity[1]
    libc = ctypes.CDLL(None, use_errno=True)
    # pidfd_open and pidfd_getfd on ARM. Release both immediately so playback
    # teardown never waits on the sender.
    handle = libc.syscall(434, pid, 0)
    if handle < 0:
        return False
    try:
        fd = libc.syscall(438, handle, number, 0)
    finally:
        os.close(handle)
    if fd < 0:
        return False
    try:
        if not is_vo(f"/proc/self/fd/{fd}", identity[2]):
            return False
        state = read_output()
        if not state or state[0] != identity[0] or int(state[1]["display_offset"]) != old:
            return False
        fcntl.ioctl(fd, SET_DISPLAY_OFFSET, target)
        return True
    finally:
        os.close(fd)


class VideoSync:
    def __init__(self, call, journal=None):
        self.journal = journal
        self.call = call
        self.identity = self.original = self.applied = None
        self.blocked = None
        self.resets = 0
        self.extra_ms = 0

    def apply(self, extra):
        try:
            self._apply(max(0, min(300, extra)))
            if self.journal and not self.identity:
                self.journal.set("video")
        except (OSError, KeyError, ValueError, TypeError):
            # A sink may disappear between any two reads. Audio stays usable.
            return

    def _apply(self, extra):
        if not extra and self.identity is None:
            self.blocked = None
            return
        state = read_output()
        if not state:
            if self.identity and not (VO / self.identity[0]).exists():
                self.identity = None
                self.extra_ms = 0
            return
        node, info = state
        if self.identity and self.identity[0] != node:
            self.identity = None
            self.extra_ms = 0
        if self.blocked == node:
            return
        now = int(info["display_offset"])
        if self.identity and now != self.applied:
            # ARC renegotiation may reset the player to its initial offset.
            # Do not fight a different value or a player that keeps resetting.
            if now != self.original or self.resets >= 3 or not extra:
                self.blocked = node if extra else None
                self.identity = None
                self.extra_ms = 0
                return
            self.resets += 1
        if extra:
            if int(info["frames_matched"]) < 2 or int(info["speed"]) != 65536:
                return
            status = self.call("com.webos.service.videooutput/getStatus")
            if "video" not in status:
                return
            active = [v for v in status["video"] if v.get("connected")]
            if len(active) != 1 or active[0].get("sink") != "MAIN" or active[0].get("connectedSource") != "VDEC":
                extra = 0
            elif (active[0].get("width"), active[0].get("height")) != (
                    int(info["container_width"]), int(info["container_height"])):
                return
        if not self.identity:
            if not extra or not 0 <= now <= 2000:
                return
            app_id = active[0].get("appId")
            device = owner(app_id)
            if not device:
                return
            self.resets = 0
            identity = (node, device, app_id)
            original = now
        else:
            identity, original = self.identity, self.original
        target = original + extra
        if self.journal and extra and target != now:
            self.journal.set("video", identity=identity, original=original, applied=target)
        if target != now and not write_offset(identity, now, target):
            return
        self.identity = identity if extra else None
        self.original, self.applied = original, target
        self.extra_ms = extra
