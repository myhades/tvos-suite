"""Remote and relay volume steps, including CEC feedback for the HUD."""
import subprocess
import time

from app_frames import CACHE, call

RELAY_VOLUME = {187: "volume-down", 188: "volume-up"}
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
