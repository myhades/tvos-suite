"""Manage the local library of 1080p SDR Aerials."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import ssl
import sys
import time
from urllib.parse import urlparse
from urllib.request import Request, urlopen

AERIAL_ID = re.compile(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}")


AUTO_LIMIT = 512_000_000
STAGE_LIMIT = 256_000_000
AUTO_RESERVE = 256_000_000
MANUAL_RESERVE = 64 * 1024 * 1024
AUTO_SLOTS = 2


class DownloadCancelled(Exception):
    pass


def cancel_download(directory, token):
    (directory / (".cancel-" + token)).touch()
    cutoff = time.time() - 86400
    for marker in directory.glob(".cancel-*"):
        try:
            if marker.stat().st_mtime < cutoff:
                marker.unlink(missing_ok=True)
        except FileNotFoundError:
            pass


def open_asset(url, catalog):
    if urlparse(url).hostname != 'sylvan.apple.com' or not url.startswith('https://'):
        raise ValueError('Unexpected catalog origin')
    tls = ssl.create_default_context()
    tls.load_verify_locations(str(catalog.with_name('apple-root.pem')))
    return urlopen(Request(url, headers={'Accept-Encoding': 'identity'}), context=tls, timeout=30)


def aerials(catalog):
    try:
        doc = json.loads((catalog.parent.parent / "screensaver/resources.json").read_bytes())
        if doc["format"] == 1 and doc["id"] == "io.github.myhades.tvossuite.screensavers" and doc["aerials"]:
            return doc["aerials"]
    except (OSError, ValueError, TypeError, KeyError):
        pass
    return json.loads(catalog.read_bytes())


def thumbnails(group, catalog, directory):
    directory.mkdir(parents=True, exist_ok=True)
    entries = [a for a in aerials(catalog) if a['group'] == group]

    def save(item):
        if any((directory / (item['id'] + ext)).exists() for ext in ('.png', '.jpg')):
            return
        try:
            with open_asset(item['preview'], catalog) as response:
                data = response.read(6*1024*1024 + 1)
            if len(data) > 6*1024*1024:
                return
            ext = '.png' if data.startswith(b'\x89PNG') else '.jpg' if data.startswith(b'\xff\xd8') else ''
            if ext:
                with tempfile.NamedTemporaryFile(dir=directory, delete=False, suffix='.part') as output:
                    output.write(data)
                os.replace(output.name, directory / (item['id'] + ext))
        except OSError:
            return

    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(save, entries))


def write_json(path, data):
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as output:
            temporary = Path(output.name)
            json.dump(data, output)
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary, path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


@contextmanager
def library_lock(directory):
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".library.lock").open("a+b") as lock:
        if os.name == "nt":
            import msvcrt
            lock.seek(0)
            msvcrt.locking(lock.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl
            fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def automatic_library(directory):
    index = directory / "rotation.json"
    recorded = json.loads(index.read_text("utf-8")) if index.exists() else {}
    return {key: (directory / "auto" / (key + ".mov")).stat().st_size for key in recorded
            if AERIAL_ID.fullmatch(key) and (directory / "auto" / (key + ".mov")).is_file()}


def collect_automatic(directory, keep):
    for path in (directory / "auto").glob("*.mov"):
        if AERIAL_ID.fullmatch(path.stem) and path.stem not in keep:
            path.unlink(missing_ok=True)


def discard_stage(directory):
    for path in directory.glob(".rotation-*.part"):
        path.unlink(missing_ok=True)


def download_movie(asset_id, target, catalog, reserve, check_cancelled, limit=None):
    if not AERIAL_ID.fullmatch(asset_id):
        raise ValueError("Invalid Aerial ID")
    item = next(entry for entry in aerials(catalog) if entry["id"] == asset_id)
    tmp = None
    try:
        check_cancelled()
        with open_asset(item["url"], catalog) as response:
            check_cancelled()
            size = int(response.headers.get("Content-Length") or 0)
            usable = shutil.disk_usage(target.parent).free - reserve
            if size < 12 or size > usable or (limit is not None and size > limit):
                if limit is not None:
                    return "skipped"
                raise ValueError("Unknown size or insufficient space")
            # An interrupted staging job leaves a file the next worker can identify and discard.
            prefix = ".rotation-" if limit is not None else ".download-"
            with tempfile.NamedTemporaryFile(dir=target.parent, prefix=prefix, suffix=".part", delete=False) as output:
                tmp = Path(output.name)
                header = response.read(12)
                if header[4:8] != b"ftyp" or len(header) != 12:
                    raise ValueError("Invalid movie")
                output.write(header)
                remaining = size - len(header)
                read_chunk = getattr(response, "read1", response.read)
                while remaining:
                    check_cancelled()
                    chunk = read_chunk(min(remaining, 512 * 1024))
                    if not chunk:
                        raise ValueError("Incomplete movie")
                    output.write(chunk)
                    remaining -= len(chunk)
                if response.read(1):
                    raise ValueError("Unexpected movie size")
                output.flush()
                os.fsync(output.fileno())
        check_cancelled()
        os.replace(tmp, target)
        return "ready"
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)


def stage_auto(asset_id, catalog, directory, check_cancelled):
    current = automatic_library(directory)
    collect_automatic(directory, current)
    discard_stage(directory)
    if asset_id in current or (directory / (asset_id + ".mov")).is_file():
        return "skipped"
    return download_movie(asset_id, directory / (".rotation-" + asset_id + ".part"),
                          catalog, AUTO_RESERVE, check_cancelled, STAGE_LIMIT)


def publish_auto(command, directory, check_cancelled):
    asset_id, _, victim = command.partition("--")
    if not AERIAL_ID.fullmatch(asset_id) or (victim and not AERIAL_ID.fullmatch(victim)):
        raise ValueError("Invalid rotation request")
    current = automatic_library(directory)
    collect_automatic(directory, current)
    stage = directory / (".rotation-" + asset_id + ".part")
    if not stage.is_file() or asset_id in current or (directory / (asset_id + ".mov")).is_file():
        discard_stage(directory)
        return "skipped"
    if victim and victim not in current:
        discard_stage(directory)
        return "skipped"
    size = stage.stat().st_size
    replacement = {key: bytes_used for key, bytes_used in current.items() if key != victim}
    replacement[asset_id] = size
    if size > STAGE_LIMIT or len(replacement) > AUTO_SLOTS or sum(replacement.values()) > AUTO_LIMIT:
        discard_stage(directory)
        return "skipped"
    destination = directory / "auto" / (asset_id + ".mov")
    destination.parent.mkdir(exist_ok=True)
    check_cancelled()
    os.replace(stage, destination)
    try:
        # This is the commit point. Until the index changes, the old files are still playable.
        check_cancelled()
        write_json(directory / "rotation.json", replacement)
    except (OSError, DownloadCancelled):
        destination.unlink(missing_ok=True)
        raise
    try:
        collect_automatic(directory, replacement)
    except OSError as error:
        # The replacement is already published. The next job retries cleanup before staging.
        print("Aerial cleanup deferred:", error, file=sys.stderr)
    return "ready"


def remove(asset_id, directory):
    if asset_id != "all" and not AERIAL_ID.fullmatch(asset_id):
        raise ValueError("Invalid Aerial ID")
    current = automatic_library(directory)
    remaining = {} if asset_id == "all" else {key: size for key, size in current.items() if key != asset_id}
    if remaining != current:
        write_json(directory / "rotation.json", remaining)
    collect_automatic(directory, remaining)
    files = directory.glob("*.mov") if asset_id == "all" else [directory / (asset_id + ".mov")]
    for path in files:
        if AERIAL_ID.fullmatch(path.stem):
            path.unlink(missing_ok=True)
    if asset_id == "all":
        discard_stage(directory)
    return "ready"


def run(job, token, catalog, directory):
    if not re.fullmatch(r"[A-Za-z0-9-]{1,96}", job):
        raise ValueError("Invalid request")
    if job in ("Cities", "Landscapes", "Underwater", "Space"):
        thumbnails(job, catalog, directory.parent / "thumbnails")
        return
    result_file = directory / (job + ".json")
    directory.mkdir(parents=True, exist_ok=True)
    if job == "cancel":
        if not re.fullmatch(r"[0-9]{10,16}", token):
            raise ValueError("Invalid cancellation token")
        cancel_download(directory, token)
        return
    cancel_marker = directory / (".cancel-" + token)

    def check_cancelled():
        if cancel_marker.is_file():
            raise DownloadCancelled

    result = {"request": token, "id": job, "state": "failed"}
    with library_lock(directory):
        try:
            if job.startswith("remove-"):
                result["state"] = remove(job[len("remove-"):], directory)
            elif job.startswith("stage-"):
                result["state"] = stage_auto(job[len("stage-"):], catalog, directory, check_cancelled)
            elif job.startswith("publish-"):
                result["state"] = publish_auto(job[len("publish-"):], directory, check_cancelled)
            elif job == "discard-stage":
                discard_stage(directory)
                collect_automatic(directory, automatic_library(directory))
                result["state"] = "ready"
            elif AERIAL_ID.fullmatch(job):
                target = directory / (job + ".mov")
                result["state"] = "ready" if target.is_file() else download_movie(
                    job, target, catalog, MANUAL_RESERVE, check_cancelled)
            else:
                raise ValueError("Invalid Aerial ID")
        except DownloadCancelled:
            if job.startswith("publish-"):
                discard_stage(directory)
            result["state"] = "cancelled"
        finally:
            if job.startswith(("publish-", "remove-")):
                try:
                    result["automatic"] = automatic_library(directory)
                except (OSError, ValueError):
                    pass
            write_json(result_file, result)
            cancel_marker.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("id")
    parser.add_argument("request")
    parser.add_argument("catalog", type=Path)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]{10,16}", args.request):
        parser.error("Invalid request token")
    run(args.id, args.request, args.catalog, args.directory)
