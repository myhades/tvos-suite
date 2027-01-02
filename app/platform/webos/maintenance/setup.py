"""First-run choices have one commit point. There are no page checkpoints."""
import json
import re
import sqlite3
import subprocess
import sys
from contextlib import closing

import updates
import user_data


def state(tv):
    return {
        "complete": tv.read(tv.DATA / "setup.json").get("complete") is True,
        "selected": tv.SELECTION.exists(),
        "ready": tv.ACTIVE.is_file() and not tv.JOURNAL.exists(),
    }


def set_privacy(tv, enabled):
    tv.run(sys.executable, "-B", tv.DATA / "privacy/device_privacy.py",
           "enable" if enabled else "disable", timeout=100)


def apply_privacy(tv, enabled):
    """Only an optional opt-in can degrade. A failed cleanup stays fatal."""
    try:
        set_privacy(tv, enabled)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        if not enabled:
            raise
        # The worker normally rolls back itself. A timeout can leave the journal
        # behind, and an imported archive may already have set the enabled flag.
        directory = tv.DATA / "privacy"
        if any((directory / key).exists() for key in ("pending", "enabled")):
            set_privacy(tv, False)
            tv.require(not (directory / "pending").exists() and not (directory / "enabled").exists(),
                       "Privacy rollback incomplete")
        print("Reduce Tracking unavailable:", error, file=sys.stderr)
        return False
    return True


def select_home(tv, selected):
    if selected and not tv.home_managed():
        status = tv.profile("enable")
        if status and status.get("homeChooser") is True:
            return
        tv.start_services(tv.HOME_SERVICES)
        tv.healthy(tv.HOME_SERVICES)
    elif tv.SELECTION.exists():
        tv.restore_home()


def finish(tv, choices):
    before = state(tv)
    tv.require(before["ready"], "Installation pending")
    if before["complete"]:
        return before
    for key in ("useHome", "privacy", "automatic"):
        tv.require(type(choices.get(key)) is bool, "Invalid switch")
    tv.require(choices.get("language") in ("en", "de", "zh-Hans", "zh-Hant", "ja", "es", "fr")
               and re.fullmatch("[A-Z]{2}", choices.get("region", "")), "Invalid locale")
    privacy = (tv.DATA / "privacy/enabled").exists()
    automatic = (tv.DATA / "automatic-updates").exists()
    if tv.home_managed():
        choices = dict(choices, useHome=False, remote=False)
    selected = choices["useHome"]
    tv.require(user_data.DB.is_file(), "Missing preferences")
    with closing(sqlite3.connect(user_data.DB)) as db:
        previous = user_data.settings(db)
        consent = db.execute("SELECT k,v FROM kv WHERE k IN ('analyticsMode','analyticsFirstRun')").fetchall()
        try:
            if automatic != choices["automatic"]:
                updates.perform(tv, {"action": "auto-setting", "enabled": choices["automatic"]})
            with db:
                user_data.apply_setup(db, choices)
            privacy_applied = privacy == choices["privacy"] or apply_privacy(tv, choices["privacy"])
            select_home(tv, selected)
            tv.save(tv.DATA / "setup.json", {"complete": True})
        except BaseException:
            with db:
                db.execute("DELETE FROM kv WHERE k IN ('analyticsMode','analyticsFirstRun')")
                db.executemany("INSERT INTO kv VALUES (?,?)", consent)
                for key in ("prefs", "remoteButtons"):
                    if key in previous:
                        db.execute("INSERT OR REPLACE INTO kv(k,v) VALUES (?,?)", (key, json.dumps(previous[key])))
                    else:
                        db.execute("DELETE FROM kv WHERE k=?", (key,))
            if automatic != (tv.DATA / "automatic-updates").exists():
                updates.perform(tv, {"action": "auto-setting", "enabled": automatic})
            if before["selected"] != tv.SELECTION.exists():
                select_home(tv, before["selected"])
            if privacy != (tv.DATA / "privacy/enabled").exists():
                set_privacy(tv, privacy)
            raise
    result = state(tv)
    if not privacy_applied:
        result["unavailable"] = ["privacy"]
    return result
