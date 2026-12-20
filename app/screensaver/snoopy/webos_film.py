"""Play the original theatrical MOV on the LG video plane.

Use the same matte as the yard. Only the two short wipe windows and the
return pose need software pictures. Decode the exit while the movie runs.
"""

import mmap
import os
import tempfile
import threading
import time
from contextlib import closing
from dataclasses import replace
from io import BytesIO
from pathlib import Path

from PIL import Image

from . import webos_raster as raster
from . import webos_yard as yard
from .webos_plane import PlaneSession
from .renderer import YardPlayback, active_frames
from .timeline import FPS

# Keep only small cropped auxiliary patches in the look-ahead queue.
SIZE = (640, 360)


def layers(scene, start, end, stop):
    """Read authored auxiliary tracks, without ever opening the movie decoder."""
    cues = [
        c for c in scene.layers if c.kind != "movie" and c.end > start and c.start < end
    ]
    origin = min([start] + [c.start for c in cues])
    local = [replace(c, start=c.start - origin, end=c.end - origin) for c in cues]
    view = YardPlayback(scene.base, *SIZE, raster, raster.SpriteCache().read)
    try:
        with closing(active_frames(local, end - origin, view.open_layer)) as timeline:
            for index, parts in enumerate(timeline, origin):
                if stop.is_set():
                    return
                if index < start:
                    continue
                room = scene.incoming if index >= scene.yard_change else scene.yard
                house = view.centerpiece(room)
                mask = None
                patches = []
                for cue, patch in parts:
                    if patch is None:
                        continue
                    if cue.kind == "mask":
                        mask = Image.fromarray(patch).point(lambda a: 255 - a)
                    else:
                        (x, y, w, h), pixels = patch
                        img = Image.fromarray(pixels)
                        if img.size != (w, h):
                            img = img.resize((w, h), Image.Resampling.BILINEAR)
                        patches.append(
                            ((x, y), img, cue.path.stem.endswith("_Outline"))
                        )
                yield view.backdrop(room), house, mask, patches
    finally:
        view.close()


def paint(frame):
    backdrop, house, mask, patches = frame
    result = raster.yard(backdrop, house)
    for position, image, outline in patches:
        if not outline:
            result.paste(image, position, image)
    result.putalpha(mask if mask is not None else 255)
    for position, image, outline in patches:
        if outline:
            result.alpha_composite(image, position)
    return result


def run(player, scene, start):
    movie = next(c for c in scene.layers if c.kind == "movie")
    at, opened, closing_at, end = scene.ambience_wipes
    stop = threading.Event()
    frames = {}
    errors = []

    def prepare(begin, finish):
        try:
            for i, frame in enumerate(layers(scene, begin, finish, stop), begin):
                frames[i] = frame
                if i == scene.duration - 1 and not stop.is_set():
                    output = BytesIO()
                    paint(frame).convert("RGB").save(output, format="JPEG", quality=95)
                    player.latest = output.getvalue()
                    player.hold_ready = True
        except Exception as exc:  # noqa: BLE001 - forward worker failures to the playback thread
            errors.append(exc)

    # The TV resolves the original local file. No copy or conversion.
    with tempfile.TemporaryDirectory(prefix="suite-theater-", dir="/tmp") as tmp:
        folder = Path(tmp)
        (folder / "video.mov").symlink_to(movie.path.resolve())
        with (folder / "frames").open("w+b") as file:
            os.posix_fallocate(file.fileno(), 0, 4096 + 41 * yard.PLANE)
            with (
                mmap.mmap(file.fileno(), 0) as buf,
                memoryview(buf)[:36].cast("i") as ring,
            ):
                ring[2] = ring[4] = -1
                # A fully open video plane. The RGBA overlay supplies coverage.
                for i in range(25):
                    offset = 4096 + i * yard.PLANE
                    buf[offset : offset + yard.PLANE] = b"\xff" * yard.PLANE

                def upload(index):
                    if index < opened or index >= closing_at:
                        frame = frames.pop(index, None)
                        if frame is None:
                            return False
                        picture = paint(frame)
                        raw = picture.resize(
                            (1920, 1080), Image.Resampling.NEAREST
                        ).tobytes()
                        revision = index + 1
                    else:
                        raw = None
                        revision = 0
                    slot = index % 4
                    if raw is not None or ring[5 + slot]:
                        offset = 4096 + (25 + slot * 4) * yard.PLANE
                        buf[offset : offset + 4 * yard.PLANE] = raw or bytes(
                            4 * yard.PLANE
                        )
                    ring[5 + slot] = revision
                    ring[2] = index
                    return True

                worker = threading.Thread(
                    target=prepare, args=(closing_at, scene.duration), daemon=True
                )
                try:
                    if at:
                        prepare(at, opened)
                        if errors:
                            raise errors[0]
                        lead = [
                            c
                            for c in scene.layers
                            if c.kind == "sprite" and c.start < at
                        ]
                        yard.run(
                            player,
                            [replace(scene, layers=lead, duration=at, incoming=None)],
                            start,
                        )
                        player.yard_path = ""
                        player.yard_position = None
                    if player.quit.is_set() or player.expired():
                        return
                    if not upload(at):
                        raise RuntimeError("Missing theater start frame")
                    player.yard_path = str(folder)
                    last = time.monotonic()
                    clock = PlaneSession(player, start)
                    tail = None
                    shown = at - 1
                    while not player.quit.is_set() and not player.expired():
                        if errors:
                            raise errors[0]
                        now = time.monotonic()
                        # Leave time for software fallback before the UI's 8 s watchdog.
                        if now - last > (3 if clock.origin is None else 5):
                            raise RuntimeError(f"Theater stalled at {shown}")
                        if tail is None:
                            offset = clock.frame()
                            if offset is None:
                                player.quit.wait(0.005)
                                continue
                            if worker.ident is None:
                                worker.start()
                            target = min(end - 1, at + offset)
                        else:
                            target = min(
                                scene.duration - 1, end - 1 + int((now - tail) * FPS)
                            )
                        if target > shown and (target == at or upload(target)):
                            shown = target
                            last = now
                            clock.publish(shown, scene.duration)
                            if shown == end - 1 and tail is None:
                                tail = now
                            if shown == scene.duration - 1:
                                player.quit.wait(1 / FPS)
                                return
                        player.quit.wait(0.003)
                finally:
                    stop.set()
                    if worker.ident is not None:
                        worker.join()
