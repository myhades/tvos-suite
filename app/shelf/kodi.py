"""Build read-only, profile-local Kodi library shelves. Art URLs may contain Plex credentials."""
import base64
from contextlib import closing, nullcontext
from hashlib import sha256
from http.client import HTTPException
import os
from pathlib import Path
import re
import sqlite3
import tempfile
import time
from urllib.parse import urlsplit
from urllib.request import urlopen
from xml.etree import ElementTree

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
