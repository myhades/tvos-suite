"""Device-local setup checkpoints. Page order belongs to the UI, never the backup."""
import re


def state(tv):
    saved = tv.read(tv.DATA / "setup.json")
    return {
        "complete": saved.get("complete") is True,
        "step": saved.get("step", ""),
        "imported": saved.get("imported") is True,
        "useHome": saved.get("useHome", tv.SELECTION.exists()),
        "selected": tv.SELECTION.exists(),
        "ready": tv.ACTIVE.is_file() and not tv.JOURNAL.exists(),
    }


def checkpoint(tv, req):
    current = state(tv)
    tv.require(current["ready"] and not current["complete"], "Setup not pending")
    step = req.get("step")
    tv.require(isinstance(step, str) and re.fullmatch(r"[a-z][a-z0-9-]{0,47}", step), "Invalid setup step")
    choice = req.get("useHome", current["useHome"])
    tv.require(type(choice) is bool, "Invalid Home choice")
    return {"step": step, "useHome": choice, "imported": current["imported"]}


def finish(tv, choice):
    current = state(tv)
    tv.require(current["ready"] and type(choice) is bool, "Invalid setup request")
    if current["complete"]:
        return current
    try:
        if choice:
            if not current["selected"]:
                tv.profile("enable")
            tv.start_services(tv.HOME_SERVICES)
            tv.healthy(tv.HOME_SERVICES)
        elif current["selected"]:
            tv.restore_home()
        tv.save(tv.DATA / "setup.json", {"complete": True})
    except BaseException:
        if not current["selected"] and tv.SELECTION.exists():
            tv.restore_home()
        raise
    return state(tv)
