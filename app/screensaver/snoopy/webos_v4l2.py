"""Read nonprotected Snoopy assets through the LG V4L2 decoder."""
from contextlib import ExitStack, contextmanager
import ctypes as c
from functools import lru_cache
import logging
from pathlib import Path
from threading import BoundedSemaphore
import time

import numpy as np

from .media import configuration, hevc_layers, packet_units, sprite_bounds, placement


class Unavailable(RuntimeError):
    pass


# A two-layer clip needs both seats. Nested visitor/mask clips can use
# software while the hardware is occupied by the active pair.
SEATS = BoundedSemaphore(2)
START_TIMEOUT = .7
DECODE_TIMEOUT = .5


@lru_cache
def device():
    for name in sorted(Path("/sys/class/video4linux").glob("video*/name")):
        try:
            if name.read_text().strip() == "lgsoc-vdec-decoder":
                return str(Path("/dev")/name.parent.name)
        except OSError:
            continue
    return None


def signatures():
    ptr, raw, integer = c.c_void_p, c.c_char_p, c.c_int
    uint, stamp = c.c_uint, c.c_int64
    return {
        "open": (ptr, raw, uint, uint, c.POINTER(integer)),
        "close": (None, ptr),
        "send": (integer, ptr, raw, c.c_size_t, stamp),
        "end": (integer, ptr),
        "streaming": (integer, ptr),
        "receive": (integer, ptr, c.POINTER(stamp), c.POINTER(uint)),
        "luma": (ptr, ptr, c.POINTER(uint)),
        "rgba": (integer, ptr, *([uint]*6), integer, integer, ptr, integer),
        "scale_luma": (integer, ptr, uint, uint, uint, ptr, uint, uint),
    }


def check(status, operation):
    if status < 0:
        raise Unavailable(f"{operation} ({status})")
    return status


@contextmanager
def decoder(lib, node, width, height):
    status = c.c_int()
    handle = lib.snoopy_hw_open(node.encode(), width, height, c.byref(status))
    if not handle:
        raise Unavailable(f"open hardware decoder ({status.value})")
    try:
        yield handle
    finally:
        lib.snoopy_hw_close(handle)


def layer_packets(lib, media, packets, indices):
    buffer = c.c_void_p()
    length = lib.snoopy_config(media, c.byref(buffer))
    if length < 23:
        raise Unavailable("HEVC parameter sets missing")
    prefix, headers = configuration(c.string_at(buffer, length))
    first = {index: bytes(headers[index]) for index in indices}
    for pointer, size in packets(lib, media):
        units = hevc_layers(packet_units(c.string_at(pointer, size), prefix))
        if any(not units[index] for index in indices):
            raise Unavailable("HEVC layers do not share access units")
        pts = lib.snoopy_packet_pts(media)
        if pts == -(1 << 63):
            raise Unavailable("HEVC sample timestamp missing")
        # A nonzero offset preserves valid initial and negative timestamps.
        yield {index: (first.pop(index, b"") + bytes(units[index]), pts+60_000_000) for index in indices}


def decoded(lib, handles, source, expected):
    pending = next(source, None)
    held = {}
    draining = set()
    ended = set()
    delivered = 0
    deadline = time.monotonic()+START_TIMEOUT
    while delivered < expected:
        progress = False
        # Fill the compressed input queue before touching pixels so the
        # decoder stays busy while the caller converts and composites.
        for _ in range(4):
            if pending is None:
                break
            for index, (chunk, pts) in list(pending.items()):
                if check(lib.snoopy_hw_send(handles[index], chunk, len(chunk), pts), "queue HEVC sample"):
                    del pending[index]
                    progress = True
            if pending:
                break
            pending = next(source, None)

        for index, handle in handles.items():
            if pending is None and index not in draining and lib.snoopy_hw_streaming(handle):
                check(lib.snoopy_hw_end(handle), "drain hardware decoder")
                draining.add(index)
                progress = True

            if index in held or index in ended:
                continue
            pts, last = c.c_int64(), c.c_uint()
            if check(lib.snoopy_hw_receive(handle, c.byref(pts), c.byref(last)), "read NV12 frame"):
                held[index] = pts.value
                progress = True
            if last.value:
                ended.add(index)
        if len(held) == len(handles):
            if len(set(held.values())) != 1:
                raise Unavailable("hardware color and alpha timestamps diverged")
            yield None
            delivered += 1
            held.clear()
            progress = True
        if progress:
            deadline = time.monotonic()+DECODE_TIMEOUT
        elif time.monotonic() >= deadline or ended:
            raise Unavailable(f"hardware returned {delivered} of {expected} frames")
        else:
            # Some drivers report the empty OUTPUT queue as always writable.
            time.sleep(.002)


def luma(lib, handle, width, height):
    stride = c.c_uint()
    addr = lib.snoopy_hw_luma(handle, c.byref(stride))
    plane = (c.c_uint8 * (height*stride.value)).from_address(addr)
    return np.ctypeslib.as_array(plane).reshape(height, stride.value)[:, :width].copy()


def scale_luma(lib, source, width, height):
    if source.shape == (height, width):
        return source
    result = np.empty((height, width), np.uint8)
    check(lib.snoopy_hw_scale_luma(source.ctypes.data, source.shape[1], source.shape[0], source.strides[0],
                                   result.ctypes.data, width, height), "scale hardware matte")
    return result


def rgba(lib, handle, crop, width, height, space, full):
    stride = (width*4+63) & ~63
    result = np.empty((height+1, stride), np.uint8)
    check(lib.snoopy_hw_rgba(handle, *crop, width, height, space, full, result.ctypes.data, stride),
          "convert hardware color")
    return result[:height, :width*4].reshape(height,width,4)


def frames(lib, media, packets, kind, target_width, target_height):
    node = device()
    if not node:
        raise Unavailable("LG V4L2 decoder unavailable")
    w, h, space, full = (c.c_int() for _ in range(4))
    if not lib.snoopy_video_info(media, c.byref(w), c.byref(h), c.byref(space), c.byref(full)):
        raise Unavailable("asset is not HEVC")
    width, height = w.value, h.value
    expected = lib.snoopy_frame_count(media)
    indices = (1,) if kind == "mask" else (0,) if kind == "movie" else (0, 1)
    if expected < 1 or width < 1 or height < 1:
        raise Unavailable("invalid HEVC dimensions or duration")

    with ExitStack() as stack:
        for _ in indices:
            if not SEATS.acquire(blocking=False):
                raise Unavailable("hardware decoder in use")
            stack.callback(SEATS.release)
        handles = {index: stack.enter_context(decoder(lib, node, width, height)) for index in indices}
        source = layer_packets(lib, media, packets, indices)
        stream = decoded(lib, handles, source, expected)
        logging.debug("Snoopy hardware %s %dx%d, %d channel(s)", kind, width, height, len(indices))
        for _ in stream:
            if kind == "movie":
                rect = (0, 0, target_width, target_height)
                pixels = rgba(lib, handles[0], (0, 0, width, height),
                              target_width, target_height, space.value, full.value)
                yield rect, np.ascontiguousarray(pixels)
                continue

            alpha = luma(lib, handles[1], width, height)
            if kind == "mask":
                yield scale_luma(lib, alpha, target_width, target_height)
                continue

            bounds = sprite_bounds(alpha, block=32)
            if bounds is None:
                yield None
                continue
            x, y, right, bottom = bounds
            crop = (x, y, right-x, bottom-y)
            rect = placement(bounds, width, height, target_width, target_height)
            pixels = rgba(lib, handles[0], crop, rect[2], rect[3], space.value, full.value)
            pixels[:, :, 3] = scale_luma(lib, alpha[y:bottom, x:right], rect[2], rect[3])
            yield rect, np.ascontiguousarray(pixels)

