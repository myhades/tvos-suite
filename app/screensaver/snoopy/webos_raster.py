"""Draw live decoded layers into the TV's local frame transport."""
from collections import OrderedDict
from contextlib import closing
from io import BytesIO

from PIL import Image
import numpy as np

from .media import backend


def backdrop(base, width, height, palette):
    color = palette.background[:3]
    if palette.overlay:
        level = palette.overlay[3]
        color = tuple(round(source*(1-level) + tint*level) for source, tint in zip(color, palette.overlay))
    canvas = Image.new("RGB", (width, height), color)
    with Image.open(base/"halftone.png") as art:
        pattern = art.convert("RGBA").resize(canvas.size, Image.Resampling.BILINEAR)
    opacity = pattern.getchannel("A").point(lambda value: round(value*.1))
    canvas.paste(pattern, (0, 0), opacity)
    return canvas


def draw(canvas, rect, pixels, opaque=False):
    x, y, width, height = rect
    image = Image.fromarray(pixels)
    if image.size != (width, height):
        image = image.resize((width, height), Image.Resampling.BILINEAR)
    canvas.paste(image, (x, y), None if opaque else image.getchannel("A"))


def background(canvas, image):
    canvas.paste(image)


def yard(image, centerpiece):
    result = image.copy()
    if centerpiece is not None:
        draw(result, *centerpiece)
    return result


def blend(first, second, alpha):
    return Image.blend(first, second, alpha)


def encoded(picture, width, height):
    canvas = Image.new("RGB", (width, height))
    picture.paint(canvas)
    payload = BytesIO()
    canvas.save(payload, format="JPEG", quality=91, subsampling=0)
    return payload.getvalue()


class SpriteCache:
    """Keep resized patches for repeated character holds during this session."""
    def __init__(self, limit=24*1024*1024, *, clip_limit=None):
        self.limit = limit
        self.clip_limit = min(limit, clip_limit or limit//3)
        self.bytes = 0
        self.frames = OrderedDict()

    def read(self, path, kind, width, height):
        key = (path, kind, width, height)
        if key in self.frames:
            self.frames.move_to_end(key)
            yield from self.frames[key][0]
            return
        saved = [] if kind not in ("movie", "mask") else None
        count = backend.clip_info(path)[0] if saved is not None else 0
        size = 0
        with closing(backend.video_frames(path, kind, width, height)) as stream:
            for frame in stream:
                if saved is not None:
                    if frame is not None:
                        rect, pixels = frame
                        if pixels.shape[:2] != (rect[3], rect[2]):
                            resized = Image.fromarray(pixels).resize(rect[2:], Image.Resampling.BILINEAR)
                            frame = rect, np.asarray(resized)
                        size += frame[1].nbytes
                    if size <= self.clip_limit:
                        saved.append(frame)
                        if len(saved) == count:
                            while self.bytes + size > self.limit:
                                _, (_, removed) = self.frames.popitem(last=False)
                                self.bytes -= removed
                            self.frames[key] = (saved, size)
                            self.bytes += size
                            saved = None
                    else:
                        saved = None
                yield frame

