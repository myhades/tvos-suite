"""Signed launcher releases. The catalog selects hashes, never URLs or commands."""

import base64
import ctypes as c
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import tempfile
import time
import types
from urllib.error import HTTPError
from urllib.request import urlopen
import zipfile

import ipk
from backup_crypto import library

BASE = "https://github.com/myhades/tvos-suite/releases"
RELEASES = "https://api.github.com/repos/myhades/tvos-suite/releases?per_page=100"
PUBLIC = Path(__file__).with_name("release.pub")
LIMIT = 256 * 1024**2
ICONS = "package/assets/icon-packs/"
ACTIONS = {"check", "update", "install-update", "automatic", "download", "icons", "auto-setting"}


def version(value):
    if not isinstance(value, str) or not re.fullmatch(
        r"(?:0|[1-9]\d{0,7})(?:\.(?:0|[1-9]\d{0,7})){2}", value
    ):
        raise ValueError("Invalid version")
    return tuple(map(int, value.split(".")))


def release_order(doc):
    suffix = doc.get("prerelease")
    if suffix is None:
        return version(doc["version"]), 2, 0
    match = re.fullmatch(r"(beta|rc)\.([1-9][0-9]{0,5})", suffix)
    if not match:
        raise ValueError("Invalid prerelease")
    return version(doc["version"]), int(match[1] == "rc"), int(match[2])


def newer(doc, active):
    return doc["build"] != active.get("build") and release_order(doc) > release_order(active)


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
    doc.pop("tag", None)  # Only the validated release listing can select a tag.
    tv.require(doc["format"] == 1 and doc["id"] == tv.ID, "Wrong project")
    release_order(doc)
    for name in (ipk.package_name(tv.ID, doc["version"]), "airplay.zip", "icons.zip"):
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


def stable(tv):
    with request(BASE + "/latest/download/release.json") as response:
        doc = catalog(tv, response.read(65537))
    tv.require("prerelease" not in doc, "Expected stable release")
    return doc


def tagged(tv, number, suffix):
    release_order({"version": number, "prerelease": suffix})
    tag = f"v{number}-{suffix}"
    with request(BASE + "/download/" + tag + "/release.json") as response:
        doc = catalog(tv, response.read(65537))
    tv.require(doc["version"] == number and doc.get("prerelease") == suffix,
               "Release tag differs from signed version")
    return {**doc, "tag": tag}


def stable_for(tv, active):
    try:
        return stable(tv)
    except HTTPError as error:
        # A first beta has no /latest yet. Never hide a bad signature or network error.
        if error.code != 404 or not active.get("prerelease"):
            raise
        error.close()
        return installed_preview(tv, active)


def installed_preview(tv, active):
    doc = tagged(tv, active["version"], active["prerelease"])
    tv.require(doc["build"] == active["build"], "Component build mismatch")
    return doc


def component_release(tv, active):
    doc = stable_for(tv, active)
    # A newer preview must use the matching signed resources, not downgrade
    # its icon pack or install a component from an older launcher.
    if active.get("prerelease") and version(doc["version"]) < version(active["version"]):
        return installed_preview(tv, active)
    return doc


def set_beta(tv, enabled):
    tv.require(type(enabled) is bool, "Expected switch")
    pref = tv.DATA / "beta-updates"
    if enabled:
        tv.atomic(pref, b"1")
    else:
        tv.remove(pref)
    return {"beta": pref.exists()}


def latest(tv, active=None):
    if not (tv.DATA / "beta-updates").is_file():
        return stable_for(tv, active or {})
    # Resource releases share this feed. Only consider published launcher
    # packages, and never follow asset URLs supplied by the list endpoint.
    with request(RELEASES) as response:
        releases = json.loads(response.read(4 * 1024**2))
    candidates = []
    for item in releases:
        tag = item.get("tag_name", "")
        match = re.fullmatch(r"v([0-9]+\.[0-9]+\.[0-9]+)(?:-((?:beta|rc)\.[1-9][0-9]{0,5}))?", tag)
        if not match or item.get("draft") or not any(
            asset.get("name") == "release.json" for asset in item.get("assets", [])
        ):
            continue
        number, suffix = match.groups()
        if bool(suffix) != item["prerelease"]:
            continue
        candidates.append((release_order({"version": number, "prerelease": suffix}), number, suffix))
    if not candidates:
        return stable(tv)
    _, number, suffix = max(candidates)
    return tagged(tv, number, suffix) if suffix else stable(tv)


def progress(tv, token, percent, software=None, eta=None):
    status = {"token": token, "progress": percent}
    if software:
        tv.save(tv.STATE / "software.json", {**software, **status, "pid": os.getpid(), "eta": eta})
    else:
        tv.save(tv.STATE / "transfer.json", status)


def cancelled(tv, token):
    return tv.read(tv.STATE / "cancel.json").get("token") == token


def fetch(tv, doc, name, path, token, software=None):
    item = doc["files"][name]
    size = item["size"]
    tv.require(
        shutil.disk_usage(path.parent).free > size + 32 * 1024**2, "Insufficient space"
    )
    sha = hashlib.sha256()
    count = 0
    last = -1
    started = time.monotonic()
    with (
        request(BASE + "/download/" + doc.get("tag", "v" + doc["version"]) + "/" + name) as response,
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
                elapsed = time.monotonic() - started
                eta = round(elapsed * (size - count) / count) if elapsed >= 1 else None
                progress(tv, token, pct, software, eta)
                last = pct
    tv.require(count == size and sha.hexdigest() == item["sha256"], "Damaged download")
    if cancelled(tv, token):
        raise InterruptedError
    progress(tv, token, 100, software, 0)


def release_manager(tv, manifest, source):
    # Called only for a verified release or its private queued copy. Keep the
    # same engine for plan, stage, immediate activation and standby activation.
    tv.require(
        manifest["id"] == tv.ID and tv.digest(source) == manifest["managerSha256"],
        "Unexpected updater",
    )
    manager = types.ModuleType("release_lifecycle")
    exec(compile(source, "lifecycle.py", "exec"), manager.__dict__)
    tv.require(
        (manager.ID, manager.APP, manager.DATA, manager.INIT, manager.STATE, manager.WORK)
        == (tv.ID, tv.APP, tv.DATA, tv.INIT, tv.STATE, tv.WORK),
        "Incompatible installation layout",
    )
    manager.check_platform()
    return manager


def apply_icons(tv, doc, path):
    active = tv.read(tv.ACTIVE)
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        tv.require(
            len(names) == len(set(names))
            and sum(f.file_size for f in z.infolist()) <= 768 * 1024**2,
            "Unexpected archive",
        )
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
        changes = tv.plan(manifest)
        tv.require(all(n.startswith(ICONS) for n in changes), "Repair the launcher before updating icons")
        names = iter(n for n in sorted(changes) if n in files)

        class Files:
            def read(self, size):
                return z.read(next(names))

        tv.stage(manifest, changes, Files())
        tx = tv.prepare()
        tx.update(services=[n for n in tv.SERVICES if tv.active(n)], selected=tv.SELECTION.exists())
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


def stage_archive(tv, doc, path, icons, automatic):
    try:
        if icons:
            return apply_icons(tv, doc, path)
        expected = doc["files"][ipk.package_name(tv.ID, doc["version"])]
        tv.require(path.stat().st_size == expected["size"] and ipk.file_hash(path) == expected["sha256"],
                   "IPK differs from signed release")
        meta = ipk.contents(tv, path, {"appinfo.json", "bootstrap/runtime.json", "bootstrap/lifecycle.py"})
        manifest = json.loads(meta["bootstrap/runtime.json"])
        info = json.loads(meta["appinfo.json"])
        tv.require(info["id"] == tv.ID and info["main"] == "app/main.qml"
                   and info["version"] == manifest["version"] == doc["version"]
                   and manifest.get("prerelease") == doc.get("prerelease")
                   and manifest["build"] == doc["build"], "Unexpected IPK")
        bootstrap = meta["bootstrap/lifecycle.py"]
        tv = release_manager(tv, manifest, bootstrap)
        changes = tv.plan(manifest)
        # Only service hooks and helper copies live outside SAM's package.
        sources = []
        for name in sorted(changes):
            if name in manifest["files"] and not name.startswith("package/"):
                group, sub = name.split("/", 1)
                sources.append("bootstrap/" + name if group == "hooks" else "app/" + tv.COPIES[sub])
        payload = ipk.contents(tv, path, set(sources)) if sources else {}
        sources = iter(sources)

        class Helpers:
            def read(self, size):
                return payload[next(sources)]

        tv.stage(manifest, changes, Helpers(), standby=automatic,
                 package=(path, expected["sha256"], Path(ipk.__file__).read_bytes(), bootstrap))
        # A manual download also survives leaving Settings or suspending the card.
        # Only the standby worker or an explicit install may activate it.
        pending = tv.read(tv.PENDING)
        if not automatic:
            tv.atomic(tv.STATE / "next.py", bootstrap)
        enabled = (tv.DATA / "automatic-updates").exists()
        tv.save(tv.PENDING, {**pending, "software": True, "standby": enabled})
        ready = {"queued": True, "prerelease": doc.get("prerelease", ""),
                  "version": doc["version"], "build": doc["build"], "automatic": enabled}
        tv.save(tv.STATE / "software.json", ready)
        return ready
    except BaseException:
        if not tv.JOURNAL.exists() and tv.WORK.exists() and (tv.WORK / ".owner").is_file():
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
    if op == "install-update":
        tv.require(pending.get("software") and not tv.JOURNAL.exists(), "No downloaded update")
        manifest = pending["manifest"]
        tv.require((req.get("version"), req.get("build")) == (manifest["version"], manifest["build"]),
                   "Update changed")
        tv.require(tv.foreground() == tv.ID, "Launcher is no longer active")
        source = (tv.STATE / "next.py").read_bytes()
        manager = release_manager(tv, manifest, source)
        if req.get("enableAutomatic") is True:
            tv.atomic(pref, b"1")
        return manager.activate(source)
    if op == "auto-setting":
        tv.require(type(req["enabled"]) is bool, "Expected switch")
        if req["enabled"]:
            tv.atomic(pref, b"1")
        else:
            tv.remove(pref)
            if pending.get("automatic"):
                tv.cleanup()
                pending = {}
        if pending.get("software"):
            tv.save(tv.PENDING, {**pending, "standby": pref.exists()})
            tv.save(tv.STATE / "software.json", {**tv.read(tv.STATE / "software.json"), "automatic": pref.exists()})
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
    if op in ("check", "update") and pending.get("software"):
        return {"prerelease": pending["manifest"].get("prerelease", ""),
                "version": pending["manifest"]["version"], "build": pending["manifest"]["build"],
                "lastCheck": last_check(tv), "automatic": pref.exists(), "queued": True}
    tv.require(not pending or op in ("check", "download"), "Deployment pending")
    token = req.get("token") or secrets.token_hex(16)
    doc = latest(tv, active) if op in ("check", "automatic", "update") else component_release(tv, active)
    release = version(doc["version"])
    if "tag" not in doc or op in ("download", "icons"):
        tv.save(tv.STATE / "airplay-release.json", doc["files"]["airplay.zip"])
    current = version(active["version"])
    if automatic or op == "check":
        # The displayed check time is independent of the automatic retry schedule.
        stamp = time.time()
        record = {**tv.read(last), "checkedAt": stamp}
        tv.save(last, record)
        if not automatic:
            return {
                "prerelease": doc.get("prerelease", ""),
                "version": doc["version"] if newer(doc, active) else "",
                "build": doc["build"],
                "lastCheck": stamp,
            }
        if not newer(doc, active):
            return {}
    if op == "update":
        tv.require(
            newer(doc, active) and doc["version"] == req.get("version")
            and req.get("build", doc["build"]) == doc["build"],
            "Check for updates again",
        )
    tv.require(release >= current, "Older release")
    if op == "icons":
        tv.require(
            release >= version(active.get("iconsVersion", active["version"])),
            "Older icons",
        )
    name = {"icons": "icons.zip", "download": "airplay.zip"}.get(op, ipk.package_name(tv.ID, doc["version"]))
    with tempfile.TemporaryDirectory(
        dir=tv.WORK.parent, prefix=".suite-download-"
    ) as directory:
        path = Path(directory) / name
        if op in ("update", "automatic"):
            software = {"version": doc["version"], "build": doc["build"], "automatic": pref.exists()}
            progress(tv, token, 0, software)
            try:
                fetch(tv, doc, name, path, token, software)
                return stage_archive(tv, doc, path, False, automatic)
            except BaseException:
                tv.remove(tv.STATE / "software.json")
                raise
        progress(tv, token, 0)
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
