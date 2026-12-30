"""Match firmware libraries without loading two FFmpeg ABIs into one process."""
import ctypes
from pathlib import Path


def media_abi():
    for adapter, versions in (("libsnoopymedia.so", (58, 7, 4, 60, 60)),
                              ("libsnoopymedia5.so", (57, 6, 4, 59, 59))):
        names = tuple(f"lib{name}.so.{version}" for name, version in
                      zip(("avutil", "swscale", "swresample", "avcodec", "avformat"), versions))
        if not Path(__file__).with_name(adapter).is_file():
            continue
        try:
            # Local visibility only. The playback worker promotes the chosen set.
            for name in names:
                ctypes.CDLL(name)
        except OSError:
            continue
        return adapter, names
    raise OSError("No supported FFmpeg library set")
