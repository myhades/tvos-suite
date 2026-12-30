"""Validate and install data-only screen saver catalogs, separately from software releases."""
import base64
import json
import os
from pathlib import Path
import re
import tempfile
import time
from urllib.parse import urlsplit

ASSET = "resources-v2.json"
URL = "https://github.com/myhades/tvos-suite/releases/download/screensaver-catalog/" + ASSET
DIRECTORY = Path("/var/lib/tvos-suite/screensaver")
LIMIT = 2 * 1024 * 1024
KIND = "io.github.myhades.tvossuite.screensavers"


def require(condition):
    if not condition:
        raise ValueError("Invalid screen saver catalog")


def secure(url, domain=None):
    target = urlsplit(url)
    require(target.scheme == "https" and target.hostname and not target.username and not target.password)
    if domain:
        require(target.hostname == domain)


def validate(doc):
    require(doc["id"] == KIND and doc["format"] == 1 and type(doc["revision"]) is int and doc["revision"] > 0)
    seen = set()
    for item in doc["aerials"]:
        ident = item["id"]
        require(re.fullmatch(r"[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}", ident) and ident not in seen)
        seen.add(ident)
        require(item["group"] in ("Cities", "Landscapes", "Space", "Underwater"))
        require(isinstance(item["names"], dict) and isinstance(item["title"], str))
        secure(item["url"], "sylvan.apple.com")
        secure(item["preview"], "sylvan.apple.com")
    require(seen)
    data = doc["snoopy"]
    source = data["source"]
    secure(source["url"])
    secure(source["pattern"])
    require(re.fullmatch("[0-9a-f]{64}", source["patternSha256"]))
    require(type(source["size"]) is int and source["size"] > 0)
    groups = [data["base"]]
    for key in ("theater", "extra"):
        require(data[key])
        for title, movie in data[key].items():
            require(re.fullmatch("[A-Za-z0-9_-]+", title))
            require(title + ".mov" in movie["files"])
            groups.append(movie["files"])
    if "sha256" in source:
        hashes = source["sha256"]
        require(isinstance(hashes, dict) and set(hashes) == {name for files in groups for name in files})
        require(all(isinstance(value, str) and re.fullmatch("[0-9a-f]{64}", value)
                    for value in hashes.values()))
    for files in groups:
        require(files)
        for name, entry in files.items():
            require(re.fullmatch(r"[A-Za-z0-9_.-]+[.](mov|m4a)", name))
            require(len(entry) == 5 and all(type(n) is int for n in entry))
            offset, length, size, crc, method = entry
            require(offset >= 0 and length > 0 and offset + length + 1024 <= source["size"])
            require(size > 0 and 0 <= crc < 2**32 and method in (0, 8))
    return doc


def install(raw, directory):
    from updates import verify_signature
    require(len(raw) <= LIMIT)
    envelope = json.loads(raw)
    payload = base64.b64decode(envelope["payload"], validate=True)
    verify_signature(payload, base64.b64decode(envelope["signature"], validate=True))
    doc = validate(json.loads(payload))
    dest = directory / "resources.json"
    try:
        previous = validate(json.loads(dest.read_bytes()))
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        previous = None
    if previous and previous["revision"] >= doc["revision"]:
        return False
    path = None
    try:
        with tempfile.NamedTemporaryFile(dir=directory, delete=False) as out:
            path = Path(out.name)
            out.write(payload)
            out.flush()
            os.fsync(out.fileno())
        path.chmod(0o644)
        os.replace(path, dest)
    finally:
        if path:
            path.unlink(missing_ok=True)
    return True


def refresh(directory):
    from updates import request
    directory.mkdir(parents=True, exist_ok=True)
    marker = directory / ".resources-check"
    if marker.exists() and 0 <= time.time() - marker.stat().st_mtime < 86400:
        return
    marker.touch()
    with request(URL) as response:
        install(response.read(LIMIT + 1), directory)


if __name__ == "__main__":
    try:
        refresh(DIRECTORY)
    except Exception as error:
        print("Screen saver catalog unchanged:", type(error).__name__)
