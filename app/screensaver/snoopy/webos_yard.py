"""Local webOS video plane + software auxiliary layer for an idle yard."""

import ctypes as c
import logging
import mmap
import os
import struct
import subprocess
import tempfile
import threading
import time
from contextlib import closing
from dataclasses import replace
from itertools import groupby
from pathlib import Path

import numpy as np

from . import webos_plane as plane
from . import webos_media as media
from . import webos_raster as raster
from .media import configuration, hevc_layers, packet_units
from .renderer import YardPlayback, pictures
from .yard_movie import assemble

WORKER = Path(__file__).resolve().with_name("alpha64")
PLANE = 1920 * 1080


def available():
    return (
        os.access(WORKER, os.X_OK)
        and Path("/usr/lib64/ld-linux-aarch64.so.1").exists()
        and os.access(plane.DISPLAY, os.R_OK)
        and WORKER.with_name("Yard").joinpath("libmatte.so").is_file()
    )


def alpha_groups(paths):
    pending = []
    for path, group in groupby(paths):
        repeats = sum(1 for _ in group)
        if repeats > 1 and "_BP" in path.stem and 0 < media.clip_info(path)[0] <= 64:
            if pending:
                yield 1, pending
                pending = []
            yield repeats, [path]
        else:
            pending.extend([path] * repeats)
    if pending:
        yield 1, pending


def feed_alpha(pipe, paths, stop):
    with pipe:
        for repeats, group in alpha_groups(paths):
            pipe.write(struct.pack("<I", repeats))
            for path in group:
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
                            prefix
                            + hevc_layers(packet_units(c.string_at(ptr, n), size))[1]
                        )
                        prefix = b""
                        if not payload:
                            raise ValueError("Missing alpha sample")
                        pipe.write(struct.pack("<I", len(payload)))
                        pipe.write(payload)
            pipe.write(bytes(4))
        pipe.write(bytes(4))


def update_patch(image, slot, previous, ring):
    """Update only the dirty rectangle of the mapped yard, including its old extent."""
    offset = 4096 + (25 + 4 * slot) * PLANE
    target = np.ndarray((1080, 1920, 4), dtype=np.uint8, buffer=ring.obj, offset=offset)
    current = [rect for rect, _, _ in image.patches]
    current.extend(rect for rect, _ in image.foreground)
    if previous is None:
        previous = [(0, 0, 1920, 1080)]
    regions = previous + current
    if not regions:
        return current
    left = max(0, min(r[0] for r in regions))
    top = max(0, min(r[1] for r in regions))
    right = min(1920, max(x + w for x, y, w, h in regions))
    bottom = min(1080, max(y + h for x, y, w, h in regions))
    if left >= right or top >= bottom:
        return current
    pixels = image.background.crop((left, top, right, bottom))
    for (x, y, w, h), patch, opaque in image.patches:
        raster.draw(pixels, (x - left, y - top, w, h), patch, opaque)
    pixels.putalpha(0)
    for (x, y, w, h), raw in image.foreground:
        x, y = x - left, y - top
        patch = raster.Image.fromarray(raw)
        if patch.size != (w, h):
            patch = patch.resize((w, h), raster.Image.Resampling.BILINEAR)
        alpha = patch.getchannel("A")
        channel = pixels.getchannel("A")
        pixels.paste(patch, (x, y), alpha)
        channel.paste(255, (x, y, x + w, y + h), alpha)
        pixels.putalpha(channel)
    target[top:bottom, left:right] = np.asarray(pixels)
    return current


def scenery(scenes, ring, stop):
    # RGB is the composited yard, A records only foreground visitor coverage.
    # A 36-frame, 12 Hz centerpiece is about 50 MiB after cropping. Decode it
    # once instead of competing with the 24 Hz auxiliary stream on every loop.
    cache = raster.SpriteCache(limit=64 << 20, clip_limit=52 << 20)
    view = YardPlayback(scenes[0].base, 1920, 1080, raster, cache.read)
    index = 0
    regions = [None] * 4
    previous = None
    slot = -1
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
                    still = (
                        picture.patches[0][1]
                        if not picture.foreground and len(picture.patches) == 1
                        else None
                    )
                    # Hold the last complete background when its decoder is late.
                    # Reserve CPU for the foreground matte as its buffer drains.
                    late = index < ring[1] - 1 or (ring[0] - ring[1] < 12 and index % 4)
                    if slot < 0 or (
                        not late and (still is None or still is not previous)
                    ):
                        slot = (slot + 1) % 4
                        regions[slot] = update_patch(picture, slot, regions[slot], ring)
                        ring[5 + slot] = index + 1
                        previous = still
                    ring[9 + index % 4] = slot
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
                memoryview(buf)[:52].cast("i") as ring,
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
    clock = plane.PlaneSession(player, start)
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
        n = clock.frame()
        if n is not None:
            if index < n < count:
                index = n
                last = now
                if n > 24 and n - ring[4] > 6:
                    raise RuntimeError(
                        f"Overlay lag at {n}, alpha={ring[0]}, yard={ring[3]}, uploaded={ring[4]}"
                    )
                ring[1] = n
                if still and n >= 12 and not player.hold_ready:
                    player.latest = still
                    player.hold_ready = True
                clock.publish(n, count)
            target = min(
                count - 1, index + int(index >= 2 and now - last >= 1 / 24 - 0.016)
            )
            # A late alpha frame must still be published. Waiting for the
            # *next* frame when the queue is empty can starve the overlay.
            target = min(target, ring[0] - 1)
            if ring[2] < target:
                ring[2] = target
            if index == count - 1:
                player.quit.wait(1 / 24)
                return
        player.quit.wait(0.002)
