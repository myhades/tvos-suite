"""Shared LG display clock, video window and exit capture for hardware playback."""
import json
import logging
import os
from pathlib import Path
import re
import subprocess
import tempfile
import threading
from contextlib import contextmanager

from .timeline import FPS

DISPLAY = Path("/proc/lxvo/vdisp/vdisp")
PTS = re.compile(r"^\s*prev\.pts\s*:\s*(\d+)", re.MULTILINE)


class PlaneSession:
    """A new clock origin for each decoder run, even within a single scene."""

    def __init__(self, player, start):
        self.player = player
        self.start = start
        self.origin = None

    def frame(self):
        raw = DISPLAY.read_text()
        match = PTS.search(raw)
        if not match or "PORT0" not in raw or "HEVC" not in raw:
            return None
        pts = int(match[1])
        if self.origin is None:
            self.player.video_context = expose_video()
            self.origin = pts
        return round((pts - self.origin) * FPS / 90000)

    def publish(self, index, count):
        player = self.player
        player.yard_position = self.start + index
        if index >= count - 3 and player.hold_ready:
            player.holding = True
        player.video_ready.set()


def _request(uri, **params):
    # luna-send exits on stdin EOF on webOS.
    rd, wr = os.pipe()
    try:
        result = subprocess.run(
            ["luna-send", "-w", "800", "-n", "1",
             "luna://" + uri, json.dumps(params)],
            stdin=rd, capture_output=True, timeout=1, check=True,
        )
    finally:
        os.close(rd)
        os.close(wr)
    reply = json.loads(result.stdout)
    if not reply.get("returnValue"):
        raise RuntimeError("Cannot configure the video plane")
    return reply

def exit_frame(player):
    """The Qt transition texture cannot sample a hardware underlay."""
    context = player.video_context
    if not context or player.quit.is_set():
        return None

    def owns_plane():
        active = [v for v in _request("com.webos.service.videooutput/getStatus")["video"]
                  if v.get("connected")]
        return (len(active) == 1 and active[0].get("context") == context
                and active[0].get("appId") == "com.myhades.tvossuite"
                and active[0].get("sink") == "MAIN" and active[0].get("fullScreen")
                and player.video_context == context and not player.quit.is_set())

    try:
        if owns_plane():
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="suite-exit-") as folder:
                path = Path(folder) / "frame.jpg"
                _request("com.webos.service.capture/executeOneShot", method="display",
                         path=str(path), format="jpeg", width=1280, height=720)
                if owns_plane():
                    return path.read_bytes()
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError):
        logging.debug("No exit frame available", exc_info=True)
    return None


def expose_video():
    """Qt can start decoding before the hidden preview has a display rect."""
    for video in _request("com.webos.service.videooutput/getStatus")["video"]:
        if (video.get("appId") == "com.myhades.tvossuite"
                and video.get("connectedSource") == "VDEC" and video.get("connected")
                and video.get("sink") == "MAIN" and video.get("context")):
            if not video["fullScreen"] or not video["displayOutput"]["width"]:
                _request("com.webos.service.videooutput/display/setDisplayWindow", context=video["context"], fullScreen=True)
            return video["context"]
    raise RuntimeError("No matching launcher video plane")


@contextmanager
def watch_window(player):
    """webOS may clear the exported rect again at a decoder format change."""
    with subprocess.Popen(
        ["luna-send", "-i", "luna://com.webos.service.videooutput/getStatus",
         '{"subscribe":true}'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
    ) as bus:
        def monitor():
            for line in bus.stdout:
                if player.quit.is_set():
                    break
                try:
                    for video in json.loads(line).get("video", []):
                        if (video.get("context") == player.video_context
                                and player.video_context and video.get("connected")
                                and not video["displayOutput"]["width"]):
                            # Recheck ownership before touching the current window.
                            expose_video()
                except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
                    logging.debug("Video plane changed during playback", exc_info=True)

        thread = threading.Thread(target=monitor, daemon=True)
        thread.start()
        try:
            yield
        finally:
            player.video_context = None
            bus.terminate()
            thread.join()
