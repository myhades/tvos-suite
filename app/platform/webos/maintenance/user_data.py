"""Portable launcher state. Only transfer known data, never programs or database files."""

import base64
import hashlib
import json
import re
import sqlite3
from contextlib import closing
from pathlib import Path

DB = (
    Path.home()
    / ".local/share/com.myhades.tvossuite/QML/OfflineStorage/Databases"
    / (hashlib.md5(b"tvos-suite").hexdigest() + ".sqlite")
)
KEYS = {"prefs": dict, "order": list, "seen": dict, "hidden": list, "remoteButtons": dict}
FILES = {
    "automatic-updates",
    "profile.json",
    "companion/device.json",
    "companion/key.pem",
    "companion/certificate.pem",
    "spotify-session.json",
    "spotify-client.json",
    "tmdb.key",
    "shelf-providers.json",
    "privacy/enabled",
}
ICON = re.compile(r"custom/icons/[\w.-]+\.(?:png|jpe?g|webp)", re.I)
FORMAT = "tvOS-Suite/user-data/1"


def portable(key):
    return not key.lower().startswith(("saver", "snoopy", "airplay")) and key not in ("homeCameraImage", "homeCameraStream", "homeCameraName")


def paths(tv):
    icons = tv.DATA / "custom/icons"
    names = FILES | {
        "custom/icons/" + p.name for p in icons.glob("*") if ICON.fullmatch("custom/icons/" + p.name)
    }
    return {name: target(tv, name) for name in names if (tv.DATA / name).is_file()}


def target(tv, name):
    tv.require(name in FILES or ICON.fullmatch(name), "Unknown user file")
    path = tv.DATA / name
    tv.require(path.resolve() == tv.DATA.resolve() / name and not path.is_symlink(), "Unexpected data link")
    return path


def settings(db):
    return {key: json.loads(value) for key, value in db.execute("SELECT k,v FROM kv") if key in KEYS}


def export(tv):
    with closing(sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True)) as db:
        state = settings(db)
    state["prefs"] = {k: v for k, v in state.get("prefs", {}).items() if portable(k)}
    files = {k: base64.b64encode(p.read_bytes()).decode() for k, p in paths(tv).items()}
    doc = {"format": FORMAT, "settings": state, "files": files}
    validate(tv, doc)
    return doc


def validate(tv, doc):
    tv.require(doc["format"] == FORMAT, "Unsupported user archive")
    state = doc["settings"]
    tv.require(
        "prefs" in state and all(k in KEYS and isinstance(v, KEYS[k]) for k, v in state.items()),
        "Invalid settings",
    )
    tv.require(all(portable(k) for k in state["prefs"]), "Nonportable preference")
    for key in ("order", "hidden"):
        tv.require(all(isinstance(x, str) for x in state.get(key, [])), "Invalid app list")
    tv.require(all(x in ("shown", "hidden") for x in state.get("seen", {}).values()), "Invalid visibility")
    for folder in state["prefs"].get("folders", []):
        tv.require(
            isinstance(folder["id"], str)
            and isinstance(folder["members"], list)
            and all(isinstance(x, str) for x in folder["members"]),
            "Invalid folder",
        )
    files = {}
    for name, value in doc["files"].items():
        target(tv, name)
        files[name] = base64.b64decode(value, validate=True)
        if name.endswith(".json"):
            tv.require(isinstance(json.loads(files[name]), dict), "Invalid JSON record")
    pair = {"companion/key.pem", "companion/certificate.pem"}
    tv.require(not pair.intersection(files) or pair.issubset(files), "Incomplete TLS identity")
    if "companion/device.json" in files:
        ha = json.loads(files["companion/device.json"])
        tv.require(isinstance(ha.get("id"), str) and isinstance(ha.get("token"), str), "Invalid companion")
        tv.require(not ha["token"] or pair.issubset(files), "Missing pairing identity")
    return files


def merge(source, current):
    # Catalog.arrange resolves IDs against live apps, inputs and folders, then appends new tiles.
    prefs = {k: v for k, v in current.get("prefs", {}).items() if not portable(k)}
    prefs.update(source["prefs"])
    return {**source, "prefs": prefs}


def restore(tv, doc):
    files = validate(tv, doc)
    previous = {k: p.read_bytes() for k, p in paths(tv).items()}
    with closing(sqlite3.connect(DB.as_uri() + "?mode=rw", uri=True)) as db:
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                result = merge(doc["settings"], settings(db))
                db.executemany("DELETE FROM kv WHERE k=?", [(k,) for k in KEYS])
                db.executemany(
                    "INSERT INTO kv(k,v) VALUES (?,?)",
                    [(k, json.dumps(v, ensure_ascii=False)) for k, v in result.items()],
                )
                for name, content in files.items():
                    tv.atomic(target(tv, name), content)
                for name in previous.keys() - files.keys():
                    target(tv, name).unlink()
        except BaseException:
            for name in files.keys() - previous.keys():
                target(tv, name).unlink(missing_ok=True)
            for name, content in previous.items():
                tv.atomic(target(tv, name), content)
            raise
    return {"imported": True, "files": len(files)}


def perform(tv, request, *, after_import=None):
    if request["operation"] == "export":
        return export(tv)
    tv.require(
        request["operation"] == "import" and DB.is_file(), "Open the installed launcher once before importing"
    )
    validate(tv, request["archive"])
    tv.require(not tv.active("privacy"), "Wait for privacy changes to finish")
    services = [name for name in tv.SERVICES if tv.active(name)]
    try:
        tv.stop_services()
        tv.stop_launcher()
        result = restore(tv, request["archive"])
        if after_import:
            after_import()
    finally:
        tv.start_services(services)
    tv.present()
    return result
