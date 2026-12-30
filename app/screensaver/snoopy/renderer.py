"""Decode and composite only the layers and sound cues active at the playhead."""
from collections import deque
from contextlib import closing
from itertools import chain, cycle, islice, repeat
from math import ceil

import numpy as np

from .media import backend
from .timeline import FPS

RATE = 48000
SAMPLES = RATE // FPS
AMBIENCE_SWITCH_FRAMES = FPS // 2
SAMPLE_PHASE = np.arange(SAMPLES, dtype=np.float32)[:, None] / SAMPLES


def audio_frames(path):
    return backend.audio_frames(path, RATE, SAMPLES)


class Picture:
    def __init__(self, layers, background, raster):
        self.background = background
        self.raster = raster
        self.patches = []
        mask = next((pixels for kind, pixels in layers if kind == "mask"), None)
        for kind, patch in layers:
            if kind == "mask" or patch is None:
                continue
            rect, pixels = patch
            if kind == "movie":
                if mask is None:
                    self.background = None
                    self.patches.clear()
                else:
                    pixels[:, :, 3] = mask
            self.patches.append((rect, pixels, kind == "movie" and mask is None))

    def paint(self, painter):
        if self.background is not None:
            self.raster.background(painter, self.background)
        for rect, pixels, opaque in self.patches:
            self.raster.draw(painter, rect, pixels, opaque)


def active_frames(cues, duration, opener, expired=None):
    active = {}
    exhausted = set()
    eof = object()
    try:
        for index in range(duration):
            samples = []
            for cue in cues:
                if cue in exhausted or not cue.start <= index <= cue.end:
                    continue
                if index == cue.end or (expired and expired(cue.end)):
                    if cue in active:
                        active.pop(cue).close()
                    exhausted.add(cue)
                    continue
                if cue not in active:
                    active[cue] = opener(cue)
                frame = next(active[cue], eof)
                if frame is eof:
                    if cue.kind != "audio":
                        raise ValueError(f"{cue.path.name} ended before frame {index-cue.start}")
                    exhausted.add(cue)
                else:
                    samples.append((cue, frame))
            yield samples
    finally:
        for decoder in active.values():
            decoder.close()


def centerpiece_frames(path, width, height, read_video):
    count, rate = backend.clip_info(path)
    rate = rate or FPS

    def translated(patch):
        if patch is not None:
            (x, y, w, h), pixels = patch
            return (x + width//4, y + height-height*2//3, w, h), pixels
        return None

    if count == 1:
        with closing(read_video(path, "sprite", width//2, height*2//3)) as stream:
            still = translated(next(stream))
        yield from repeat(still)
        return

    while True:
        with closing(read_video(path, "sprite", width//2, height*2//3)) as stream:
            for index, patch in enumerate(stream):
                repeats = ceil((index+1)*FPS/rate) - ceil(index*FPS/rate)
                yield from repeat(translated(patch), repeats)


class ScheduledFrames:
    """Advance an independent cue track across successive character clips."""
    def __init__(self, opener):
        self.opener = opener
        self.cues = None
        self.stream = None

    def use(self, cues):
        if cues is self.cues:
            return
        self.close()
        self.cues = cues
        if cues:
            self.stream = active_frames(cues, max(cue.end for cue in cues), self.opener)

    def read(self):
        return next(self.stream, ()) if self.stream is not None else ()

    def close(self):
        if self.stream is not None:
            self.stream.close()
            self.stream = None


class YardPlayback:
    def __init__(self, base, width, height, raster, read_video=backend.video_frames):
        self.base = base
        self.raster = raster
        self.read_video = read_video
        self.width, self.height = width, height
        self.backdrops = {}
        self.centerpieces = {}
        self.visitors = ScheduledFrames(self.open_layer)

    def open_layer(self, cue):
        return self.read_video(cue.path, cue.kind, self.width, self.height)

    def select(self, *yards):
        palettes = {yard.palette for yard in yards}
        for old in self.backdrops.keys() - palettes:
            del self.backdrops[old]
        for old in self.centerpieces.keys() - {yard.centerpiece for yard in yards}:
            self.centerpieces.pop(old).close()

    def backdrop(self, yard):
        if yard.palette not in self.backdrops:
            self.backdrops[yard.palette] = self.raster.backdrop(self.base, self.width, self.height, yard.palette)
        return self.backdrops[yard.palette]

    def centerpiece(self, yard):
        if yard.centerpiece not in self.centerpieces:
            path = self.base/(yard.centerpiece+".mov")
            if not path.is_file():
                path = self.base/"101_IS004.mov"
            self.centerpieces[yard.centerpiece] = centerpiece_frames(path, self.width, self.height, self.read_video)
        return next(self.centerpieces[yard.centerpiece])

    def close(self):
        self.visitors.close()
        self.select()


def pictures(scene, view, expired=None, *, separate_foreground=False):
    view.visitors.use(scene.visitors.layers if scene.visitors else None)
    yards = (scene.yard, scene.incoming) if scene.incoming else (scene.yard,)
    view.select(*yards)
    with closing(active_frames(scene.layers, scene.duration, view.open_layer, expired)) as timeline:
        for index, layers in enumerate(timeline):
            yard = scene.incoming if scene.incoming and index >= scene.yard_change and not scene.yard_dissolve else scene.yard
            if scene.incoming and index == scene.yard_change and not scene.yard_dissolve:
                view.select(yard)
            visitors = [(cue.kind, patch) for cue, patch in view.visitors.read()]
            parts = [part for part in visitors if part[0] == "backgroundVisitor"]
            background = view.backdrop(yard)
            house = view.centerpiece(yard)
            if scene.yard_dissolve:
                target = scene.incoming
                target_house = house if target.centerpiece == yard.centerpiece else view.centerpiece(target)
                first = view.raster.yard(background, house)
                second = view.raster.yard(view.backdrop(target), target_house)
                p = index/max(1,scene.duration-1)
                background = view.raster.blend(first, second, p*p*(3-2*p))
            else:
                parts.append(("centerpiece", house))
            parts.extend((cue.kind, patch) for cue, patch in layers)
            front = [part for part in visitors if part[0] != "backgroundVisitor"]
            if not separate_foreground:
                parts.extend(front)
            picture = Picture(parts, background, view.raster)
            if separate_foreground:
                picture.foreground = [patch for _, patch in front if patch is not None]
            yield picture


def crossfade(tail, head, progress):
    # Equal-power gain keeps the combined ambience level steady through a seam.
    return tail * np.sqrt(1 - progress) + head * np.sqrt(progress)


def loop_ambience(path):
    # Keep two seconds of PCM queued on either side of a file boundary so
    # the authored fades and AAC padding never touch end to end.
    overlap = 2 * FPS
    tail = deque()
    decoder = audio_frames(path)
    first_pass = True
    try:
        while True:
            emitted = False
            for samples in decoder:
                tail.append(samples)
                if len(tail) > overlap:
                    emitted = True
                    yield tail.popleft()
            if first_pass and not emitted:
                yield from cycle(tail)
                return
            first_pass = False
            decoder.close()
            decoder = audio_frames(path)
            head = list(islice(decoder, len(tail)))
            count = len(head)
            for index, samples in enumerate(head):
                yield crossfade(tail.popleft(), samples, (index + SAMPLE_PHASE) / count)
            if tail or not count:
                yield from tail
                return
    finally:
        decoder.close()


class Ambience:
    """One soundtrack bed for the playback session, independent of visual cuts."""

    def __init__(self):
        self.path = None
        self.current = iter(())
        self.previous = iter(())
        self.fade_frame = AMBIENCE_SWITCH_FRAMES
        self.silence = np.zeros((SAMPLES, 2), dtype=np.float32)
        self.visitors = ScheduledFrames(lambda cue: audio_frames(cue.path))

    def use(self, path):
        if path == self.path:
            return
        self.close_previous()
        self.previous = self.current
        self.current = loop_ambience(path) if path and path.is_file() else iter(())
        self.fade_frame = 0 if self.path else AMBIENCE_SWITCH_FRAMES
        self.path = path

    def audio(self):
        current = next(self.current, self.silence)
        fade_length = AMBIENCE_SWITCH_FRAMES
        if self.fade_frame < fade_length:
            previous = next(self.previous, self.silence)
            level = (self.fade_frame + SAMPLE_PHASE) / fade_length
            self.fade_frame += 1
            if self.fade_frame == fade_length:
                self.close_previous()
            return crossfade(previous, current, level)
        return current

    def close_previous(self):
        if hasattr(self.previous, "close"):
            self.previous.close()
        self.previous = iter(())

    def close(self):
        self.visitors.close()
        self.close_previous()
        if hasattr(self.current, "close"):
            self.current.close()
        self.current = iter(())


def ambience_gain(wipes, frame):
    if wipes is None:
        return 1
    out_start, out_end, in_start, in_end = wipes
    if out_start <= frame < out_end:
        return (out_end - frame - SAMPLE_PHASE) / (out_end - out_start)
    if out_end <= frame < in_start:
        return 0
    if in_start <= frame < in_end:
        return (frame - in_start + SAMPLE_PHASE) / (in_end - in_start)
    return 1


def soundtrack(scene, ambience, mono=False):
    ambience.use(scene.yard.ambience)
    ambience.visitors.use(scene.visitors.sounds if scene.visitors else None)
    with closing(active_frames(scene.sounds, scene.duration, lambda cue: audio_frames(cue.path))) as timeline:
        for frame, sounds in enumerate(timeline):
            if scene.incoming and frame == scene.yard_change:
                ambience.use(scene.incoming.ambience)
            # Keep advancing the bed under the film, even when its gain is zero.
            gain = ambience_gain(scene.ambience_wipes, frame)
            mix = ambience.audio().astype(np.float32) * gain
            for _, samples in chain(sounds, ambience.visitors.read()):
                mix += samples
            if mono:
                # Downmix before clipping, then feed the existing stereo output.
                mix[:, 0] = (mix[:, 0] + mix[:, 1]) * 0.5
                mix[:, 1] = mix[:, 0]
            yield np.clip(mix, -32768, 32767).astype(np.int16).tobytes()
