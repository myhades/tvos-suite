"""Manage the Snoopy base, voiced theater and additional scene packages."""
from contextlib import contextmanager
from hashlib import sha256
import errno
import json
from pathlib import Path
import shutil
import struct
import tempfile
from urllib.request import Request, urlopen
import zlib


SOURCE = json.loads(Path(__file__).with_name("source.json").read_bytes())
HTTP_HEADERS = {"User-Agent": "tvOS-Suite/1 (Screen Saver)", "Accept-Encoding": "identity"}
CATALOG = Path("/var/lib/tvos-suite/screensaver/resources.json")
PACK = json.loads(Path(__file__).with_name("pack.json").read_text(encoding="utf8"))


GROUPS = {"theater": PACK["films"], "extra": json.loads(
    Path(__file__).with_name("extra.json").read_text(encoding="utf8"))}
PACKAGE_KEYS = ("base", *GROUPS)

BUNDLED = {"source": SOURCE, "base": PACK["base"], **GROUPS}


def current():
    # Keep one immutable snapshot for the entire transfer, even across a refresh.
    try:
        doc = json.loads(CATALOG.read_bytes())
        if doc["format"] == 1 and doc["id"] == "io.github.myhades.tvossuite.screensavers":
            index = doc["snoopy"]
            if (all(isinstance(index[k], dict) and index[k] for k in BUNDLED)
                    and index["source"].get("sha256")):
                return index
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return BUNDLED


def installed_index(cache, key):
    # A new upstream layout must not invalidate previously installed originals.
    try:
        rows = json.loads((assets(cache, key) / ".index.json").read_bytes())
        if isinstance(rows, dict) and rows:
            return rows
    except (OSError, ValueError):
        pass
    return BUNDLED[key]


def package_files(key, rows=None):
    rows = BUNDLED[key] if rows is None else rows
    if key == "base":
        return rows
    return {name: member for film in rows.values() for name, member in film["files"].items()}


def assets(cache, key):
    # Older base packages already contain the complete original media.
    return cache/key if key == "base" else cache/key/"originals"


def has_files(folder, files):
    try:
        return all((folder/name).stat().st_size == member[2] for name, member in files.items())
    except OSError:
        return False


def ready(cache, key):
    folder = assets(cache, key)
    return (key != "base" or (folder/"halftone.png").is_file()) and has_files(folder, package_files(key, installed_index(cache, key)))


def playable_movies(cache):
    return [(folder, title, film)
            for key in GROUPS
            for folder in (assets(cache, key),)
            for title, film in installed_index(cache, key).items() if has_files(folder, film["files"])]


def size_of(folder):
    total = 0
    for path in folder.rglob("*"):
        try:
            if path.is_file():
                total += path.stat().st_size
        except FileNotFoundError:
            continue
    return total


@contextmanager
def archive_range(start, end, archive, source=SOURCE):
    size = source["size"]
    if archive is not None and archive.is_file() and archive.stat().st_size == size:
        with archive.open("rb") as stream:
            stream.seek(start)
            yield stream
        return
    request = Request(source["url"], headers={**HTTP_HEADERS, "Range": f"bytes={start}-{end-1}"})
    with urlopen(request,timeout=25) as response:
        if response.status != 206 or response.headers.get("Content-Range") != f"bytes {start}-{end-1}/{size}":
            raise ValueError("Unexpected upstream archive version or range")
        yield response


def download(files, stage, stop, progress, archive=None, source=SOURCE):
    entries = sorted(files.items(), key=lambda item:item[1][0])
    groups = []
    for name, member in entries:
        start, compressed = member[:2]
        # The signed central index gives the header offset. Allow for the local name/extra fields.
        end = start + compressed + 1024
        if groups and start <= groups[-1][1]+65536 and end-groups[-1][0] < 8*1024*1024:
            groups[-1][1] = max(end, groups[-1][1])
            groups[-1][2].append((name,member))
        else:
            groups.append([start,end,[(name,member)]])
    total = sum(m[1] for m in files.values())
    done = 0
    for start,end,group in groups:
        if stop.is_set():
            raise InterruptedError
        with archive_range(start, end, archive, source) as response:
            pos = start
            for name,(header,compressed,size,checksum,method) in group:
                response.read(header-pos)
                local = response.read(30)
                if len(local)!=30 or local[:4]!=b"PK\x03\x04":
                    raise ValueError("Invalid local ZIP header")
                n,e = struct.unpack_from("<HH",local,26)
                response.read(n+e)
                pos = header+30+n+e+compressed
                if method not in (0,8) or pos>end:
                    raise ValueError("Unsupported archive entry")
                decoder = zlib.decompressobj(-15) if method==8 else None
                digest = sha256() if "sha256" in source else None
                left,crc = compressed,0
                with (stage/name).open("wb") as out:
                    while left:
                        if stop.is_set():
                            raise InterruptedError
                        data = response.read(min(left,262144))
                        if not data:
                            raise EOFError("Incomplete archive range")
                        left -= len(data)
                        done += len(data)
                        if decoder:
                            data = decoder.decompress(data,size-out.tell()+1)
                        if out.tell()+len(data)>size:
                            raise ValueError("Oversized screen saver resource")
                        out.write(data)
                        if digest is not None:
                            digest.update(data)
                        crc = zlib.crc32(data,crc)
                        progress(done*94//total)
                    if out.tell()!=size or crc!=checksum or (decoder and not decoder.eof):
                        raise ValueError("Incomplete screen saver resource")
                    if digest is not None and digest.hexdigest() != source["sha256"][name]:
                        raise ValueError("Screen saver resource digest mismatch")


def discard_render_cache(cache, key):
    """Retire only known generated files after the original assets are available."""
    if not ready(cache, key):
        return
    folder = cache/key
    if key == "base":
        names = ["play.mp4", "backdrop.png", "idle-a.mp4", "idle-b.mp4", "idle-intro.mp4",
                 "idle-v2", "idle-v3", "idle-intro-v3.mp4", "idle-v3-a.mp4", "idle-v3-b.mp4"]
        paths = (folder/name for name in names)
    else:
        paths = [folder/(title+".mp4") for title in GROUPS[key]]
        if key == "theater":
            paths.extend(cache/title/"play.mp4" for title in GROUPS[key])
    for path in paths:
        try:
            path.unlink(missing_ok=True)
        except PermissionError:
            # An older preview may still be playing it. Retry on the next launch.
            continue


def install(cache, key, stop, progress, writer, archive=None):
    cache.mkdir(parents=True, exist_ok=True)
    with writer(cache, stop):
        dest = assets(cache, key)
        if key != "base" and not ready(cache, "base"):
            raise ValueError("Install the base pack first")
        if ready(cache, key):
            return
        index = current()
        source = index["source"]
        files = package_files(key, index[key])
        if shutil.disk_usage(cache).free < sum(m[2] for m in files.values()) + 4_000_000:
            raise OSError(errno.ENOSPC, "Not enough storage")
        dest.parent.mkdir(parents=True, exist_ok=True)
        for abandoned in cache.glob(f".stage-{key}-*"):
            shutil.rmtree(abandoned)
        with tempfile.TemporaryDirectory(dir=cache, prefix=f".stage-{key}-") as tmp:
            stage = Path(tmp)/"package"
            stage.mkdir()
            download(files, stage, stop, progress, archive, source)
            (stage/".index.json").write_text(json.dumps(index[key]), encoding="utf-8")
            if key == "base":
                with urlopen(Request(source["pattern"], headers=HTTP_HEADERS), timeout=20) as response:
                    pattern = response.read(1024 * 1024 + 1)
                if sha256(pattern).hexdigest() != source["patternSha256"]:
                    raise ValueError("Invalid halftone artwork")
                (stage/"halftone.png").write_bytes(pattern)
            if stop.is_set():
                raise InterruptedError
            old = Path(tmp)/"previous"
            if dest.exists():
                dest.rename(old)
            try:
                stage.rename(dest)
            except OSError:
                if old.exists():
                    old.rename(dest)
                raise
        discard_render_cache(cache, key)



def remove(cache, key):
    keys = (*GROUPS, "base") if key == "base" else (key,)
    paths = [cache/title for group in keys for title in GROUPS.get(group,{})]
    paths.extend(cache/group for group in keys)
    for path in paths:
        if path.is_dir():
            shutil.rmtree(path)


def package_state(cache, key, busy, deleting, index=None):
    index = index or current()
    used = size_of(assets(cache, key))
    if busy:
        used += sum(size_of(stage) for stage in cache.glob(f".stage-{key}-*"))
    return dict(ready=ready(cache, key), usedMB=used/1e6,
                sizeMB=sum(m[2] for m in package_files(key, index[key]).values())/1e6,
                busy=busy, deleting=deleting)


def install_error(error):
    if getattr(error, "errno", None) == errno.ENOSPC:
        return "There is not enough storage to install this screen saver."
    return "Check the network connection and available storage, then try again."
