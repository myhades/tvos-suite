"""Spotify library, recently played albums and playlist adaptation."""
import json
import os
import time
from urllib.request import Request, urlopen

APP = "spotify-beehive"
SPOTIFY_SCOPES = "user-read-recently-played user-library-read playlist-read-private"


def spotify_session(data, http_json, atomic_write, pairing=None):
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
        feed = spotify_shelf(updated["access_token"], http_json)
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


def spotify_shelf(token, http_json, groups=SPOTIFY_GROUPS):
    sections = []
    for group in groups:
        section = spotify_section(http_json(SPOTIFY_API + group[2], token), group)
        if section["items"]:
            sections.append(section)
    return {"kind": "sectioned", "mediaType": "music", "source": "custom", "sections": sections}


def configure(data, custom):
    if (data / "spotify-session.json").is_file():
        session = json.loads((data / "spotify-session.json").read_text())
        custom.setdefault(APP, {"type": "spotify-library"})
        if session.get("cache_id"):
            custom[APP]["cache_id"] = session["cache_id"]


def matches(app_id, spec):
    return app_id == APP and isinstance(spec, dict) and spec.get("type") in (
        "spotify-library", "spotify-recent-albums")


def read(data, spec, http_json, atomic_write):
    token = (spotify_session(data, http_json, atomic_write) if (data / "spotify-session.json").is_file()
             else (data / "spotify-access.token").read_text().strip())
    groups = SPOTIFY_GROUPS[:1] if spec["type"] == "spotify-recent-albums" else SPOTIFY_GROUPS
    return spotify_shelf(token, http_json, groups)
