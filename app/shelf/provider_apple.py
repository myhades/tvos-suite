"""Complete, video-only 1080p Top Shelf previews. Run outside the UI thread."""
from hashlib import sha256
import json
import logging
import os
import re
import shutil
import tempfile
import time
from pathlib import Path
from http.client import HTTPException
from urllib.parse import urljoin, urlsplit
from urllib.request import build_opener, HTTPRedirectHandler

APP = "com.apple.appletv"
LIMIT = 384 << 20
MAX_CLIP = 64 << 20
LOG = logging.getLogger(__name__)


class Direct(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urlsplit(newurl).scheme == "https" and urlsplit(newurl).hostname == urlsplit(req.full_url).hostname:
            return super().redirect_request(req, fp, code, msg, headers, newurl)
        return None


def fetch(url, limit=2 << 20):
    target = urlsplit(url)
    host = target.hostname or ""
    if target.scheme != "https" or not (host in ("tv.apple.com", "music.apple.com", "play-edge.itunes.apple.com")
            or host.endswith((".tv.apple.com", ".mzstatic.com"))):
        raise ValueError("Invalid media host")
    with build_opener(Direct).open(url, timeout=10) as response:
        data = response.read(limit + 1)
        if not data or len(data) > limit or len(data) != int(response.headers.get("Content-Length", len(data))):
            raise ValueError("Incomplete media")
        return data


def markets(region, language):
    lang = language.lower().replace("_", "-")
    fallback = {"zh": "tw", "ja": "jp", "fr": "fr", "de": "de", "es": "es"}.get(lang.split("-")[0], "us")
    if lang in ("zh-hk", "zh-mo"):
        fallback = "hk"
    for market in dict.fromkeys((region.lower(), fallback, "us")):
        if not re.fullmatch("[a-z]{2}", market):
            continue
        yield market, lang.split("-")[0]


def catalog(region, language):
    for market, lang in markets(region, language):
        try:
            page = fetch("https://tv.apple.com/" + market + "?l=" + lang, 6 << 20).decode()
            match = re.search('id="serialized-server-data">(.*?)</script>', page, re.S)
            if match:
                items = parse(json.loads(match[1]), market)
                if items:
                    return items
        except (ValueError, HTTPException, OSError):
            LOG.warning("No preview catalog for %s", market)
    return []


# Only project public video playlist artwork and credits. Playback stays in Music.
PLAYLISTS = ("family-pop-videos/pl.3b7bda407af147a68358009610de950d",
             "family-dance-party-videos/pl.6916fa6235c54553ae8709f3c176903a")


def music_items(doc):
    for section in doc["data"][0]["data"]["sections"]:
        for row in section.get("items", []):
            try:
                entry = row["contentDescriptor"]
                if entry["kind"] != "musicVideo":
                    continue
                key = str(entry["identifiers"]["storeAdamID"])
                art = row["artwork"]["dictionary"]
                url = art["url"].format(w=1920, h=1080, f="jpg", c="sr")
                link = urlsplit(url)
                if (not key.isdecimal() or not row["title"] or link.scheme != "https"
                        or not (link.hostname or "").endswith(".mzstatic.com")):
                    continue
                yield dict(id=key, name=row["title"], overview=row.get("artistName") or "", backdrop=url)
            except (KeyError, ValueError, TypeError, AttributeError, IndexError):
                continue


def music_feed(region, language):
    for market, lang in markets(region, language):
        for playlist in PLAYLISTS:
            try:
                url = f"https://music.apple.com/{market}/playlist/{playlist}?l={lang}"
                page = fetch(url, 6 << 20).decode()
                match = re.search('id="serialized-server-data">(.*?)</script>', page, re.S)
                if match:
                    items = {item["id"]: item for item in music_items(json.loads(match[1]))}
                    if items:
                        return dict(source="apple_music", kind="carousel", mediaType="music",
                                    items=list(items.values())[:32])
            except (ValueError, HTTPException, OSError, KeyError, IndexError, TypeError, AttributeError):
                continue
    raise ValueError("No Apple Music video artwork")


def artwork_feed(region, language):
    """Expose the catalog even when the playback extension is unavailable."""
    rows = catalog(region, language)
    if not rows:
        raise ValueError("No Apple TV catalog")
    items = []
    for row in rows:
        item = {k: row[k] for k in ("id", "name", "overview")}
        item["backdrop"] = row["poster"]
        if row.get("logo"):
            item["logo"] = row["logo"]
        items.append(item)
    return {"source": "apple", "kind": "carousel", "items": items}


def title_art(entry):
    # contentLogo is the title treatment. channelLogo and overlayArtwork are different assets.
    try:
        logo = entry["contentLogo"]
        w, h = int(logo["width"]), int(logo["height"])
        if w <= 0 or h <= 0:
            return None
        width = min(w, 700)
        return logo["template"].format(w=width, h=max(1, round(width*h/w)), f="png")
    except (KeyError, TypeError, ValueError, AttributeError, IndexError):
        return None


def parse(obj, market):
    if isinstance(obj, dict):
        for shelf in obj.get("shelves") or []:
            items = {}
            for entry in shelf.get("items") or []:
                try:
                    master = entry["videoUrl"]["wide"]
                    link = urlsplit(entry["segue"]["url"])
                    poster = entry["artwork"]["wide"]["template"].format(w=1920, h=1080, c="sr", f="jpg")
                    if (link.hostname != "tv.apple.com" or not re.fullmatch("/"+market+"/(show|movie)/[^/]+/umc[.]cmc[.][a-z0-9]+", link.path)
                            or urlsplit(master).hostname != "play-edge.itunes.apple.com"
                            or "cc="+market.upper() not in urlsplit(master).query.split("&")):
                        continue
                    key = link.path.split("/")[-1]
                    items[key] = dict(id=key, name=entry["title"], overview=entry.get("description") or "",
                                      master=master, poster=poster, logo=title_art(entry))
                except (KeyError, ValueError, TypeError, AttributeError):
                    continue
            if items:
                return list(items.values())[:10]
        obj = list(obj.values())
    if isinstance(obj, list):
        for child in obj:
            items = parse(child, market)
            if items:
                return items
    return []


def variants(master):
    lines = fetch(master).decode().splitlines()
    choices = []
    for line, url in zip(lines, lines[1:]):
        if not (line.startswith("#EXT-X-STREAM-INF:") and "RESOLUTION=1920x1080" in line
                and "VIDEO-RANGE=SDR" in line and "avc1." in line and "_video_" in url):
            continue
        rate = re.search(r"AVERAGE-BANDWIDTH=(\d+)", line)
        if rate:
            choices.append((abs(int(rate[1])-6500000), url))
    return list(dict.fromkeys(url for _, url in sorted(choices)))[:3]


def fragments(url):
    text = fetch(url).decode()
    if any(tag in text for tag in ("#EXT-X-KEY", "#EXT-X-BYTERANGE", "#EXT-X-DISCONTINUITY")) or "#EXT-X-ENDLIST" not in text:
        raise ValueError("Unsupported playlist")
    init = re.findall(r'#EXT-X-MAP:URI="([^"]+)"', text)
    parts = [s for s in text.splitlines() if s and not s.startswith("#")]
    if (len(init) != 1 or not 1 <= len(parts) <= 32 or len(parts) != text.count("#EXTINF:")
            or not all(re.fullmatch(r"[a-zA-Z0-9_.-]+[.](mp4|m4s)", s) for s in init+parts)):
        raise ValueError("Invalid video fragments")
    return [urljoin(url, s) for s in init+parts]


def validate(data, first):
    boxes = []
    offset = 0
    while offset + 8 <= len(data):
        size = int.from_bytes(data[offset:offset+4], "big")
        if size < 8:
            raise ValueError("Invalid box")
        boxes.append(data[offset+4:offset+8])
        offset += size
    required = (b"ftyp", b"moov") if first else (b"moof", b"mdat")
    if offset != len(data) or not all(tag in boxes for tag in required):
        raise ValueError("Truncated fragment")
    if first and (b"vide" not in data or any(t in data for t in (b"soun", b"encv", b"pssh"))):
        raise ValueError("Expected clear video only")


def store(directory, name, urls, stop, finalize=None):
    target = directory / name
    if target.is_file() and target.stat().st_size:
        return target.as_uri()
    with tempfile.TemporaryDirectory(dir=directory, prefix="partial-") as tmp:
        pending = Path(tmp) / name
        with pending.open("wb") as stream:
            for i, url in enumerate(urls):
                if stop.is_set():
                    raise InterruptedError()
                data = fetch(url, min(16 << 20, MAX_CLIP-stream.tell()))
                if name.endswith(".mp4"):
                    validate(data, i == 0)
                elif name.endswith(".png"):
                    if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xae\x42\x60\x82"):
                        raise ValueError("Invalid title PNG")
                elif not data.startswith(b"\xff\xd8"):
                    raise ValueError("Expected JPEG")
                stream.write(data)
        if finalize:
            pending = finalize(pending)
            if pending.stat().st_size > MAX_CLIP:
                raise ValueError("Oversized preview")
        if stop.is_set():
            raise InterruptedError()
        os.replace(pending, target)
    return target.as_uri()


def refresh(directory, region, language, publish, stop, finalize=None):
    directory.mkdir(parents=True, exist_ok=True)
    # A previous process may have quit mid-download. Never publish partial clips.
    for stale in directory.glob("partial-*"):
        if stale.is_dir() and not stale.is_symlink() and (stale.stat().st_mtime < time.time()-3600):
            shutil.rmtree(stale, ignore_errors=True)
    rows = catalog(region, language)
    if not rows:
        return
    ready = []
    for row in rows:
        if stop.is_set():
            return
        try:
            key = sha256(row["poster"].encode()).hexdigest()
            image = store(directory, key+".jpg", [row["poster"]], stop)
            item = {k: row[k] for k in ("id", "name", "overview")}
            item["backdrop"] = image
            if row.get("logo"):
                try:
                    key = sha256(row["logo"].encode()).hexdigest()
                    item["logo"] = store(directory, key+".png", [row["logo"]], stop)
                except (ValueError, HTTPException, OSError):
                    pass  # TitleMark can always show the localized name.
            ready.append((item, row))
        except (ValueError, HTTPException, OSError):
            continue
    if not ready:
        return

    def send():
        publish(dict(kind="carousel", source="apple", items=[dict(item) for item, _ in ready]))

    send()
    keep = {item.get(field) for item, _ in ready for field in ("backdrop", "logo")}
    for stale in directory.iterdir():
        if re.fullmatch(r"[a-f0-9]{64}[.](jpg|png)", stale.name) and stale.as_uri() not in keep:
            stale.unlink(missing_ok=True)
    files = sorted((f for f in directory.glob("*.mp4") if re.fullmatch(r"[a-f0-9]{64}[.]mp4", f.name)),
                   key=lambda f: f.stat().st_mtime)
    used = sum(f.stat().st_size for f in files)
    active = set()
    for item, row in ready:
        if stop.is_set():
            return
        try:
            choices = variants(row["master"])
        except (OSError, HTTPException, ValueError):
            continue
        for url in choices:
            if stop.is_set():
                return
            key = sha256(urlsplit(url).path.encode()).hexdigest()
            if finalize:
                key = sha256(("desktop:"+key+".mp4").encode()).hexdigest()
            path = directory / (key+".mp4")
            if not path.exists():
                while used + MAX_CLIP > LIMIT and files:
                    victim = files.pop(0)
                    if victim in active:
                        continue
                    size = victim.stat().st_size
                    try:
                        victim.unlink()
                        used -= size
                    except OSError:
                        pass
                if used + MAX_CLIP > LIMIT or shutil.disk_usage(directory).free < MAX_CLIP*2:
                    break
            try:
                item["preview"] = store(directory, path.name, fragments(url) if not path.exists() else [], stop, finalize)
                if path not in files and path not in active:
                    used += path.stat().st_size
                active.add(path)
                send()
                break
            except (OSError, HTTPException, ValueError):
                continue
