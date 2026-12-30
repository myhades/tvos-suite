"""Release-time ABI limits for the system Qt build, independent of host tools."""
import re
import struct
from pathlib import PurePosixPath

# Ceilings for new builds. These do not replace testing a particular TV firmware.
LIMITS = {"GLIBC": (2, 34), "GLIBCXX": (3, 4, 29), "CXXABI": (1, 3, 9),
          "CXXABI_ARM": (1, 3, 3), "GCC": (3, 5), "Qt": (5, 12)}
BASE = {"ld-linux.so.3", "libc.so.6", "libm.so.6", "libdl.so.2", "libpthread.so.0",
        "libgcc_s.so.1", "libstdc++.so.6"}
PLUGINS = {"libnavigationaudio.so", "libmatte.so", "libfirstlaunch.so", "libcenterfeed.so"}
QT = {"libQt5" + module + ".so.5" for module in ("Qml", "Core", "Gui", "Quick")}
EXTRA = {"libnavigationaudio.so": {"libSDL2-2.0.so.0", "libSDL2_mixer-2.0.so.0"},
         "libcenterpixels.so": {"libhalgal.so.2"}}
ADAPTERS = {"libsnoopymedia5.so": b"swr_alloc_set_opts", "libsnoopymedia.so": b"swr_alloc_set_opts2"}


def check(path, data):
    name = PurePosixPath(path).name

    def require(ok, reason):
        if not ok:
            raise RuntimeError(f"{path}: {reason}")

    wide = name == "alpha64"
    require(data.startswith(b"\x7fELF" + bytes([2 if wide else 1, 1, 1])) and len(data) >= 64,
            "expected little-endian ARM ELF")
    require(struct.unpack_from("<H", data, 18)[0] == (183 if wide else 40), "wrong CPU")
    if not wide:
        flags = struct.unpack_from("<I", data, 36)[0]
        require(flags >> 24 == 5 and not flags & 0x400, "expected ARM EABI5, no hard-float ABI")
    offset = struct.unpack_from("<Q" if wide else "<I", data, 40 if wide else 32)[0]
    count = struct.unpack_from("<H", data, 60 if wide else 48)[0]
    section = struct.Struct("<IIQQQQIIQQ" if wide else "<10I")
    require(count and offset + section.size * count <= len(data), "missing section table")
    headers = [section.unpack_from(data, offset + i * section.size) for i in range(count)]
    dynamic = [h for h in headers if h[1] == 6]
    require(len(dynamic) == (0 if wide else 1), "unexpected dynamic linkage")
    if wide:
        return
    header = dynamic[0]
    strings = headers[header[6]]
    table = data[strings[4]:strings[4] + strings[5]]
    needed = set()
    for tag, off in struct.iter_unpack("<II", data[header[4]:header[4]+header[5]]):
        if tag == 1:  # DT_NEEDED
            needed.add(table[off:table.index(b"\0", off)].decode("ascii"))
    allowed = BASE | EXTRA.get(name, set())
    if name in PLUGINS:
        allowed |= QT
        marker = data.find(b"QTMETADATA !")
        require(marker >= 0 and data[marker+13:marker+15] == bytes([5, 12]), "expected Qt 5.12 plugin")
    require(needed <= allowed, f"unreviewed dependencies {sorted(needed-allowed)}")
    for raw in table.split(b"\0"):
        match = re.fullmatch(rb"(GLIBCXX|GLIBC|GCC|CXXABI_ARM|CXXABI|Qt)_(.+)", raw)
        if match:
            limit = LIMITS[match[1].decode()]
            require(re.fullmatch(rb"\d+(?:\.\d+)*", match[2])
                    and tuple(map(int, match[2].split(b"."))) <= limit, f"unsupported ABI {raw!r}")
    if name in ADAPTERS:
        require(set(ADAPTERS.values()).intersection(table.split(b"\0")) == {ADAPTERS[name]},
                "wrong FFmpeg adapter")
