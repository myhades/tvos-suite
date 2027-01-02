"""Coordinate Top Shelf providers, HTTP requests and cache publication."""
import argparse
import hashlib
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlparse
from urllib.request import Request, urlopen

from provider_webos import read_native
import adapters
import converters
import provider_kodi
import provider_spotify

DATA = Path("/var/lib/tvos-suite")
LIBRARY = Path("/media/internal/tvos_suite")
DEFAULT_RETENTION_HOURS = 168


def atomic_write(path, payload, group=None):
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
            tmp = Path(out.name)
            out.write(payload)
        if group is not None:
            if hasattr(os, "chown"):
                os.chown(tmp, -1, group)
            os.chmod(tmp, 0o640)
        os.replace(tmp, path)
    finally:
        if tmp and tmp.exists():
            tmp.unlink()


def http_json(url, token=None):
    if urlparse(url).scheme != "https":
        raise ValueError("Expected HTTPS")
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    # Do not forward a bearer token across an HTTP redirect.
    if token:
        from urllib.request import HTTPRedirectHandler, build_opener
        class NoRedirect(HTTPRedirectHandler):
            def redirect_request(self, *args):
                return None
        opener = build_opener(NoRedirect).open
    else:
        opener = urlopen
    with opener(Request(url, headers=headers), timeout=6) as result:
        raw = result.read(2_000_001)
        if len(raw) > 2_000_000:
            raise ValueError("Feed too large")
        return json.loads(raw.decode("utf-8"))


FEED_ERRORS = (ValueError, OSError, HTTPException, subprocess.SubprocessError, sqlite3.Error,
               KeyError, IndexError, TypeError, AttributeError, RecursionError)


def prepare(library, app_id, rule, data=None):
    """Include converter dependencies in the cache identity, never credentials."""
    if not rule.get("enabled", True):
        return []
    sources = []
    for field in ("source", "fallback"):
        if field not in rule:
            continue
        spec = dict(rule[field])
        name = spec["converter"]
        try:
            if name in ("static", "json", "local") or name.startswith("user:"):
                spec["definition"] = converters.resolve(library, app_id, spec)
            elif name == "spotify" and data and (data / "spotify-session.json").is_file():
                spec["cache_id"] = json.loads((data / "spotify-session.json").read_bytes()).get("cache_id")
        except FEED_ERRORS:
            spec["unavailable"] = True
        sources.append(spec)
    return sources


def read_custom(app_id, spec, data):
    name = spec["converter"]
    if name in ("apple_tv", "apple_music"):
        from provider_apple import artwork_feed, music_feed
        from provider_webos import media_locale
        return (music_feed if name == "apple_music" else artwork_feed)(*media_locale())
    if name == "kodi" and app_id == provider_kodi.APP:
        return provider_kodi.kodi_shelf(data)
    if name == "webos":
        return read_native(app_id, match_films=spec.get("enrichment") == "tmdb")
    if name == "spotify" and app_id == provider_spotify.APP:
        return provider_spotify.read(data, http_json, atomic_write)
    raise ValueError("Provider unavailable")


def usable_rows(feed, matching=False):
    """Do not spend a visible slot on an item the launcher cannot display."""
    def usable(item):
        if not item.get("id"):
            return False
        if matching:
            return item.get("name") or item.get("imdbId") or item.get("tmdbMatch")
        return item.get("card") or item.get("backdrop")

    def rows(group):
        return dict(group, items=[item for item in group["items"] if usable(item)])

    if "sections" in feed:
        groups = [rows(g) for g in feed["sections"]]
        return dict(feed, sections=[g for g in groups if g["items"]])
    return rows(feed)


def render(library, app_id, sources, view, read, fetch, data=None):
    if not sources:
        return adapters.OFF
    deferred = None
    for i, spec in enumerate(sources):
        try:
            if spec.get("unavailable"):
                raise ValueError("Missing converter")
            if spec["converter"] == "tmdb":
                feed = {"source": "tmdb", "presentation": view, "items": []}
            else:
                raw = (converters.feed(library / "apps" / app_id, spec["definition"], fetch)
                       if "definition" in spec else read(spec))
                matching = spec.get("enrichment") == "tmdb"
                feed = adapters.project(usable_rows(raw, matching), view)
                if matching:
                    feed["matchFilms"] = True
                elif data is not None:
                    feed = cache_feed(data, feed, spec["converter"] == "spotify")
                if not any(g["items"] for g in feed.get("sections", [feed])):
                    if i + 1 < len(sources):
                        continue
                    return deferred or adapters.EMPTY
            if deferred is not None:
                return dict(deferred, fallback=feed)
            # TMDB resolves in QML. Keep a backup for an empty result without losing match candidates.
            if i + 1 < len(sources) and (feed.get("matchFilms") or feed.get("source") == "tmdb"):
                deferred = feed
            else:
                return feed
        except FEED_ERRORS:
            if deferred is not None:
                return deferred
            if i + 1 == len(sources):
                raise


def cache_images(data, name, urls, partial=False):
    if not urls:
        return {}
    from concurrent.futures import ThreadPoolExecutor
    directory = data / name
    directory.mkdir(mode=0o750, parents=True, exist_ok=True)
    if hasattr(os, "chown") and data == DATA:
        key = LIBRARY / "config/tmdb.key"
        os.chown(directory, -1, key.stat().st_gid if key.exists() else 5000)

    def download(url):
        path = directory / hashlib.sha256(url.encode()).hexdigest()
        if not path.exists():
            with urlopen(url, timeout=8) as response:
                body = response.read(12_000_001)
                size = response.headers.get("Content-Length")
                if (len(body) > 12_000_000 or (size and len(body) != int(size))
                        or not body.startswith((b"\xff\xd8\xff", b"\x89PNG", b"RIFF"))):
                    raise ValueError("Invalid shelf image")
            atomic_write(path, body, directory.stat().st_gid if data == DATA else None)
        return path.resolve().as_uri()

    def fetch(url):
        try:
            return download(url)
        except (ValueError, OSError, HTTPException):
            if not partial:
                raise
            return None

    with ThreadPoolExecutor(max_workers=4) as pool:
        return {url: path for url, path in zip(urls, pool.map(fetch, urls)) if path}


def artwork_fields(feed):
    if "fallback" in feed:
        yield from artwork_fields(feed["fallback"])
    groups = feed.get("sections", [])[:4] if feed.get("kind") == "sectioned" else [feed]
    limit = {"sectioned": 8, "inset": 4}.get(feed.get("kind"), 10)
    for group in groups:
        for item in group.get("items", [])[:limit]:
            for field in ("card", "largeCard", "backdrop", "logo"):
                if isinstance(item.get(field), str):
                    yield item, field


def cache_feed(data, feed, spotify):
    fields = list(artwork_fields(feed))
    if spotify and not fields:
        raise ValueError("No usable Spotify cards")
    urls = dict.fromkeys(item[k] for item, k in fields if item[k].startswith("https://"))
    if not urls:
        return feed
    images = cache_images(data, "spotify-covers" if spotify else "shelf-covers", urls, partial=True)
    for item, k in fields:
        if item[k] in images:
            item[k] = images[item[k]]
        elif item[k] in urls:
            del item[k]
    if len(images) < len(urls):
        feed = usable_rows(feed)
        if not any(g["items"] for g in feed.get("sections", [feed])):
            raise ValueError("No shelf artwork available")
    return feed


def prune(directory, active):
    for path in directory.glob("*"):
        if re.fullmatch(r"[a-f0-9]{64}(?:\.jpg|\.png)?", path.name) and path.resolve().as_uri() not in active:
            path.unlink()


def write_document(data, filename, doc):
    key = LIBRARY / "config/tmdb.key"
    group = key.stat().st_gid if key.exists() else 5000
    atomic_write(data / filename, json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode(), group)


def update_cache(data, request):
    urls = {"https://image.tmdb.org/t/p/" + path for path in request["images"][:256]
            if re.fullmatch(r"(?:original|w1280)/[a-zA-Z0-9_-]+\.(?:png|jpg|webp)", path)}
    images = cache_images(data, "shelf-tmdb", urls, partial=True)
    index = data / "shelf-images.json"
    if not index.exists() or images != json.loads(index.read_text()):
        write_document(data, index.name, images)
    prune(data / "shelf-tmdb", set(images.values()))


def media_writer(data, fn, *args):
    # A clear takes the exclusive lock. Providers can run alongside each other.
    if sys.platform != "linux":
        return fn(data, *args)
    import fcntl
    with (data / ".media.lock").open("ab") as lock:
        fcntl.flock(lock, fcntl.LOCK_SH)
        return fn(data, *args)


def watch_cache(data):
    for line in sys.stdin:
        try:
            value = json.loads(line).get("settings", {}).get("shelfCache")
            if value:
                media_writer(data, update_cache, json.loads(value))
        except (ValueError, OSError, TypeError, KeyError, AttributeError):
            continue


def publish(data, changed=None):
    rules = adapters.load(LIBRARY)
    path = data / "shelf-content.json"
    old = json.loads(path.read_text()) if path.is_file() else {}
    apps = {}
    checked = {}
    now = int(time.time())
    # A changed endpoint must never inherit content from a previous provider.
    sources = {}
    for app_id, rule in rules.items():
        hours = rule.get("cache", {}).get("retention_hours", DEFAULT_RETENTION_HOURS)
        choices = prepare(LIBRARY, app_id, rule, data)
        view = rule.get("presentation", {})
        custom = rule is not adapters.DEFAULTS.get(app_id)
        source = hashlib.sha256(json.dumps([choices, view, custom], sort_keys=True).encode()).hexdigest()
        sources[app_id] = source
        if (not adapters.affected(app_id, rule, changed) and old.get("sources", {}).get(app_id) == source
                and app_id in old.get("apps", {})):
            apps[app_id] = old["apps"][app_id]
            if app_id in old.get("checked", {}):
                checked[app_id] = old["checked"][app_id]
            continue
        try:
            feed = render(LIBRARY, app_id, choices, view, lambda spec: read_custom(app_id, spec, data), http_json, data)
            if custom and feed.get("matchFilms"):
                feed["customAdapter"] = True
            apps[app_id] = feed
            checked[app_id] = now
        except FEED_ERRORS:
            previous = old.get("checked", {}).get(app_id, 0)
            local = any("file" in s.get("definition", {}).get("request", {}) for s in choices)
            if (not local and previous and now - previous <= hours * 3600 and old.get("sources", {}).get(app_id) == source
                    and app_id in old.get("apps", {})):
                apps[app_id] = old["apps"][app_id]
                checked[app_id] = previous
            else:
                apps[app_id] = adapters.EMPTY
        if "cache" in rule or "retentionHours" in apps[app_id]:
            apps[app_id] = dict(apps[app_id], retentionHours=hours)
    doc = {"version": 1, "apps": apps, "sources": sources, "checked": checked}
    if doc != old:
        write_document(data, path.name, doc)
    prune_artwork(data, apps)


def prune_artwork(data, apps):
    active = {item[k] for feed in apps.values() for item, k in artwork_fields(feed)}
    for directory in ("spotify-covers", "shelf-covers", "kodi-posters"):
        prune(data / directory, active)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=DATA)
    parser.add_argument("--watch-cache", action="store_true")
    args = parser.parse_args()
    try:
        if args.watch_cache:
            watch_cache(args.data)
        else:
            media_writer(args.data, publish, json.loads(os.getenv("TVOS_SUITE_SHELF_CHANGED", "null")))
    except (OSError, ValueError, TypeError):
        sys.exit("Could not refresh Top Shelf content")
