"""Read the native screen saver and classify playback for our idle timer."""

POWER = "com.webos.service.tvpower/power/getPowerState"
WINDOWS = "com.webos.surfacemanager/getForegroundAppInfo"
MEDIA = "com.webos.media/getForegroundAppInfo"
VIDEO = "com.webos.surfacemanager/getForegroundVideoWindow"
PIPELINES = "com.webos.media/getActivePipelines"
NOP = "com.webos.service.nop/addNopTimer"
NATIVE_APP = "com.webos.app.screensaver"


def native_active(power, windows):
    return str(power.get("state", "")).lower() == "screen saver" or any(
        not window.get("displayId") and
        (window.get("windowType") == "_WEBOS_WINDOW_TYPE_SCREENSAVER"
         or window.get("appId") == NATIVE_APP)
        for window in windows
    )


def may_present(power, windows):
    return (power.get("state") == "Active"
            and not native_active(power, windows)
            and "screen saver" not in str(power.get("processing", "")).lower())


def playback_state(row):
    state = str(row.get("playState") or row.get("mediaState") or "").lower().removeprefix("media_")
    return {"play": "playing", "pause": "paused", "stop": "stopped"}.get(state, state)


def media_playing(media, launcher):
    sessions = media.get("foregroundAppInfo") if isinstance(media, dict) else None
    if not isinstance(sessions, list):
        return False
    return any(isinstance(row, dict) and row.get("appId") not in (None, launcher)
               and row.get("type") != "camera"
               and playback_state(row) == "playing" for row in sessions)


def playback(owner, launcher, media, video, pipelines):
    sessions = media.get("foregroundAppInfo")
    video_windows = video.get("foregroundVideoWindow")
    if not isinstance(sessions, list) or not isinstance(video_windows, list):
        return "unknown"
    if isinstance(pipelines, dict):
        pipelines = pipelines.get("pipelines")
    if not isinstance(pipelines, list):
        pipelines = []
    by_id = {}
    sessions = list(sessions)
    # A foreground decoder can outlive a session or appear before its metadata.
    for pipe in pipelines:
        if not isinstance(pipe, dict):
            continue
        key = pipe.get("id") or pipe.get("mediaId")
        if key:
            by_id[key] = pipe
        app = pipe.get("currentAppId") or pipe.get("appId") or (owner if pipe.get("is_foreground") else None)
        if app != owner or app == launcher:
            continue
        matches = [s for s in sessions if s.get("appId") == app and
                   (not key or not s.get("mediaId") or s.get("mediaId") == key)]
        if matches and (playback_state(pipe) != "playing" or
                        any(playback_state(s) == "playing" for s in matches)):
            continue
        sessions.append(dict(pipe, appId=app, mediaId=key))
    video_ids = {window.get("context") for window in video_windows if window.get("context")}
    video_apps = {window.get("appId") for window in video_windows if window.get("appId")}
    result = "idle"
    for session in sessions:
        app = session.get("appId")
        if not app or app == launcher:
            continue
        state = playback_state(session)
        if state in {"paused", "stopped", "loaded", "suspended", "unloaded"}:
            continue
        kind = str(session.get("type", "")).lower()
        media_id = session.get("mediaId")
        pipe = by_id.get(media_id, session)
        resources = {str(row.get("resource", "")).upper() for row in pipe.get("resource", [])
                     if isinstance(row, dict)}
        if app == "netflix" or kind in {"video", "broadcast", "externalinput"} or media_id in video_ids or any(
                item.startswith(("VDEC", "MAIN_SCALER")) for item in resources):
            return "video" if state == "playing" else "unknown"
        if state == "playing" and (
                kind in {"audio", "musicsound"} or session.get("audioOnly") is True or "ADEC" in resources):
            if result != "unknown":
                result = "audio"
        elif state != "idle" or (app == owner and app in video_apps):
            result = "unknown"
    # An HDMI or broadcast window can display active video without a media session.
    if (owner in video_apps or owner == "netflix") and not any(s.get("appId") == owner for s in sessions):
        return "unknown"
    if owner.startswith(("com.webos.app.hdmi", "com.webos.app.livetv", "com.webos.app.externalinput")):
        return "unknown"
    return result
