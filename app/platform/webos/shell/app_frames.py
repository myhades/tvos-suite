"""Remember the last foreground app and cache menus that webOS doesn't snapshot."""
import json
import re
import os
from pathlib import Path
import subprocess


CACHE = Path("/tmp/tvos-suite-app-frames")
HOME = {"io.github.myhades.tvossuite", "com.webos.app.home"}
SAM = "com.webos.applicationManager/getForegroundAppInfo"
SURFACE = "com.webos.surfacemanager/"


def call(method, params=None):
    read_fd, write_fd = os.pipe()
    try:
        p = subprocess.run(["luna-send", "-n", "1", "-w", "1800", "luna://" + method,
                            json.dumps(params or {})], stdin=read_fd, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, timeout=2.5)
        return json.loads(p.stdout)
    finally:
        os.close(read_fd)
        os.close(write_fd)


def publish(path, value):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value))
    tmp.replace(path)


def update_recents():
    result = call("com.webos.service.recent/listRecents")
    if not isinstance(result, dict) or not result.get("returnValue"):
        return
    rows = result.get("recentsAppList")
    if not isinstance(rows, list):
        return
    index = CACHE / "recents.json"
    try:
        prior = json.loads(index.read_text())
    except (FileNotFoundError, ValueError):
        prior = {}
    # SAM can omit the foreground app from Recents. Keep its previous real
    # thumbnail as long as webOS still owns the file.
    if not isinstance(prior, dict):
        prior = {}
    frames = {app: path for app, path in prior.items()
              if isinstance(path, str) and path.startswith("/") and Path(path).is_file()}
    apps = []
    for row in rows:
        app = row.get("appId") if isinstance(row, dict) else None
        if not isinstance(app, str) or not re.fullmatch(r"[a-zA-Z0-9_.-]+", app):
            continue
        apps.append(app)
        path = row.get("cardSnapShotFilePath")
        if isinstance(path, str) and path.startswith("/") and Path(path).is_file():
            frames[app] = path
    publish(index, frames)
    return apps


def alone(app):
    windows = call(SURFACE + "getForegroundAppInfo").get("foregroundAppInfo", [])
    cards = [w for w in windows if w.get("windowType") != "_WEBOS_WINDOW_TYPE_SYSTEM_UI"]
    return len(cards) == 1 and cards[0].get("primary") and cards[0].get("appId") == app


def playing(app):
    pipes = call("com.webos.media/getActivePipelines")
    if isinstance(pipes, dict):
        pipes = pipes.get("pipelines")
    if not isinstance(pipes, list):
        return True
    return any((p.get("appId") == app or (not p.get("appId") and p.get("is_foreground"))) and
               str(p.get("mediaState", "")).lower() in ("play", "pause", "media_play", "media_pause")
               for p in pipes)


def sample(app):
    index = CACHE / (app + ".json")
    names = [app + "-0.jpg", app + "-1.jpg"]
    try:
        previous = json.loads(index.read_text()).get("image")
    except (ValueError, FileNotFoundError):
        previous = None
    image = CACHE / (names[1] if previous == names[0] else names[0])
    def discard():
        index.unlink(missing_ok=True)
        for name in names:
            (CACHE / name).unlink(missing_ok=True)
    tmp = CACHE / "capture.jpg"
    try:
        if not alone(app):
            return
        if playing(app):
            discard()
            return
        result = call(SURFACE + "captureCompositorOutput",
                      {"appId": app, "output": str(tmp), "format": "JPG"})
        if not result.get("returnValue"):
            if result.get("errorCode") == 107:
                discard()
            return
        # This firmware captures the composite even when an appId is supplied.
        if not alone(app):
            return
        if playing(app):
            discard()
            return
        from PIL import Image
        with Image.open(tmp) as frame:
            frame.draft("RGB", (480, 270))
            if frame.convert("L").resize((64, 36)).getextrema()[1] < 12:
                discard()
                return
        tmp.replace(image)
        publish(index, {"image": image.name})
        if previous in names:
            (CACHE / previous).unlink(missing_ok=True)
        return image.name
    finally:
        tmp.unlink(missing_ok=True)
