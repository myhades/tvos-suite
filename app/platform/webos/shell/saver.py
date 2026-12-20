"""Prepare a saver from an external card without stealing resumed playback."""
from contextlib import closing
import json
import sqlite3
import subprocess
import time

from app_frames import CACHE, call, publish
from cards import RUNNING, external, launch, primary_card, safe_sample
from selection import APP, STATE
from remote import DB
import saver_policy
from saver_policy import POWER, WINDOWS


def saver_settings():
    try:
        with closing(sqlite3.connect(DB.as_uri()+"?mode=ro", uri=True, timeout=.025)) as connection:
            row = connection.execute("SELECT v FROM kv WHERE k='prefs'").fetchone()
        prefs = json.loads(row[0]) if row else {}
        minutes = prefs.get("saverMinutes", 2)
        return (minutes * 60 if type(minutes) is int and minutes in (2, 5, 10, 15, 30) else 0,
                prefs.get("saverDuringAudio") is not False)
    except (sqlite3.Error, ValueError, AttributeError):
        # No persisted preferences before the first launcher session.
        return (120, True) if not DB.is_file() else (0, False)


def automatic_saver_mode(owner):
    seconds, allow_audio = saver_settings()
    if not seconds:
        return None
    kind = saver_policy.playback(owner, APP, call(saver_policy.MEDIA), call(saver_policy.VIDEO),
                                 call(saver_policy.PIPELINES))
    return kind if kind == "idle" or (allow_audio and kind == "audio") else None


def request_screen_saver(automatic=False):
    windows = call(WINDOWS).get("foregroundAppInfo", [])
    owner = primary_card(windows)
    requests = CACHE / "commands"
    if not STATE.is_file() or not requests.is_dir() or not (external(owner) or automatic and owner == APP):
        return
    if not saver_policy.may_present(call(POWER), windows):
        return
    if any(w.get("appId") == APP and w.get("windowType") == "_WEBOS_WINDOW_TYPE_OVERLAY" for w in windows):
        return
    if automatic:
        kind = automatic_saver_mode(owner)
        if not kind:
            return
    else:
        try:
            media = call(saver_policy.MEDIA)
        except (OSError, ValueError, subprocess.SubprocessError):
            media = {}
    token = f"{time.monotonic_ns()}.saver"
    running = call(RUNNING).get("running", [])
    snapshot = safe_sample(owner) if owner != APP else None
    windows = call(WINDOWS).get("foregroundAppInfo", [])
    if primary_card(windows) != owner or not saver_policy.may_present(call(POWER), windows):
        return
    # An external app can resume playback while its return frame is captured.
    if automatic and owner != APP:
        kind = automatic_saver_mode(owner)
        if not kind:
            return
    for path in requests.glob("*.saver*"):
        path.unlink(missing_ok=True)
    publish(CACHE/"saver.json", {"token": token, "app": owner, "image": snapshot or "",
                                "automatic": automatic,
                                "mediaPlaying": kind == "audio" if automatic else saver_policy.media_playing(media, APP),
                                "expires": round(time.time()*1000)+12000})
    if owner == APP or any(v.get("id") == APP for v in running):
        (requests/token).touch()
    else:
        launch(APP, "shellSaver")
