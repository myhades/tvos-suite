"""Signed stable releases. The catalog selects hashes, never URLs or commands."""

import base64
import ctypes as c
import datetime
import hashlib
import json
from pathlib import Path
import re
import shutil
import tempfile
import time
from urllib.request import urlopen
import zipfile

from backup_crypto import library

BASE = "https://github.com/myhades/tvos-suite/releases"
PUBLIC = Path(__file__).with_name("release.pub")
LIMIT = 256 * 1024**2
ICONS = "package/assets/icon-packs/"
ACTIONS = {"check", "update", "automatic", "download", "icons", "auto-setting"}


def version(value):
    if not isinstance(value, str) or not re.fullmatch(
        r"(?:0|[1-9]\d{0,7})(?:\.(?:0|[1-9]\d{0,7})){2}", value
    ):
        raise ValueError("Invalid version")
    return tuple(map(int, value.split(".")))


def verify_signature(data, signature):
    # webOS system Python does not require the optional AirPlay dependencies.
    key = base64.b64decode(
        b"".join(PUBLIC.read_bytes().splitlines()[1:-1]), validate=True
    )
    if (
        len(signature) != 64
        or len(key) != 44
        or key[:12] != bytes.fromhex("302a300506032b6570032100")
    ):
        raise ValueError("Invalid signing material")
    lib = library()
    ptr = c.c_void_p
    lib.OBJ_txt2nid.argtypes = [c.c_char_p]
    lib.EVP_PKEY_new_raw_public_key.argtypes = [c.c_int, ptr, ptr, c.c_size_t]
    lib.EVP_PKEY_new_raw_public_key.restype = ptr
    lib.EVP_MD_CTX_new.restype = ptr
    lib.EVP_DigestVerifyInit.argtypes = [ptr] * 5
    lib.EVP_DigestVerify.argtypes = [ptr, ptr, c.c_size_t, ptr, c.c_size_t]
    lib.EVP_MD_CTX_free.argtypes = [ptr]
    lib.EVP_PKEY_free.argtypes = [ptr]
    pub = lib.EVP_PKEY_new_raw_public_key(
        lib.OBJ_txt2nid(b"ED25519"), None, key[12:], 32
    )
    ctx = lib.EVP_MD_CTX_new()
    try:
        if not (
            pub
            and ctx
            and lib.EVP_DigestVerifyInit(ctx, None, None, None, pub) == 1
            and lib.EVP_DigestVerify(ctx, signature, len(signature), data, len(data))
            == 1
        ):
            raise ValueError("Release signature rejected")
    finally:
        if ctx:
            lib.EVP_MD_CTX_free(ctx)
        if pub:
            lib.EVP_PKEY_free(pub)


def catalog(tv, raw):
    envelope = json.loads(raw)
    data = base64.b64decode(envelope["payload"], validate=True)
    verify_signature(data, base64.b64decode(envelope["signature"], validate=True))
    doc = json.loads(data)
    tv.require(doc["format"] == 1 and doc["id"] == tv.ID, "Wrong project")
    version(doc["version"])
    for name in ("runtime.zip", "airplay.zip", "icons.zip"):
        entry = doc["files"][name]
        tv.require(
            type(entry["size"]) is int
            and 0 < entry["size"] <= LIMIT
            and re.fullmatch("[a-f0-9]{64}", entry["sha256"]),
            "Bad release entry",
        )
    return doc


def request(url):
    response = urlopen(url, timeout=18)
    if not response.geturl().startswith("https://"):
        response.close()
        raise ValueError("HTTPS required")
    return response


def latest(tv):
    with request(BASE + "/latest/download/release.json") as response:
        return catalog(tv, response.read(65537))


def progress(tv, token, percent):
    tv.save(tv.STATE / "transfer.json", {"token": token, "progress": percent})


def cancelled(tv, token):
    return tv.read(tv.STATE / "cancel.json").get("token") == token


def fetch(tv, doc, name, path, token):
    item = doc["files"][name]
    size = item["size"]
    tv.require(
        shutil.disk_usage(path.parent).free > size + 32 * 1024**2, "Insufficient space"
    )
    sha = hashlib.sha256()
    count = 0
    last = -1
    with (
        request(BASE + "/download/v" + doc["version"] + "/" + name) as response,
        path.open("xb") as out,
    ):
        while True:
            if cancelled(tv, token):
                raise InterruptedError
            chunk = response.read(256 * 1024)
            if not chunk:
                break
            count += len(chunk)
            tv.require(count <= size, "Excess data")
            out.write(chunk)
            sha.update(chunk)
            pct = count * 99 // size
            if pct != last:
                progress(tv, token, pct)
                last = pct
    tv.require(count == size and sha.hexdigest() == item["sha256"], "Damaged download")
    if cancelled(tv, token):
        raise InterruptedError
    progress(tv, token, 100)


def stage_archive(tv, doc, path, icons, automatic):
    active = tv.read(tv.ACTIVE)
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        tv.require(
            len(names) == len(set(names))
            and sum(f.file_size for f in z.infolist()) <= 768 * 1024**2,
            "Unexpected archive",
        )
        if icons:
            tv.require(
                ICONS + "index.json" in names
                and all(
                    n.startswith(ICONS)
                    and n.endswith((".png", ".jpg", ".webp", ".json"))
                    for n in names
                ),
                "Invalid icons",
            )
            index = json.loads(z.read(ICONS + "index.json"))
            tv.require(
                index["schemaVersion"] == 1 and isinstance(index["apps"], dict),
                "Unknown icon schema",
            )
            files = {
                k: v for k, v in active["files"].items() if not k.startswith(ICONS)
            }
            for name in names:
                data = z.read(name)
                files[name] = {"size": len(data), "sha256": tv.digest(data)}
            manifest = {**active, "files": files, "iconsVersion": doc["version"]}
        else:
            manifest = json.loads(z.read("manifest.json"))
            tv.require(
                manifest["version"] == doc["version"]
                and manifest["build"] == doc["build"]
                and set(names)
                == set(manifest["files"]) | {"manifest.json", "lifecycle.py"},
                "Invalid runtime",
            )
            bootstrap = z.read("lifecycle.py")
            tv.require(tv.digest(bootstrap) == manifest["managerSha256"], "Unexpected updater")
            compile(bootstrap, "lifecycle.py", "exec")
        changes = tv.plan(manifest)
        if icons:
            tv.require(
                all(n.startswith(ICONS) for n in changes),
                "Repair the launcher before updating icons",
            )

        class Files:
            def __init__(self):
                self.names = iter(n for n in sorted(changes) if n in manifest["files"])

            def read(self, size):
                return z.read(next(self.names))

        try:
            tv.stage(manifest, changes, Files(), standby=automatic)
            if icons:
                tx = tv.prepare()
                tx.update(
                    services=[n for n in tv.SERVICES if tv.active(n)],
                    selected=tv.SELECTION.exists(),
                )
                tv.save(tv.JOURNAL, tx)
                try:
                    tv.apply(tx)
                    tv.save(tv.ACTIVE, tx["manifest"])
                except BaseException:
                    tv.rollback(tx)
                    tv.remove(tv.JOURNAL)
                    raise
                tv.remove(tv.JOURNAL)
                tv.cleanup()
                return {"icons": True}
            if automatic:
                tv.save(tv.PENDING, {**tv.read(tv.PENDING), "automatic": True})
                tv.atomic(tv.STATE / "next.py", bootstrap)
                return {"queued": True}
            tv.require(tv.foreground() == tv.ID, "Launcher is no longer active")
            return tv.activate(bootstrap)
        except BaseException:
            if (
                not tv.JOURNAL.exists()
                and tv.WORK.exists()
                and (tv.WORK / ".owner").is_file()
            ):
                tv.cleanup()
            raise


def last_check(tv):
    record = tv.read(tv.STATE / "last-check.json")
    return record.get("checkedAt", 0)


def night(stamp):
    local = datetime.datetime.fromtimestamp(stamp)
    if 6 <= local.hour < 20:
        return None
    return (local - datetime.timedelta(hours=6)).date().isoformat()


def perform(tv, req):
    op = req["action"]
    active = tv.read(tv.ACTIVE)
    pref = tv.DATA / "automatic-updates"
    pending = tv.read(tv.PENDING)
    if op == "auto-setting":
        tv.require(type(req["enabled"]) is bool, "Expected switch")
        if req["enabled"]:
            tv.atomic(pref, b"1")
        else:
            tv.remove(pref)
            if pending.get("automatic"):
                tv.cleanup()
        return {"automatic": pref.exists()}
    tv.require(active and not tv.JOURNAL.exists(), "No stable installation")
    automatic = op == "automatic"
    if automatic and (not pref.exists() or pending):
        return {}
    last = tv.STATE / "last-check.json"
    if automatic:
        tonight = night(time.time())
        previous = tv.read(last)
        if not tonight or previous.get("night") == tonight:
            return {}
        # Consume this night's attempt even if DNS, verification or download fails.
        tv.save(last, {**previous, "night": tonight})
    if op in ("check", "update") and pending.get("automatic"):
        if op == "check":
            return {
                "version": pending["manifest"]["version"],
                "build": pending["manifest"]["build"],
                "lastCheck": last_check(tv),
                "queued": True,
            }
        tv.require(
            req.get("version") == pending["manifest"]["version"], "Update changed"
        )
        tv.require(tv.foreground() == tv.ID, "Launcher is no longer active")
        return tv.activate((tv.STATE / "next.py").read_bytes())
    tv.require(not pending or op in ("check", "download"), "Deployment pending")
    token = req.get("token", "automatic")
    progress(tv, token, 0)
    doc = latest(tv)
    release = version(doc["version"])
    tv.save(tv.STATE / "airplay-release.json", doc["files"]["airplay.zip"])
    current = version(active["version"])
    if automatic or op == "check":
        # The displayed check time is independent of the automatic retry schedule.
        stamp = time.time()
        record = {**tv.read(last), "checkedAt": stamp}
        tv.save(last, record)
        if not automatic:
            return {
                "version": doc["version"] if release > current else "",
                "build": doc["build"],
                "lastCheck": stamp,
            }
        if release <= current:
            return {}
    if op == "update":
        tv.require(
            release > current and doc["version"] == req.get("version"),
            "Check for updates again",
        )
    tv.require(release >= current, "Older release")
    if op == "icons":
        tv.require(
            release >= version(active.get("iconsVersion", active["version"])),
            "Older icons",
        )
    name = {"icons": "icons.zip", "download": "airplay.zip"}.get(op, "runtime.zip")
    with tempfile.TemporaryDirectory(
        dir=tv.WORK.parent, prefix=".suite-download-"
    ) as directory:
        path = Path(directory) / name
        fetch(tv, doc, name, path, token)
        if op == "download":
            import airplay_manager

            with path.open("rb") as stream:
                return airplay_manager.perform(
                    tv,
                    {
                        "operation": "install-package",
                        "version": doc["version"],
                        "stream": stream,
                        **doc["files"][name],
                    },
                )
        return stage_archive(tv, doc, path, op == "icons", automatic)
