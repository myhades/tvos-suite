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

from provider_webos import NATIVE, read_native
import provider_kodi
import provider_spotify

DATA = Path("/var/lib/tvos-suite")
SHELF_RETENTION = 7 * 86400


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


def read_custom(app_id, spec, data):
    if not isinstance(spec, dict):
        raise ValueError("Invalid provider")
    if spec.get("type") == "webos-film":
        layout = spec.get("layout", "sectioned")
        if layout not in ("sectioned", "carousel", "inset"):
            raise ValueError("Invalid film shelf layout")
        return read_native(app_id, layout, match_films=True)
    if provider_spotify.matches(app_id, spec):
        return provider_spotify.read(data, spec, http_json, atomic_write)
    if spec.get("type") == "json":
        feed = http_json(spec["url"])
        if not isinstance(feed, dict) or feed.get("kind") not in ("carousel", "sectioned", "inset"):
            raise ValueError("Unsupported Top Shelf content")
        field = "sections" if feed["kind"] == "sectioned" else "items"
        if not isinstance(feed.get(field), list):
            raise ValueError("No items")
        return feed
    raise ValueError("Unknown provider")


def cache_images(data, name, urls, partial=False):
    if not urls:
        return {}
    from concurrent.futures import ThreadPoolExecutor
    directory = data / name
    directory.mkdir(mode=0o750, exist_ok=True)
    if hasattr(os, "chown"):
        key = data / "tmdb.key"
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
            atomic_write(path, body, directory.stat().st_gid)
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
    groups = feed.get("sections", [])[:4] if feed.get("kind") == "sectioned" else [feed]
    limit = {"sectioned": 8, "inset": 4}.get(feed.get("kind"), 10)
    for group in groups:
        for item in group.get("items", [])[:limit]:
            for field in ("card", "largeCard", "backdrop", "logo"):
                if isinstance(item.get(field), str):
                    yield item, field


def cache_feed(data, feed, spotify):
    if feed.get("matchFilms"):
        return  # The launcher resolves these to localized TMDB images.
    fields = list(artwork_fields(feed))
    if spotify and not fields:
        raise ValueError("No usable Spotify cards")
    urls = dict.fromkeys(item[k] for item, k in fields if item[k].startswith("https://"))
    images = cache_images(data, "spotify-covers" if spotify else "shelf-covers", urls)
    for item, k in fields:
        if item[k] in images:
            item[k] = images[item[k]]


def prune(directory, active):
    for path in directory.glob("*"):
        if re.fullmatch(r"[a-f0-9]{64}(?:\.jpg|\.png)?", path.name) and path.resolve().as_uri() not in active:
            path.unlink()


def write_document(data, filename, doc):
    key = data / "tmdb.key"
    group = key.stat().st_gid if key.exists() else 5000
    atomic_write(data / filename, json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode(), group)


def update_cache(data, request):
    hours = request["hours"]
    if hours not in (2, 24, 72, 168, 720):
        raise ValueError("Invalid shelf lifetime")
    policy = data / "shelf-hours"
    if not policy.exists() or policy.read_text() != str(hours):
        atomic_write(policy, str(hours).encode())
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


def publish(data):
    policy = data / "shelf-hours"
    hours = policy.read_text().strip() if policy.exists() else ""
    retention = int(hours)*3600 if hours in ("2","24","72","168","720") else SHELF_RETENTION
    config_path = data / "shelf-providers.json"
    custom = json.loads(config_path.read_text()) if config_path.is_file() else {}
    if not isinstance(custom, dict):
        raise ValueError("Expected a map of application IDs to provider settings")
    provider_spotify.configure(data, custom)
    path = data / "shelf-content.json"
    old = json.loads(path.read_text()) if path.is_file() else {}
    apps = {}
    checked = {}
    now = int(time.time())
    # A changed endpoint must never inherit content from a previous provider.
    sources = {}
    for app_id in dict.fromkeys(list(NATIVE) + list(custom)):
        spec = custom.get(app_id)
        spotify = provider_spotify.matches(app_id, spec)
        source = hashlib.sha256(json.dumps(spec, sort_keys=True).encode()).hexdigest() if app_id in custom else ("kodi:2" if app_id == provider_kodi.APP else "webos")
        sources[app_id] = source
        try:
            if app_id in custom:
                apps[app_id] = read_custom(app_id, spec, data)
                apps[app_id]["source"] = "webos" if spec["type"] == "webos-film" else "custom"
            elif app_id == provider_kodi.APP:
                apps[app_id] = provider_kodi.kodi_shelf(data)
            else:
                apps[app_id] = read_native(app_id)
            cache_feed(data, apps[app_id], spotify)
            checked[app_id] = now
        except (ValueError, OSError, HTTPException, subprocess.SubprocessError, sqlite3.Error, KeyError, IndexError, TypeError):
            previous = old.get("checked", {}).get(app_id, 0)
            if (previous and now - previous <= retention and old.get("sources", {}).get(app_id) == source
                    and app_id in old.get("apps", {})):
                apps[app_id] = old["apps"][app_id]
                checked[app_id] = previous
            else:
                apps[app_id] = {"kind": "sectioned", "sections": []}
    doc = {"version": 1, "apps": apps, "sources": sources, "checked": checked}
    if doc != old:
        write_document(data, path.name, doc)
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
            media_writer(args.data, publish)
    except (OSError, ValueError, TypeError):
        sys.exit("Could not refresh Top Shelf content")
