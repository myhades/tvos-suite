"""Handle an explicit Top Shelf play request on the TV, including a cold Kodi start."""
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import time
from contextlib import closing
from xml.etree import ElementTree

from kodi import APP, database, library_db, play_token, profile_dir

DATA = Path("/var/lib/tvos-suite")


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
        action = next(item["playAction"] for group in feed["sections"] for item in group["items"]
                      if item.get("playAction", {}).get("kodiToken") == match[2])
        state = start_playback(action)
    except Exception:
        state = "failed"
    report(state)


def handle_foreground(data=DATA):
    settings = luna("com.webos.settingsservice/getSystemSettings",
                    {"app_id": "com.myhades.tvossuite", "category": "tvos-suite", "keys": ["kodiPlay"]})
    request = settings.get("settings", {}).get("kodiPlay")
    if isinstance(request, str):
        handle(request, data)


if __name__ == "__main__":
    handle_foreground()
