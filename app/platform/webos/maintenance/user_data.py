"""Portable launcher state. Only transfer known data, never programs or database files."""

import base64
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
from contextlib import closing
from pathlib import Path

DB = (
    Path.home()
    / ".local/share/io.github.myhades.tvossuite/QML/OfflineStorage/Databases"
    / (hashlib.md5(b"tvos-suite").hexdigest() + ".sqlite")
)
KEYS = {"prefs": dict, "order": list, "seen": dict, "hidden": list, "remoteButtons": dict}
FILES = {
    "automatic-updates",
    "beta-updates",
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
PHOTO = re.compile(r"custom/profiles/[^/\\:\x00-\x1f]+\.(?:png|jpe?g|webp)", re.I)
FORMAT = "tvOS-Suite/user-data/1"


def passcode(request, database=None):
    """Keep the verifier on this device, outside portable settings."""
    mode = request["mode"]
    if mode not in ("create", "verify", "change", "off"):
        raise ValueError("Invalid passcode action")
    with closing(sqlite3.connect((database or DB).as_uri() + "?mode=rw", uri=True)) as db, db:
        def save(key, value):
            db.execute("INSERT OR REPLACE INTO kv VALUES(?, ?)", (key, json.dumps(value)))

        def derive(code, salt):
            if not isinstance(code, str) or not re.fullmatch("[0-9]{4}", code):
                raise ValueError("Invalid passcode")
            return hashlib.pbkdf2_hmac("sha256", code.encode(), bytes.fromhex(salt), 600_000).hex()

        def verifier():
            return db.execute("SELECT v FROM kv WHERE k='accessCode'").fetchone()

        # Derive outside the transaction so QML can still persist unrelated
        # preferences. Recheck the verifier under the write lock.
        row = verifier()
        if bool(row) != (mode != "create"):
            return {"error": "state"}
        if row:
            record = json.loads(row[0])
            if not hmac.compare_digest(derive(request["current"], record["salt"]), record["hash"]):
                return {"incorrect": True}
        if mode == "verify":
            return {"ok": verifier() == row}
        if mode in ("create", "change"):
            salt = secrets.token_hex(16)
            record = {"salt": salt, "hash": derive(request["newCode"], salt)}

        db.execute("BEGIN IMMEDIATE")
        if verifier() != row:
            return {"error": "state"}
        if mode == "off":
            db.execute("DELETE FROM kv WHERE k='accessCode'")
        else:
            save("accessCode", record)
        if mode in ("create", "off"):
            save("accessEnabled", mode == "create")
        return {"ok": True}


def portable(key):
    return not key.lower().startswith(("saver", "snoopy", "airplay")) and key not in ("analytics", "analyticsMode", "analyticsEpoch", "homeCameraImage", "homeCameraStream", "homeCameraName")


def paths(tv, prefs=None):
    icons = tv.DATA / "custom/icons"
    names = FILES | {
        "custom/icons/" + p.name for p in icons.glob("*") if ICON.fullmatch("custom/icons/" + p.name)
    }
    # Only export chosen portraits. Other photos in the import folder remain private.
    for profile in (prefs or {}).get("profiles", []):
        image = profile.get("image") if isinstance(profile, dict) else None
        if isinstance(image, str) and image.startswith("photo:"):
            name = "custom/profiles/" + image[6:]
            if PHOTO.fullmatch(name):
                names.add(name)
    return {name: target(tv, name) for name in names if (tv.DATA / name).is_file()}


def target(tv, name):
    tv.require(name in FILES or ICON.fullmatch(name) or PHOTO.fullmatch(name), "Unknown user file")
    path = tv.DATA / name
    tv.require(path.resolve() == tv.DATA.resolve() / name and not path.is_symlink(), "Unexpected data link")
    return path


def settings(db):
    return {key: json.loads(value) for key, value in db.execute("SELECT k,v FROM kv") if key in KEYS}


def export(tv):
    with closing(sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True)) as db:
        state = settings(db)
    state["prefs"] = {k: v for k, v in state.get("prefs", {}).items() if portable(k)}
    files = {k: base64.b64encode(p.read_bytes()).decode() for k, p in paths(tv, state["prefs"]).items()}
    doc = {"format": FORMAT, "settings": state, "files": files, "useHome": tv.SELECTION.exists()}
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


def analytics_directory(db):
    path = Path(db.execute("PRAGMA database_list").fetchone()[2])
    if not path.is_absolute():
        raise ValueError("Missing profile path")
    folder = path.parent
    return (folder.parent if folder.name == "Databases" else folder) / "Analytics"


def analytics_files(directory):
    if directory.is_symlink():
        raise OSError("Invalid analytics folder")
    if not directory.exists():
        return []
    return sorted(p for p in directory.iterdir() if re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}\.jsonl", p.name)
                  and not p.is_symlink() and p.is_file())


def advance_epoch(db):
    db.execute("INSERT OR REPLACE INTO kv(k,v) VALUES('analyticsEpoch',"
               " COALESCE((SELECT v FROM kv WHERE k='analyticsEpoch'),0)+1)")
    return int(db.execute("SELECT v FROM kv WHERE k='analyticsEpoch'").fetchone()[0])


def set_analytics(db, mode):
    # Serialize scope changes and deletion with the worker's final consent check.
    epoch = advance_epoch(db)
    db.execute("DROP TABLE IF EXISTS diagnostics")
    db.execute("DELETE FROM kv WHERE k='analytics'")
    db.execute("INSERT OR REPLACE INTO kv VALUES('analyticsMode', ?)", (json.dumps(mode),))
    for path in analytics_files(analytics_directory(db)):
        path.unlink()
    return epoch


def apply_setup(db, choices):
    """Both the preview and the device apply the same changes to launcher preferences."""
    previous = settings(db)
    prefs = dict(previous.get("prefs", {}), uiLanguage=choices["language"], tmdbRegion=choices["region"],
                 replaceVolumeSlider=choices.get("remote", True) is True, settingsDestination="Launcher Settings")
    name = choices.get("profileName")
    if isinstance(name, str) and name.strip():
        image = choices.get("profileImage", "")
        if not isinstance(image, str) or not (re.fullmatch(r"[a-z.]{0,32}", image) or
                                          image.startswith("photo:") and PHOTO.fullmatch("custom/profiles/" + image[6:])):
            image = ""
        prefs.update(profiles=[{"name": name.strip()[:32], "image": image}], activeProfile=0)
    # Setup can only opt into limited diagnostics. Full is device-local and explicit.
    mode = "limited" if choices.get("analytics") == "limited" else "off"
    set_analytics(db, mode)
    remote = dict(previous.get("remoteButtons", {}), home={"enabled": choices["useHome"] and choices.get("remote", True) is True})
    db.executemany("INSERT OR REPLACE INTO kv(k,v) VALUES (?,?)",
                   [("prefs", json.dumps(prefs)), ("remoteButtons", json.dumps(remote))])


def restore(tv, doc, database=None, *, before_commit=None):
    files = validate(tv, doc)
    previous = {k: p.read_bytes() for k, p in paths(tv).items()}
    for name in files:
        if PHOTO.fullmatch(name) and target(tv, name).is_file():
            previous[name] = target(tv, name).read_bytes()
    with closing(sqlite3.connect((database or DB).as_uri() + "?mode=rw", uri=True)) as db:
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
                if before_commit:
                    before_commit()
        except BaseException:
            for name in files.keys() - previous.keys():
                target(tv, name).unlink(missing_ok=True)
            for name, content in previous.items():
                tv.atomic(target(tv, name), content)
            raise
    return {"imported": True, "files": len(files)}


def perform(tv, request, *, before_commit=None, on_rollback=None):
    if request["operation"] == "export":
        return export(tv)
    tv.require(
        request["operation"] == "import" and DB.is_file(), "Open the installed launcher once before importing"
    )
    validate(tv, request["archive"])
    tv.require(not tv.active("privacy"), "Wait for privacy changes to finish")
    services = [name for name in tv.SERVICES if tv.active(name)]
    stopped = False
    try:
        tv.stop_services()
        tv.stop_launcher()
        stopped = True
        try:
            result = restore(tv, request["archive"], before_commit=before_commit)
        except BaseException:
            if on_rollback:
                on_rollback()
            raise
    finally:
        tv.start_services([name for name in services if name not in tv.HOME_SERVICES or tv.SELECTION.exists()])
        if stopped:
            tv.present()
    return result
