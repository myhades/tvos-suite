"""Local webOS video plane + software auxiliary layer for an idle yard."""

import ctypes as c
import logging
import mmap
import os
import re
import struct
import subprocess
import tempfile
import threading
import time
from contextlib import closing
from dataclasses import replace
from pathlib import Path

from . import webos_media as media
from . import webos_raster as raster
from .media import configuration, hevc_layers, packet_units
from .snoopy_renderer import YardPlayback, pictures
from .yard_movie import assemble

WORKER = Path(__file__).resolve().with_name("alpha64")
DISPLAY = Path("/proc/lxvo/vdisp/vdisp")
PLANE = 1920 * 1080
PTS = re.compile(r"^\s*prev\.pts\s*:\s*(\d+)", re.MULTILINE)


def available():
    return (
        os.access(WORKER, os.X_OK)
        and Path("/usr/lib64/ld-linux-aarch64.so.1").exists()
        and os.access(DISPLAY, os.R_OK)
        and WORKER.with_name("Yard").joinpath("libmatte.so").is_file()
    )


def feed_alpha(pipe, paths, stop):
    with pipe:
        for path in paths:
            with media.opened(path) as (lib, source):
                data = c.c_void_p()
                length = lib.snoopy_config(source, c.byref(data))
                if length <= 0:
                    raise ValueError("Missing video configuration")
                size, headers = configuration(c.string_at(data, length))
                prefix = headers[1]
                for ptr, n in media.packets(lib, source):
                    if stop.is_set():
                        return
                    payload = (
                        prefix + hevc_layers(packet_units(c.string_at(ptr, n), size))[1]
                    )
                    prefix = b""
                    if not payload:
                        raise ValueError("Missing alpha sample")
                    pipe.write(struct.pack("<I", len(payload)))
                    pipe.write(payload)
        pipe.write(bytes(4))


def scenery(scenes, ring, stop):
    # RGB is the composited yard, A records only foreground visitor coverage.
    view = YardPlayback(scenes[0].base, 1920, 1080, raster, raster.SpriteCache().read)
    index = 0
    cached = [None] * 4
    previous = None
    revision = 0
    try:
        for scene in scenes:
            with closing(
                pictures(replace(scene, layers=[]), view, separate_foreground=True)
            ) as stream:
                for picture in stream:
                    while index >= ring[1] + 3:
                        if stop.wait(0.005):
                            return
                    if stop.is_set():
                        return
                    # A still centerpiece reuses its exact decoded patch. Avoid
                    # copying an 8 MiB background on every frame of a hold.
                    slot = index % 4
                    if (
                        not picture.foreground
                        and len(picture.patches) == 1
                        and cached[slot] is picture.patches[0][1]
                    ):
                        index += 1
                        ring[3] = index
                        continue
                    cached[slot] = (
                        picture.patches[0][1]
                        if not picture.foreground and len(picture.patches) == 1
                        else None
                    )
                    if cached[slot] is None or cached[slot] is not previous:
                        revision = index + 1
                    previous = cached[slot]
                    ring[5 + slot] = revision
                    image = picture.background.copy()
                    for rect, pixels, opaque in picture.patches:
                        raster.draw(image, rect, pixels, opaque)
                    image.putalpha(0)
                    for rect, pixels in picture.foreground:
                        x, y, w, h = rect
                        patch = raster.Image.fromarray(pixels)
                        if patch.size != (w, h):
                            patch = patch.resize(
                                (w, h), raster.Image.Resampling.BILINEAR
                            )
                        channel = image.getchannel("A")
                        image.paste(patch, (x, y), patch.getchannel("A"))
                        channel.paste(255, (x, y, x + w, y + h), patch.getchannel("A"))
                        image.putalpha(channel)
                    offset = 4096 + (25 + 4 * slot) * PLANE
                    ring.obj[offset : offset + 4 * PLANE] = image.tobytes()
                    index += 1
                    ring[3] = index
    finally:
        view.close()


def handoff(scene):
    # Hold the last resting pose over the player reconfiguration between
    # visits. Decode only that pose, never copy or save the active video plane.
    cue = scene.layers[-1]
    if not cue.path.stem.startswith(("101_BP", "102_BP", "103_BP", "104_BP")):
        return
    view = YardPlayback(scene.base, 1280, 720, raster, raster.SpriteCache().read)
    try:
        pose = replace(
            scene, visitors=None, duration=1, layers=[replace(cue, start=0, end=1)]
        )
        with closing(pictures(pose, view)) as stream:
            jpeg = raster.encoded(next(stream), 1280, 720)
        return jpeg
    except Exception:
        logging.getLogger(__name__).warning("No resting frame available", exc_info=True)
    finally:
        view.close()


def run(player, scenes, start):
    paths = [cue.path for scene in scenes for cue in scene.layers]
    count = sum(scene.duration for scene in scenes)
    with tempfile.TemporaryDirectory(prefix="suite-yard-", dir="/tmp") as tmp:
        folder = Path(tmp)
        with (folder / "video.mov").open("wb") as file:
            if assemble(paths, file) < count:
                raise ValueError("Short yard video")
        with (folder / "frames").open("w+b") as file:
            os.posix_fallocate(file.fileno(), 0, 4096 + 41 * PLANE)
            # Shared header: decoded, consumed, requested, yard-ready, uploaded.
            with (
                mmap.mmap(file.fileno(), 0) as buf,
                memoryview(buf)[:36].cast("i") as ring,
            ):
                ring[2] = ring[4] = -1
                with subprocess.Popen(
                    [WORKER], cwd=folder, stdin=subprocess.PIPE
                ) as worker:
                    stop = threading.Event()
                    tasks = []

                    def produce(fn, *args):
                        try:
                            fn(*args, stop)
                        except Exception:
                            if not stop.is_set():
                                logging.getLogger(__name__).exception(
                                    "Yard producer stopped"
                                )
                                stop.set()

                    try:
                        for args in [
                            (feed_alpha, worker.stdin, paths),
                            (scenery, scenes, ring),
                        ]:
                            task = threading.Thread(
                                target=produce, args=args, daemon=True
                            )
                            task.start()
                            tasks.append(task)
                        still = handoff(scenes[-1])
                        present(player, folder, ring, count, start, stop, worker, still)
                    finally:
                        stop.set()
                        if worker.poll() is None:
                            worker.kill()
                        for task in tasks:
                            task.join()


def present(player, folder, ring, count, start, stop, worker, still):
    last = time.monotonic()
    first = None
    index = -1
    while not player.quit.is_set() and not player.expired():
        now = time.monotonic()
        if stop.is_set() or worker.poll() not in (0, None) or now - last > 7:
            raise RuntimeError(
                f"Yard playback stalled at {index}, decoded {ring[0]}/{ring[3]}"
            )
        if not player.yard_path:
            if (
                ring[0] < min(count, 24)
                or ring[3] < min(count, 3)
                or player.playhead < start - 1
            ):
                player.quit.wait(0.01)
                continue
            ring[2] = 0
            player.yard_path = str(folder)
            last = now
        raw = DISPLAY.read_text()
        match = PTS.search(raw)
        if match and "PORT0" in raw and "HEVC" in raw:
            pts = int(match[1])
            if first is None:
                first = pts
            n = round((pts - first) / 3750)
            if index < n < count:
                index = n
                last = now
                if n > 24 and n - ring[4] > 6:
                    raise RuntimeError("Qt overlay is no longer following the video")
                ring[1] = n
                if still and n >= 12 and not player.hold_ready:
                    player.latest = still
                    player.hold_ready = True
                if n >= count - 3 and player.hold_ready:
                    player.holding = True
                player.yard_position = start + n
                player.video_ready.set()
            target = min(
                count - 1, index + int(index >= 2 and now - last >= 1 / 24 - 0.016)
            )
            if target > ring[2] and target < min(ring[0], ring[3]):
                ring[2] = target
            if index == count - 1:
                player.quit.wait(1 / 24)
                return
        player.quit.wait(0.002)
