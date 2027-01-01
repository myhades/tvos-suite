"""Kodi library shelves and explicit playback requests for the active profile."""
import base64
from contextlib import closing, nullcontext
from hashlib import sha256
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import socket
import sqlite3
import subprocess
import tempfile
import time
from urllib.parse import urlsplit
from urllib.request import urlopen
from xml.etree import ElementTree

DATA = Path("/var/lib/tvos-suite")
APP = "org.xbmc.kodi"
GROUP_SIZE = 8


def profile_dir():
    for base in ("/media/developer", "/media/cryptofs"):
        root = Path(base) / "apps/usr/palm/applications" / APP / ".kodi/userdata"
        if not root.is_dir():
            continue
        source = root / "profiles.xml"
        if source.is_file():
            profiles = ElementTree.parse(source).getroot()
            index = int(profiles.findtext("lastloaded", "0"))
            if index:
                entry = profiles.findall("profile")[index].findtext("directory", "")
                if not entry.startswith("profiles/") or ".." in Path(entry).parts:
                    raise ValueError("Unknown Kodi profile directory")
                return root / entry
        return root
    return None


def latest(directory, prefix):
    files = [p for p in directory.glob(prefix + "*.db") if re.fullmatch(prefix + r"[0-9]+", p.stem)]
    return max(files, key=lambda p: int(p.stem[len(prefix):]), default=None)


def database(path):
    return sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True, timeout=2)


def poster_bytes(url, profile, textures, deadline):
    if textures:
        row = textures.execute("SELECT cachedurl FROM texture WHERE url=? LIMIT 1", (url,)).fetchone()
        if row:
            relative = Path(row[0])
            if not relative.is_absolute() and ".." not in relative.parts:
                path = profile / "Thumbnails" / relative
                if path.is_file() and path.stat().st_size <= 8*1024*1024:
                    return path.read_bytes()
    remaining = deadline - time.monotonic()
    if remaining > 0 and urlsplit(url).scheme in ("http", "https"):
        with urlopen(url, timeout=min(3, remaining)) as response:
            return response.read(8*1024*1024 + 1)
    return b""


def library_db(profile):
    return latest(profile / "Database", "MyVideos")


def play_token(profile, kind, play_id, filename, resume):
    parts = (str(profile), kind, str(play_id), filename, str(resume))
    return sha256("\0".join(parts).encode()).hexdigest()[:32]


def grouped_rows(db, resume, plex):
    # PKC stores Other Videos in Kodi's movie table, with a personal-media agent GUID.
    # Native Kodi entries have no Plex mapping. Require a recognized catalogue ID for those.
    branches = []
    for series in (False, True):
        base = "episode e JOIN tvshow t ON t.idShow=e.idShow" if series else "movie t"
        kind, column, record = ("tvshow", "t.idShow", "e") if series else ("movie", "t.idMovie", "t")
        catalog = f"""EXISTS (SELECT 1 FROM uniqueid u WHERE u.media_type='{kind}' AND u.media_id={column}
                      AND ((u.type='imdb' AND u.value GLOB 'tt[0-9]*' AND substr(u.value,3) NOT GLOB '*[^0-9]*')
                      OR (u.type IN ('tmdb','tvdb') AND u.value GLOB '[0-9]*' AND u.value NOT GLOB '*[^0-9]*')))"""
        if plex:
            pk = "show" if series else "movie"
            base += f" LEFT JOIN pkc.{pk} p ON p.kodi_id={column} LEFT JOIN pkc.sections s ON s.section_id=p.section_id"
            # A mapped show library already has a dedicated series type. Movies need a film agent.
            mapped = "1" if series else """(p.plex_guid LIKE 'plex://movie/%'
                       OR p.plex_guid LIKE 'com.plexapp.agents.imdb://%'
                       OR p.plex_guid LIKE 'com.plexapp.agents.themoviedb://%')"""
            catalog = f"""((p.plex_id IS NULL AND {catalog}) OR (s.plex_type='{pk}'
                      AND lower(coalesce(p.plex_guid,'')) NOT LIKE '%agents.none:%'
                      AND ({mapped} OR {catalog})))"""
        play = "e.idEpisode" if series else column
        season, episode = ("e.c12", "e.c13") if series else ("NULL", "NULL")
        branches.append(f"""SELECT '{kind}' AS kind, {column} AS library_id, {play} AS play_id,
                            t.c00 AS title, {record}.idFile AS file_id, {season} AS season,
                            {episode} AS episode FROM {base} WHERE {catalog}""")
    progress = "b.timeInSeconds * 1.0 / b.totalTimeInSeconds" if resume else "NULL"
    stamp = "coalesce(nullif(f.lastPlayed,''),f.dateAdded)" if resume else "f.dateAdded"
    bookmark = ("JOIN bookmark b ON b.idFile=f.idFile AND b.type=1 AND b.timeInSeconds>0 "
                "AND b.totalTimeInSeconds>b.timeInSeconds" if resume else "")
    return db.execute(f"""WITH works AS ({" UNION ALL ".join(branches)})
        SELECT w.kind, w.library_id, w.play_id, w.title, a.url, {progress}, w.season, w.episode, f.strFilename
        FROM works w JOIN files f ON f.idFile=w.file_id {bookmark}
        JOIN art a ON a.media_type=w.kind AND a.media_id=w.library_id AND a.type='poster'
        WHERE w.title<>'' AND a.url<>'' ORDER BY {stamp} DESC, f.idFile DESC, w.play_id DESC""")


def kodi_shelf(data=None, profile=None):
    # In preview mode return image bytes inline to SSH, never the server address or its credentials.
    feed = {"kind":"sectioned", "mediaType":"library", "source":"kodi", "sections":[]}
    profile = profile or profile_dir()
    video = profile and library_db(profile)
    if not video:
        return feed
    texture = latest(profile / "Database", "Textures")
    memo = {}
    deadline = time.monotonic() + 20
    if data is not None:
        directory = data / "kodi-posters"
        directory.mkdir(parents=True, exist_ok=True)
    def picture(url):
        key = sha256(url.encode()).hexdigest()
        if key in memo:
            return memo[key]
        if data is not None:
            for suffix in (".jpg", ".png"):
                cached = directory / (key + suffix)
                if cached.is_file() and cached.stat().st_size:
                    memo[key] = cached.as_uri()
                    return memo[key]
        try:
            raw = poster_bytes(url, profile, textures, deadline)
        except (OSError, ValueError, HTTPException):
            raw = b""
        mime = "jpeg" if raw.startswith(b"\xff\xd8\xff") else "png" if raw.startswith(b"\x89PNG") else ""
        if not mime or len(raw)>8*1024*1024:
            memo[key] = None
        elif data is not None:
            dest = directory / (key + (".jpg" if mime == "jpeg" else ".png"))
            with tempfile.NamedTemporaryFile(dir=directory, delete=False) as f:
                f.write(raw)
            try:
                os.chmod(f.name, 0o644)
                os.replace(f.name, dest)
            finally:
                if os.path.exists(f.name):
                    os.unlink(f.name)
            memo[key] = dest.as_uri()
        else:
            memo[key] = "data:image/" + mime + ";base64," + base64.b64encode(raw).decode("ascii")
        return memo[key]
    with closing(database(video)) as db, (closing(database(texture)) if texture else nullcontext(None)) as textures:
        plex = profile / "Database" / "plex.db"
        has_plex = plex.is_file()
        if has_plex:
            db.execute("ATTACH DATABASE ? AS pkc", (plex.resolve().as_uri() + "?mode=ro",))
        for group, label, resume in (("resume", "Continue Watching", True), ("added", "Recently Added", False)):
            items, seen = [], set()
            for kind, ident, play_id, name, url, progress, season, episode, filename in grouped_rows(db, resume, has_plex):
                work = (kind, ident)
                if work in seen:
                    continue
                seen.add(work)
                card = picture(url)
                if not card:
                    continue
                play_kind = "episode" if kind == "tvshow" else "movie"
                if season is not None and episode is not None:
                    name += " · S%s E%s" % (season, episode)
                token = play_token(profile, play_kind, play_id, filename, resume)
                item = {"id": kind + ":" + str(ident), "name": name, "card": card, "shape": "poster",
                        "playAction": {"kodiToken": token, "kind": play_kind, "id": play_id, "resume": resume}}
                if progress is not None:
                    item["playbackProgress"] = progress
                items.append(item)
                if len(items) == GROUP_SIZE:
                    break
            if items:
                feed["sections"].append({"id":group, "titleKey":label, "items":items})
    if memo and not feed["sections"]:
        raise OSError("Kodi posters temporarily unavailable")
    return feed


def luna(method, params):
    master, slave = os.openpty()
    try:
        result = subprocess.check_output(["luna-send", "-n", "1", "luna://" + method, json.dumps(params)],
                                         stdin=slave, timeout=4, stderr=subprocess.DEVNULL)
        return json.loads(result)
    finally:
        os.close(master)
        os.close(slave)


def rpc(port, method, params=None):
    request = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}
    with socket.create_connection(("127.0.0.1", port), timeout=2) as connection:
        connection.sendall(json.dumps(request).encode() + b"\n")
        buffer = bytearray()
        decoder = json.JSONDecoder()
        deadline = time.monotonic() + 4
        while len(buffer) < 1024 * 1024 and time.monotonic() < deadline:
            chunk = connection.recv(8192)
            if not chunk:
                break
            buffer.extend(chunk)
            while buffer.strip():
                try:
                    text = buffer.decode().lstrip()
                    reply, end = decoder.raw_decode(text)
                except (ValueError, UnicodeDecodeError):
                    break
                if reply.get("id") == 1:
                    if "result" not in reply:
                        raise ValueError("Kodi rejected the playback request")
                    return reply["result"]
                buffer = bytearray(text[end:].encode())
    raise OSError("No Kodi response")


def rpc_port(profile):
    settings = profile / "advancedsettings.xml"
    return int(ElementTree.parse(settings).findtext("jsonrpc/tcpport", "9090")) if settings.is_file() else 9090


def validate(action, profile):
    kind = action.get("kind")
    ident = action.get("id")
    resume = action.get("resume")
    if kind not in ("movie", "episode") or type(ident) is not int or ident < 1 or type(resume) is not bool:
        raise ValueError("Invalid library item")
    column = "idMovie" if kind == "movie" else "idEpisode"
    with closing(database(library_db(profile))) as db:
        row = db.execute(f"SELECT f.strFilename FROM {kind} t JOIN files f ON f.idFile=t.idFile "
                         f"WHERE t.{column}=?", (ident,)).fetchone()
    if not row or play_token(profile, kind, ident, row[0], resume) != action.get("kodiToken"):
        raise ValueError("The library item has changed")


def start_playback(action):
    profile = profile_dir()
    if not profile or not library_db(profile):
        raise ValueError("No current library")
    validate(action, profile)
    port = rpc_port(profile)
    deadline = time.monotonic() + 40
    while time.monotonic() < deadline:
        foreground = luna("com.webos.applicationManager/getForegroundAppInfo", {}).get("appId")
        if foreground == APP:
            try:
                if rpc(port, "JSONRPC.Ping") == "pong":
                    break
            except OSError:
                pass
        elif foreground:
            return "cancelled"
        time.sleep(0.4)
    else:
        raise OSError("Kodi did not become ready")
    if profile_dir() != profile:
        raise ValueError("The Kodi profile has changed")
    # Player.Open is deliberately issued once. Retrying a lost acknowledgement can restart playback.
    result = rpc(port, "Player.Open", {"item": {action["kind"] + "id": action["id"]},
                                       "options": {"resume": action["resume"]}})
    if result != "OK":
        raise ValueError("Kodi declined the library item")
    deadline = time.monotonic() + 22
    while time.monotonic() < deadline:
        for player in rpc(port, "Player.GetActivePlayers"):
            if player.get("type") == "video":
                item = rpc(port, "Player.GetItem", {"playerid": player["playerid"]}).get("item", {})
                if (item.get("type"), item.get("id")) == (action["kind"], action["id"]):
                    return "playing"
        if luna("com.webos.applicationManager/getForegroundAppInfo", {}).get("appId") != APP:
            return "cancelled"
        time.sleep(0.5)
    raise OSError("The requested item did not start")


def handle(request, data=DATA):
    match = re.fullmatch(r"([0-9]{13}):([0-9a-f]{32})", request)
    if not match or not 0 <= time.time() - int(match[1]) / 1000 <= 20:
        return
    status = data / "kodi-play.status"
    if status.exists() and status.read_text().split()[0:1] == [request]:
        return

    def report(state):
        temp = status.with_suffix(".tmp")
        temp.write_text(request + " " + state)
        temp.replace(status)

    report("starting")
    try:
        feed = json.loads((data / "shelf-content.json").read_text())["apps"][APP]
        action = next(item["playAction"] for group in feed.get("sections", [feed]) for item in group["items"]
                      if item.get("playAction", {}).get("kodiToken") == match[2])
        state = start_playback(action)
    except Exception:
        state = "failed"
    report(state)


def handle_foreground(data=DATA):
    settings = luna("com.webos.settingsservice/getSystemSettings",
                    {"app_id": "io.github.myhades.tvossuite", "category": "tvos-suite", "keys": ["kodiPlay"]})
    request = settings.get("settings", {}).get("kodiPlay")
    if isinstance(request, str):
        handle(request, data)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--play", action="store_true", required=True, help="Handle the pending foreground request")
    parser.parse_args()
    handle_foreground()
