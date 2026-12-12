"""Demux locally and prefer the firmware's hardware decoder for video."""
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack, closing, contextmanager
import ctypes as c
from functools import lru_cache
from itertools import islice
import logging
import os
from pathlib import Path

import numpy as np

from .media import configuration, hevc_layers, packet_units, placement, sprite_bounds
from . import webos_v4l2

ALPHA_WORKERS = ThreadPoolExecutor(max_workers=3, thread_name_prefix="snoopy-alpha")


@lru_cache
def library():
    # Resolve the adapter's FFmpeg references against the installed firmware.
    for name in ("avutil.so.58", "swscale.so.7", "swresample.so.4", "avcodec.so.60", "avformat.so.60"):
        c.CDLL("lib" + name, mode=c.RTLD_GLOBAL)
    lib = c.CDLL(str(Path(__file__).with_name("libsnoopymedia.so")))
    pointer, integer, string = c.c_void_p, c.c_int, c.c_char_p
    out = c.POINTER(pointer)
    number = c.POINTER(integer)
    signatures = {
        "open_media": (pointer, string, integer),
        "close_media": (None, pointer),
        "frame_count": (c.c_int64, pointer),
        "frame_rate": (c.c_double, pointer),
        "video_info": (integer, pointer, number, number, number, number),
        "packet_pts": (c.c_int64, pointer),
        "config": (integer, pointer, out),
        "read": (integer, pointer, out),
        "open_decoder": (pointer, pointer, string, integer),
        "close_decoder": (None, pointer),
        "send": (integer, pointer, pointer, string, integer),
        "receive": (integer, pointer),
        "hold": (pointer, pointer),
        "release": (None, pointer),
        "luma": (pointer, pointer, number, number, number),
        "convert": (integer, pointer, pointer, *([integer]*7), pointer, integer),
        "audio_capacity": (integer, pointer, integer, integer),
        "audio": (integer, pointer, integer, integer, pointer),
    }
    for name, (result, *args) in signatures.items():
        function = getattr(lib, "snoopy_" + name)
        function.restype = result
        function.argtypes = args
    for name, (result, *args) in webos_v4l2.signatures().items():
        function = getattr(lib, "snoopy_hw_" + name)
        function.restype = result
        function.argtypes = args
    return lib


def checked(status):
    if status < 0:
        raise ValueError(f"Snoopy decoder error {status}")
    return status


@contextmanager
def opened(path, audio=False):
    lib = library()
    media = lib.snoopy_open_media(os.fsencode(path), audio)
    if not media:
        raise ValueError(f"Cannot open Snoopy asset {path.name}")
    try:
        yield lib, media
    finally:
        lib.snoopy_close_media(media)


@contextmanager
def decoder(lib, media, headers=None):
    instance = lib.snoopy_open_decoder(media, bytes(headers) if headers is not None else None, len(headers or b""))
    if not instance:
        raise ValueError("Snoopy decoder is unavailable")
    try:
        yield instance
    finally:
        lib.snoopy_close_decoder(instance)


def clip_info(path):
    with opened(path) as (lib, media):
        return lib.snoopy_frame_count(media), lib.snoopy_frame_rate(media)


def packets(lib, media):
    data = c.c_void_p()
    while size := checked(lib.snoopy_read(media, c.byref(data))):
        yield data, size


def frames(lib, media, instance):
    for _ in packets(lib, media):
        checked(lib.snoopy_send(instance, media, None, 0))
        while checked(lib.snoopy_receive(instance)):
            yield False
    checked(lib.snoopy_send(instance, None, None, 0))
    while checked(lib.snoopy_receive(instance)):
        yield False


def image(lib, instance, frame, width, height, gray=False, crop=(0, 0, 0, 0)):
    channels = 1 if gray else 4
    stride = (width * channels + 63) & ~63
    # swscale can use aligned vector stores past the visible pixels.
    data = np.empty((height+1, stride), np.uint8)
    checked(lib.snoopy_convert(instance, frame, *crop, width, height, gray, data.ctypes.data, stride))
    return data[:height, :width*channels].reshape(height, width, channels) if not gray else data[:height, :width]


def sprite(lib, instance, color, matte, width, height):
    w, h, stride = c.c_int(), c.c_int(), c.c_int()
    data = lib.snoopy_luma(matte, c.byref(w), c.byref(h), c.byref(stride))
    plane = (c.c_uint8 * (h.value * stride.value)).from_address(data)
    alpha = np.ctypeslib.as_array(plane).reshape(h.value, stride.value)[:, :w.value]
    # Keep ARM chroma addresses aligned and reuse the scaler between frames.
    bounds = sprite_bounds(alpha, block=32)
    if bounds is None:
        return None
    x, y, right, bottom = bounds
    crop = (x, y, right-x, bottom-y)
    pixels = image(lib, instance, color, right-x, bottom-y, crop=crop)
    pixels[:, :, 3] = alpha[y:bottom, x:right]
    return placement(bounds, w.value, h.value, width, height), np.ascontiguousarray(pixels)


def video_frames(path, kind, width, height):
    delivered = 0
    if webos_v4l2.device():
        try:
            with opened(path) as (lib, media), closing(webos_v4l2.frames(lib, media, packets, kind, width, height)) as stream:
                for frame in stream:
                    yield frame
                    delivered += 1
            return
        except webos_v4l2.Unavailable as error:
            logging.debug("Snoopy software %s after %d frames: %s", kind, delivered, error)
    with closing(software_frames(path, kind, width, height)) as stream:
        yield from islice(stream, delivered, None)


def software_frames(path, kind, width, height):
    with opened(path) as (lib, media), ExitStack() as stack:
        if kind == "movie":
            instance = stack.enter_context(decoder(lib, media))
            for _ in frames(lib, media, instance):
                yield (0, 0, width, height), np.ascontiguousarray(image(lib, instance, None, width, height))
            return
        data = c.c_void_p()
        length = lib.snoopy_config(media, c.byref(data))
        size, headers = configuration(c.string_at(data, length))
        indices = (1,) if kind == "mask" else (0, 1)
        streams = [(index, stack.enter_context(decoder(lib, media, headers[index])), deque()) for index in indices]

        def decode(stream, layers):
            index, instance, waiting = stream
            chunk = bytes(layers[index]) if layers is not None else None
            if chunk == b"":
                return
            checked(lib.snoopy_send(instance, None, chunk, len(chunk or b"")))
            while checked(lib.snoopy_receive(instance)):
                frame = lib.snoopy_hold(instance)
                if not frame:
                    raise MemoryError("Cannot retain Snoopy frame")
                waiting.append(frame)

        def feed(layers):
            if len(streams) == 1:
                decode(streams[0], layers)
            else:
                matte = ALPHA_WORKERS.submit(decode, streams[1], layers)
                try:
                    decode(streams[0], layers)
                finally:
                    matte.result()
            while all(waiting for _, _, waiting in streams):
                paired = [waiting.popleft() for _, _, waiting in streams]
                try:
                    if kind == "mask":
                        yield image(lib, streams[0][1], paired[0], width, height, gray=True)
                    else:
                        yield sprite(lib, streams[0][1], *paired, width, height)
                finally:
                    for frame in paired:
                        lib.snoopy_release(frame)

        try:
            for data, length in packets(lib, media):
                yield from feed(hevc_layers(packet_units(c.string_at(data, length), size)))
            yield from feed(None)
            if any(waiting for _, _, waiting in streams):
                raise ValueError(f"Unpaired color and alpha frames in {path.name}")
        finally:
            for _, _, waiting in streams:
                for frame in waiting:
                    lib.snoopy_release(frame)


def audio_frames(path, rate, samples):
    with opened(path, audio=True) as (lib, media), decoder(lib, media) as instance:
        def pcm(flush):
            capacity = checked(lib.snoopy_audio_capacity(instance, rate, flush))
            if not capacity:
                return b""
            data = c.create_string_buffer(capacity*4)
            count = checked(lib.snoopy_audio(instance, flush, capacity, c.addressof(data)))
            return data.raw[:count*4]

        pending = bytearray()
        for flush in frames(lib, media, instance):
            pending.extend(pcm(flush))
            while len(pending) >= samples*4:
                yield np.frombuffer(bytes(pending[:samples*4]), dtype="<i2").reshape(-1, 2)
                del pending[:samples*4]
        pending.extend(pcm(True))
        while len(pending) >= samples*4:
            yield np.frombuffer(bytes(pending[:samples*4]), dtype="<i2").reshape(-1, 2)
            del pending[:samples*4]
        if pending:
            yield np.frombuffer(pending.ljust(samples*4, b"\0"), dtype="<i2").reshape(-1, 2)

