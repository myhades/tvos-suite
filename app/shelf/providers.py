"""Adapt LG content cards and custom HTTP feeds to tvos-suite's Top Shelf document."""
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
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlparse
from urllib.request import Request, urlopen

NATIVE = {"netflix": "carousel", "amazon": "sectioned", "com.disney.disneyplus-prod": "carousel",
          "youtube.leanback.v4": "sectioned", "com.apple.appletv": "carousel", "spotify-beehive": "sectioned", "org.xbmc.kodi": "sectioned"}
DATA = Path("/var/lib/tvos-suite")
SHELF_RETENTION = 7 * 86400


FILM_APPS = {"netflix", "amazon", "com.disney.disneyplus-prod", "com.apple.appletv"}
KODI = "org.xbmc.kodi"


def native_feed(app_id, cards, layout=None, match_films=False):
    layout = layout or NATIVE[app_id]
    match_films = match_films or app_id in FILM_APPS
    groups = {}
    ordered = []
    for card in cards:
        if card.get("type") != "content":
            continue
        title = card.get("titleText")
        image = card.get("image") or {}
        if not title or (not match_films and not image.get("url")):
            continue
        group = card.get("category") or ""
        group_id = str(card.get("shelfId") or group)
        click = card.get("onClick") or {}
        catalog = card.get("catalog") or {}
        if isinstance(catalog, str):
            try:
                catalog = json.loads(catalog)
            except ValueError:
                catalog = {}
        if not isinstance(catalog, dict):
            catalog = {}
        item = {"id": str(card.get("contentId") or title), "name": title}
        if not match_films:
            item["card"] = image["url"]
            larger = card.get("image_4k")
            if isinstance(larger, dict) and larger.get("url"):
                item["largeCard"] = larger["url"]
        if click.get("targetAppId") == app_id and isinstance(click.get("contentId"), str) and click["contentId"]:
            target = click["contentId"]
            item["displayAction"] = {"contentTarget": target}
            params = parse_qs(target.partition("?")[2] if "?" in target and "=" not in target.split("?")[0] else target)
            if app_id == "netflix":
                ids = params.get("m", [])
                if len(ids) == 1 and re.fullmatch(r"[0-9]{5,12}", ids[0]):
                    item["netflixId"] = ids[0]
            if app_id == "amazon" and params.get("gti"):
                item["providerId"] = params["gti"][0]
            kind = (params.get("programType") or [None])[0]
            if kind in ("movie", "series"):
                item["workType"] = "tv" if kind == "series" else "movie"
        if catalog.get("season_number") and isinstance(catalog.get("title"), str):
            item["seriesTitle"] = catalog["title"]
        if re.fullmatch(r"tt[0-9]+", str(catalog.get("imdb_id", ""))):
            item["imdbId"] = catalog["imdb_id"]
        for key, field in [("release_year", "year"), ("season_number", "season")]:
            if catalog.get(key) is not None:
                item[field] = catalog[key]
        if layout != "sectioned":
            item["groupTitle"] = group
            item["groupId"] = group_id
            ordered.append(item)
        groups.setdefault(group_id, {"id": group_id, "title": group, "items": []})["items"].append(item)
    if layout == "sectioned":
        return {"kind": "sectioned", "sections": list(groups.values())}
    if layout == "carousel":
        return {"kind": layout, "style": "details", "items": ordered}
    return {"kind": layout, "items": ordered}


SPOTIFY_SCOPES = "user-read-recently-played user-library-read playlist-read-private"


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


def spotify_session(data, pairing=None):
    """Keep the PKCE grant outside the launcher-readable shelf cache."""
    from urllib.parse import urlencode
    path = data / "spotify-session.json"
    session = pairing if pairing is not None else json.loads(path.read_text())
    now = int(time.time())
    if pairing is None and 90 < session.get("expires_at", 0) - now <= 3600:
        return session["access_token"]
    body = urlencode(dict(grant_type="refresh_token", client_id=session["client_id"],
                          refresh_token=session["refresh_token"], scope=SPOTIFY_SCOPES)).encode()
    with urlopen(Request("https://accounts.spotify.com/api/token", data=body), timeout=12) as response:
        grant = json.load(response)
    if set(grant["scope"].split()) != set(SPOTIFY_SCOPES.split()):
        raise ValueError("Unexpected Spotify permissions")
    updated = dict(client_id=session["client_id"], access_token=grant["access_token"],
                   refresh_token=grant.get("refresh_token") or session["refresh_token"],
                   expires_at=now + int(grant["expires_in"]))
    if pairing is not None or "cache_id" in session:
        updated["cache_id"] = os.urandom(16).hex() if pairing is not None else session["cache_id"]
    if pairing is not None:
        feed = spotify_shelf(updated["access_token"])
        print({s["id"]: len(s["items"]) for s in feed["sections"]}, flush=True)
    atomic_write(path, json.dumps(updated).encode())
    return updated["access_token"]


SPOTIFY_API = "https://api.spotify.com/v1/"
SPOTIFY_GROUPS = (
    ("recent-albums", "Recently Played", "me/player/recently-played?limit=50", ("track", "album"), "album"),
    ("saved-albums", "Saved Albums", "me/albums?limit=50", ("album",), "album"),
    ("playlists", "Playlists", "me/playlists?limit=50", (), "playlist"),
)


def spotify_section(response, group):
    group_id, title, _, path, kind = group
    seen = set()
    items = []
    if not isinstance(response.get("items"), list):
        raise ValueError("Invalid Spotify collection")
    for obj in response["items"]:
        for field in path:
            obj = obj.get(field) if isinstance(obj, dict) else None
        if not isinstance(obj, dict):
            continue
        uri, name = obj.get("uri"), obj.get("name")
        if not isinstance(uri, str) or not uri.startswith("spotify:" + kind + ":") or uri in seen or not name:
            continue
        # Spotify orders cover images widest first. Some unavailable items have no cover.
        card = next((im["url"] for im in obj.get("images") or [] if isinstance(im, dict)
                     and isinstance(im.get("url"), str) and im["url"].startswith("https://")), None)
        if not card:
            continue
        seen.add(uri)
        items.append({"id": uri, "name": name, "card": card, "shape": "square",
                      "displayAction": {"contentTarget": uri}})
        if len(items) == 8:
            break
    return {"id": group_id, "titleKey": title, "items": items}


def spotify_shelf(token, groups=SPOTIFY_GROUPS):
    sections = []
    for group in groups:
        section = spotify_section(http_json(SPOTIFY_API + group[2], token), group)
        if section["items"]:
            sections.append(section)
    return {"kind": "sectioned", "mediaType": "music", "source": "custom", "sections": sections}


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


def read_native(app_id, layout=None, match_films=False):
    # luna-send exits without a reply on this firmware if a background helper inherits EOF on stdin.
    master, slave = os.openpty()
    try:
        process = subprocess.run(["luna-send", "-n", "1", "luna://com.webos.applicationManager/getContents",
                                  json.dumps({"launchPointId": app_id + "_default"})],
                                 stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5, check=True)
    finally:
        os.close(slave)
        os.close(master)
    result = json.loads(process.stdout)
    if result.get("returnValue") is not True or not isinstance(result.get("contents"), list):
        raise ValueError("No content reply")
    feed = native_feed(app_id, result["contents"], layout, match_films)
    feed["source"] = "webos"
    if match_films or app_id in FILM_APPS:
        feed["matchFilms"] = True
    return feed


def read_custom(app_id, spec, data):
    if not isinstance(spec, dict):
        raise ValueError("Invalid provider")
    if spec.get("type") == "webos-film":
        layout = spec.get("layout", "sectioned")
        if layout not in ("sectioned", "carousel", "inset"):
            raise ValueError("Invalid film shelf layout")
        return read_native(app_id, layout, match_films=True)
    if spec.get("type") in ("spotify-recent-albums", "spotify-library") and app_id == "spotify-beehive":
        token = (spotify_session(data) if (data / "spotify-session.json").is_file()
                 else (data / "spotify-access.token").read_text().strip())
        groups = SPOTIFY_GROUPS[:1] if spec["type"] == "spotify-recent-albums" else SPOTIFY_GROUPS
        return spotify_shelf(token, groups)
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
    if (data / "spotify-session.json").is_file():
        session = json.loads((data / "spotify-session.json").read_text())
        custom.setdefault("spotify-beehive", {"type": "spotify-library"})
        if session.get("cache_id"):
            custom["spotify-beehive"]["cache_id"] = session["cache_id"]
    path = data / "shelf-content.json"
    old = json.loads(path.read_text()) if path.is_file() else {}
    apps = {}
    checked = {}
    now = int(time.time())
    # A changed endpoint must never inherit content from a previous provider.
    sources = {}
    for app_id in dict.fromkeys(list(NATIVE) + list(custom)):
        spec = custom.get(app_id)
        spotify = app_id == "spotify-beehive" and isinstance(spec, dict) and spec.get("type") in (
            "spotify-library", "spotify-recent-albums")
        source = hashlib.sha256(json.dumps(spec, sort_keys=True).encode()).hexdigest() if app_id in custom else ("kodi:2" if app_id == KODI else "webos")
        sources[app_id] = source
        try:
            if app_id in custom:
                apps[app_id] = read_custom(app_id, spec, data)
                apps[app_id]["source"] = "webos" if spec["type"] == "webos-film" else "custom"
            elif app_id == KODI:
                from kodi import kodi_shelf
                apps[app_id] = kodi_shelf(data)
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
