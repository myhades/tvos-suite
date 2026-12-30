"""Shared webOS card selection, activation and return-frame capture."""
import fcntl
import re
import logging
import time

from app_frames import CACHE, HOME, call, sample
import saver_policy

RUNNING = "com.webos.applicationManager/running"


def external(app):
    return (isinstance(app, str) and re.fullmatch(r"[a-zA-Z0-9_.-]+", app)
            and app not in HOME and app != saver_policy.NATIVE_APP
            and not app.startswith("com.webos.app.starfish_flutter_systemui"))


def system_settings(kind):
    app = "com.webos.app.quicksettings" if kind == "quick" else "com.palm.app.settings"
    call("com.webos.applicationManager/launch",
         {"id": app, "params": {} if kind == "quick" else {"target": "general"}})


def launch(app, kind=None, origin=None, frame=None):
    params = {"activateType": kind, "t": int(time.time()*1000)} if kind else {}
    if origin is not None:
        params["origin"] = origin
    if frame is not None:
        params["returnFrame"] = frame
    reply = call("com.webos.applicationManager/launch", {"id": app, "params": params})
    if not reply.get("returnValue"):
        raise RuntimeError("SAM refused to launch " + app)


def primary_card(windows):
    return next((w.get("appId") for w in windows if w.get("primary")
                 and w.get("windowType") == "_WEBOS_WINDOW_TYPE_CARD"
                 and w.get("displayId", 0) == 0), None)


def safe_sample(app):
    if not external(app):
        return None
    try:
        # The remote gesture worker and a manual saver request share capture.
        with (CACHE/"capture.lock").open("ab") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return sample(app)
    except BlockingIOError:
        return None
    except Exception:
        # An optional image backend must never prevent returning to Home.
        logging.warning("Return frame unavailable", exc_info=True)
        return None
