"""Build a seekable 24 Hz MOV for one yard visit without encoding samples."""

import struct


def u(b):
    return int.from_bytes(b, "big")


def boxes(s):
    i = 0
    while i + 8 <= len(s):
        n = u(s[i : i + 4])
        if n < 8 or i + n > len(s):
            raise ValueError("Invalid MOV atom")
        yield s[i + 4 : i + 8], s[i + 8 : i + n]
        i += n
    if i != len(s):
        raise ValueError("Truncated MOV atom")


def w(i):
    return struct.pack(">I", i)


def box(k, b):
    return w(len(b) + 8) + k + b


def table(m):
    for k in (b"moov", b"trak", b"mdia", b"minf", b"stbl"):
        m = next(
            b for key, b in boxes(m) if key == k and (key != b"trak" or b"vide" in b)
        )
    return dict(boxes(m))


def parts(t, key, sz, skip=8):
    b = t[key]
    return [b[i : i + sz] for i in range(skip, len(b), sz)]


def assemble(paths, out):
    unique = {}
    ts = []
    for path in paths:
        if path not in unique:
            if out.tell() + path.stat().st_size > 96 * 1024 * 1024:
                raise ValueError("Yard exceeds memory budget")
            data = path.read_bytes()
            tab = table(data)
            if (
                u(tab[b"stsd"][4:8]) != 1
                or u(tab[b"stts"][4:8]) != 1
                or u(tab[b"stsz"][4:8])
            ):
                raise ValueError("Unsupported sample table")
            if not unique:
                header = dict(boxes(data))[b"moov"]
            unique[path] = (tab, out.tell(), len(unique) + 1)
            for k, b in boxes(data):
                out.write(box(b"free" if k == b"moov" else k, b))
        ts.append(unique[path])
    total = chunks = 0
    ss = sc = co = ct = sz = dt = b""
    for index, (tab, offset, description) in enumerate(ts):
        ss += b"".join(w(u(x) + total) for x in parts(tab, b"stss", 4))
        sc += b"".join(
            w(u(x[:4]) + chunks) + x[4:8] + w(description)
            for x in parts(tab, b"stsc", 12)
        )
        co += b"".join(w(u(x) + offset) for x in parts(tab, b"stco", 4))
        sz += tab[b"stsz"][12:]
        dt += tab[b"sdtp"][4:]
        scale = u(tab[b"stts"][12:16])
        if b"ctts" in tab:
            for item in parts(tab, b"ctts", 8):
                count = u(item[:4])
                off = int.from_bytes(item[4:], "big", signed=True)
                if off % scale:
                    raise ValueError("Variable frame rate")
                ct += (w(1) + struct.pack(">i", off // scale * 25)) * count
        else:
            ct += (w(1) + w(0)) * u(tab[b"stsz"][8:12])
        total += u(tab[b"stsz"][8:12])
        chunks += u(tab[b"stco"][4:8])
    fields = {
        b"stss": w(0) + w(len(ss) // 4) + ss,
        b"stsc": w(0) + w(len(sc) // 12) + sc,
        b"stco": w(0) + w(chunks) + co,
        b"ctts": w(0) + w(len(ct) // 8) + ct,
        b"stsz": w(0) * 2 + w(total) + sz,
        b"sdtp": w(0) + dt,
        b"stts": w(0) + w(1) + w(total) + w(25),
    }
    fields[b"stsd"] = (
        w(0)
        + w(len(unique))
        + b"".join(tab[b"stsd"][8:] for tab, offset, _ in unique.values())
    )
    if len(ct) != 8 * total:
        raise ValueError("Bad composition offsets")

    def rewrite(m):
        items = []
        for k, b in boxes(m):
            if k in [b"tref", b"sgpd", b"sbgp"] or k == b"trak" and b"vide" not in b:
                continue
            if k in (b"trak", b"mdia", b"minf", b"stbl", b"edts"):
                b = rewrite(b)
            if k in fields:
                b = fields[k]
            if k in (b"mvhd", b"tkhd", b"elst", b"mdhd", b"cslg"):
                i = {b"tkhd": 20, b"elst": 8, b"cslg": 20}.get(k, 16)
                b = b[:i] + w(total * 25) + b[i + 4 :]
            items.append(box(k, b))
        return b"".join(items)

    out.write(box(b"moov", rewrite(header)))
    return total
