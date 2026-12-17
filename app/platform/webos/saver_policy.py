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


def media_playing(media, launcher):
    sessions = media.get("foregroundAppInfo") if isinstance(media, dict) else None
    if not isinstance(sessions, list):
        return False
    return any(isinstance(row, dict) and row.get("appId") not in (None, launcher)
               and row.get("type") != "camera"
               and str(row.get("playState") or row.get("mediaState")).lower()
               in ("playing", "play", "media_playing", "media_play") for row in sessions)


def playback(owner, launcher, media, video, pipelines):
    sessions = media.get("foregroundAppInfo")
    video_windows = video.get("foregroundVideoWindow")
    if not isinstance(sessions, list) or not isinstance(video_windows, list):
        return "unknown"
    if isinstance(pipelines, dict):
        pipelines = pipelines.get("pipelines")
    if not isinstance(pipelines, list):
        pipelines = []
    by_id = {p.get("id", p.get("mediaId")): p for p in pipelines if isinstance(p, dict)}
    video_ids = {window.get("context") for window in video_windows if window.get("context")}
    video_apps = {window.get("appId") for window in video_windows if window.get("appId")}
    result = "idle"
    for session in sessions:
        app = session.get("appId")
        if not app or app == launcher:
            continue
        state = str(session.get("playState", "")).lower()
        if state in {"paused", "pause", "stopped", "stop", "loaded", "suspended", "unloaded"}:
            continue
        kind = str(session.get("type", "")).lower()
        media_id = session.get("mediaId")
        pipe = by_id.get(media_id, {})
        resources = {str(row.get("resource", "")).upper() for row in pipe.get("resource", [])
                     if isinstance(row, dict)}
        if kind in {"video", "broadcast", "externalinput"} or media_id in video_ids or any(
                item.startswith(("VDEC", "MAIN_SCALER")) for item in resources):
            return "video" if state in {"playing", "play"} else "unknown"
        if state in {"playing", "play"} and (
                kind in {"audio", "musicsound"} or session.get("audioOnly") is True or "ADEC" in resources):
            if result != "unknown":
                result = "audio"
        elif state not in {"", "idle"} or (app == owner and app in video_apps):
            result = "unknown"
    # An HDMI or broadcast window can display active video without a media session.
    if owner in video_apps and not any(s.get("appId") == owner for s in sessions):
        return "unknown"
    if owner.startswith(("com.webos.app.hdmi", "com.webos.app.livetv", "com.webos.app.externalinput")):
        return "unknown"
    return result
