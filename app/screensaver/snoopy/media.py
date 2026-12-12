"""Shared HEVC auxiliary-layer parsing and sprite placement."""
import numpy as np


def hevc_layers(units):
    color = bytearray()
    matte = bytearray()
    for nal in units:
        kind = (nal[0] >> 1) & 63
        layer = ((nal[0] & 1) << 5) | (nal[1] >> 3)
        if layer == 0:
            color.extend(b"\0\0\0\1" + nal)
        # Rebase the authored alpha layer onto its own decoder to preserve
        # its plane dimensions. The two independent streams share the VPS.
        if layer == 1 or (layer == 0 and kind == 32):
            matte.extend(b"\0\0\0\1" + bytes((nal[0] & 254, nal[1] & 7)) + nal[2:])
    return color, matte


def configuration(data):
    length_size = 1 + (data[21] & 3)
    offset = 23
    units = []
    for _ in range(data[22]):
        count = int.from_bytes(data[offset+1:offset+3], "big")
        offset += 3
        for _ in range(count):
            size = int.from_bytes(data[offset:offset+2], "big")
            units.append(data[offset+2:offset+2+size])
            offset += 2 + size
    return length_size, hevc_layers(units)


def packet_units(data, length_size):
    offset = 0
    while offset < len(data):
        size = int.from_bytes(data[offset:offset+length_size], "big")
        offset += length_size
        if size < 2 or offset + size > len(data):
            raise ValueError("Invalid HEVC sample")
        yield data[offset:offset+size]
        offset += size


def sprite_bounds(alpha, block=4):
    rows = np.flatnonzero(alpha.max(axis=1))
    if not len(rows):
        return None
    cols = np.flatnonzero(alpha[rows[0]:rows[-1]+1].max(axis=0))
    height, width = alpha.shape
    mask = -block
    return (int(cols[0]) & mask, int(rows[0]) & mask,
            min(width, (int(cols[-1])+block) & mask), min(height, (int(rows[-1])+block) & mask))


def placement(bounds, source_width, source_height, width, height):
    x, y, right, bottom = bounds
    left, top = round(x*width/source_width), round(y*height/source_height)
    return (left, top, max(1, round(right*width/source_width)-left),
            max(1, round(bottom*height/source_height)-top))


try:
    import av
except ModuleNotFoundError as error:
    if error.name != "av":
        raise
    from . import webos_media as backend
else:
    from . import pyav_media as backend
