"""Portable launcher state. Only transfer known data, never programs or database files."""

import base64
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import tempfile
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
    "privacy/enabled",
}
CONFIG = {"config/tmdb.key", "config/store_ids.json"}
CONVERTER = re.compile(r"converters/[a-zA-Z0-9_][a-zA-Z0-9_.-]*\.json")
PHOTO = re.compile(r"(?:profiles|photos)/[^/\\:\x00-\x1f]+\.(?:png|jpe?g|webp)", re.I)
APP_FILE = re.compile(r"apps/[a-zA-Z0-9_][a-zA-Z0-9_.-]*/[^/\\:\x00-\x1f]+\.(?:json|png|jpe?g|webp)", re.I)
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


SAVER_PREFERENCES = {"saverSelection", "saverMinutes", "saverDuringAudio",
                     "snoopySound", "saverHidden", "saverAerialFrequency"}


def portable(key):
    if key in SAVER_PREFERENCES:
        return True
    return not key.lower().startswith(("saver", "snoopy", "airplay")) and key not in ("analytics", "analyticsMode", "analyticsEpoch", "analyticsUpload", "analyticsFirstRun", "homeCameraImage", "homeCameraStream", "homeCameraName")


def user_file(name):
    """Only these resources belong to the editable library. Never expose FILES."""
    return name in CONFIG or bool(CONVERTER.fullmatch(name) or PHOTO.fullmatch(name) or APP_FILE.fullmatch(name))


def paths(tv):
    names = FILES | CONFIG
    root = tv.LIBRARY
    tv.require(root.resolve() == root, "Unexpected library link")
    for folder in ("photos", "profiles", "apps", "converters"):
        directory = root / folder
        tv.require(not directory.is_symlink(), "Unexpected library link")
        pattern = "*/*" if folder == "apps" else "*"
        for path in directory.glob(pattern):
            name = path.relative_to(root).as_posix()
            if user_file(name):
                names.add(name)
    return {name: path for name in sorted(names) if (path := target(tv, name)).is_file()}


def target(tv, name):
    tv.require(name in FILES or user_file(name), "Unknown user file")
    root = tv.DATA if name in FILES else tv.LIBRARY
    path = root / name
    tv.require(path.resolve() == path and not path.is_symlink(), "Unexpected data link")
    return path


def settings(db):
    return {key: json.loads(value) for key, value in db.execute("SELECT k,v FROM kv") if key in KEYS}


def export(tv, *, stream=False):
    with closing(sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True)) as db:
        state = settings(db)
    state["prefs"] = {k: v for k, v in state.get("prefs", {}).items() if portable(k)}
    files = {k: p if stream and user_file(k) else base64.b64encode(p.read_bytes()).decode()
             for k, p in paths(tv).items()}
    doc = {"format": FORMAT, "completeUploads": True, "settings": state, "files": files, "useHome": tv.SELECTION.exists()}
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
        if isinstance(value, Path):
            tv.require(user_file(name) and value.is_file(), "Invalid staged upload")
            files[name] = value
            continue
        files[name] = base64.b64decode(value, validate=True)
        if name.endswith(".json") and not user_file(name):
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
    db.execute("DELETE FROM kv WHERE k='analyticsUpload'")
    db.execute("DROP TABLE IF EXISTS diagnostics")
    db.execute("DELETE FROM kv WHERE k='analytics'")
    db.execute("INSERT OR REPLACE INTO kv VALUES('analyticsMode', ?)", (json.dumps(mode),))
    # Installation-local consent receipt, never exported or restored with preferences.
    if mode == "off":
        db.execute("UPDATE kv SET v='true' WHERE k='analyticsFirstRun'")
    else:
        db.execute("INSERT OR IGNORE INTO kv VALUES('analyticsFirstRun',?)",
                   (json.dumps({"id": secrets.token_hex(16)}),))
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
                                          image.startswith("photo:") and PHOTO.fullmatch("profiles/" + image[6:])):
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
    # Keep replaced files on the same filesystem for rollback, including large albums.
    existing = paths(tv)
    installed = []
    moved = {}
    tv.LIBRARY.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=tv.DATA, prefix=".restore-") as private, \
            tempfile.TemporaryDirectory(dir=tv.LIBRARY, prefix=".restore-") as uploads, \
            closing(sqlite3.connect((database or DB).as_uri() + "?mode=rw", uri=True)) as db:
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                result = merge(doc["settings"], settings(db))
                db.executemany("DELETE FROM kv WHERE k=?", [(k,) for k in KEYS])
                db.executemany(
                    "INSERT INTO kv(k,v) VALUES (?,?)",
                    [(k, json.dumps(v, ensure_ascii=False)) for k, v in result.items()],
                )
                for name, path in existing.items():
                    # Old archives did not include every upload. Keep unmentioned user files.
                    if user_file(name) and name not in files and not doc.get("completeUploads"):
                        continue
                    previous = Path(uploads if user_file(name) else private) / str(len(moved))
                    path.replace(previous)
                    moved[path] = previous
                for name, content in files.items():
                    path = target(tv, name)
                    if isinstance(content, Path):
                        path.parent.mkdir(parents=True, exist_ok=True)
                        content.replace(path)
                    else:
                        tv.atomic(path, content)
                    installed.append(path)
                if before_commit:
                    before_commit()
        except BaseException:
            for path in installed:
                path.unlink(missing_ok=True)
            for path, previous in moved.items():
                previous.replace(path)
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
