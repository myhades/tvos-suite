"""Shared LG display clock, video window and exit capture for hardware playback."""
import json
import logging
import os
from pathlib import Path
import re
import subprocess
import tempfile
import threading
import time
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
        self.first_index = None
        self.mapped = False
        self.deadline = None
        self.retry_at = 0

    def frame(self):
        if self.mapped and not self.player.video_context:
            raise RuntimeError("Launcher lost the main video plane")
        # PORT0 is global. A paused app may still own it while Qt loads
        # the new movie. Only sample its clock after our surface is mapped.
        if self.player.overlay and not self.mapped:
            now = time.monotonic()
            if self.deadline is None:
                self.deadline = now + 1.5
            if now < self.retry_at:
                return None
            context = expose_video(require_visible=True)
            if not context:
                if now >= self.deadline:
                    raise RuntimeError("Launcher video plane did not become visible")
                self.retry_at = now + .12
                return None
            self.player.video_context = context
            self.mapped = True
        raw = DISPLAY.read_text()
        match = PTS.search(raw)
        if not match or "PORT0" not in raw or "HEVC" not in raw:
            return None
        pts = int(match[1])
        if self.origin is None:
            if not self.mapped:
                self.player.video_context = expose_video()
            self.origin = pts
        return round((pts - self.origin) * FPS / 90000)

    def publish(self, index, count):
        player = self.player
        if self.first_index is None:
            self.first_index = index
        player.plane_moving = index > self.first_index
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

    return _capture_frame(context, lambda: player.video_context == context and not player.quit.is_set(), 1280)


def _own_context():
    active = [v for v in _request("com.webos.service.videooutput/getStatus")["video"] if v.get("connected")]
    if len(active) != 1:
        return None
    plane = active[0]
    if (plane.get("appId") == "io.github.myhades.tvossuite" and plane.get("sink") == "MAIN"
            and plane.get("fullScreen")):
        return plane.get("context")


def aerial_exit_frame():
    return _capture_frame(None, lambda: True, 320)


def _capture_frame(context, current, width):
    try:
        before = _own_context()
        if before and (context is None or before == context) and current():
            with tempfile.TemporaryDirectory(dir="/tmp", prefix="suite-exit-") as folder:
                path = Path(folder) / "frame.jpg"
                _request("com.webos.service.capture/executeOneShot", method="display",
                         path=str(path), format="jpeg", width=width, height=width * 9 // 16)
                if current() and _own_context() == before:
                    return path.read_bytes()
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError):
        logging.debug("No exit frame available", exc_info=True)
    return None


def expose_video(require_visible=False):
    """Qt can start decoding before the hidden preview has a display rect."""
    for video in _request("com.webos.service.videooutput/getStatus")["video"]:
        if (video.get("appId") == "io.github.myhades.tvossuite"
                and video.get("connectedSource") == "VDEC" and video.get("connected")
                and video.get("sink") == "MAIN" and video.get("context")):
            rect = video.get("displayOutput") or {}
            if not video.get("fullScreen") or not rect.get("width") or not rect.get("height", 1):
                _request("com.webos.service.videooutput/display/setDisplayWindow", context=video["context"], fullScreen=True)
                if require_visible:
                    # The command being accepted doesn't confirm a visible rect.
                    return None
            return video["context"]
    if require_visible:
        return None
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
                        if (player.overlay and player.video_context and video.get("connected")
                                and video.get("sink") == "MAIN" and video.get("appId")
                                and video["appId"] != "io.github.myhades.tvossuite"):
                            player.video_context = None
                            player.plane_moving = False
                            break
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
            player.plane_moving = False
            bus.terminate()
            thread.join()
