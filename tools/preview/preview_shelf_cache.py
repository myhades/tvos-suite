"""Cache a preview-safe Top Shelf document and its images beside the current device snapshot."""
import argparse
import base64
import sqlite3
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from http.client import IncompleteRead
import json
from pathlib import Path
import subprocess
from urllib.parse import urlparse
from urllib.request import Request, urlopen

from preview_paths import CACHE, ROOT, staged_output

IMAGE_FIELDS = ("card", "largeCard", "backdrop", "logo")


def read_tv(host, ssh_options=()):
    # Run the same adapter even on a TV that still has an older launcher installed.
    providers = (ROOT / "app/shelf/provider_webos.py").read_text("utf-8").partition('if __name__ == "__main__":')[0]
    defaults = json.loads((ROOT / "app/shelf/defaults.json").read_bytes())
    providers = "DEFAULTS = " + repr(defaults) + "\n" + providers
    exporter = Path(__file__).with_name("preview_export.py").read_text("utf-8").partition('if __name__ == "__main__":')[0]
    kodi = (ROOT / "app/shelf/provider_kodi.py").read_text("utf-8").partition('if __name__ == "__main__":')[0]
    task = """
path = DATA / 'shelf-content.json'
feeds = json.loads(path.read_text())['apps'] if path.is_file() else {}
for app, rule in DEFAULTS.items():
    if feeds.get(app, {}).get('source') == 'custom':
        continue
    if app == APP:
        feeds[app] = kodi_shelf()
    else:
        source = rule["source"]
        matching = source.get("enrichment") == "tmdb"
        feeds[app] = read_native(app, matching)
        feeds[app]["matchFilms"] = matching
print(json.dumps(strip_actions(feeds)))
"""
    raw = subprocess.check_output(["ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", *ssh_options, host, "python3 -"],
                                  input=(providers + "\n" + exporter + "\n" + kodi + task).encode(), timeout=180)
    doc = json.loads(raw)
    import sys
    sys.path.insert(0, str(ROOT / "app/shelf"))
    import adapters
    for app, rule in defaults.items():
        if doc["apps"][app].get("source") == "webos":
            doc["apps"][app] = adapters.project(doc["apps"][app], rule["presentation"])
    return doc


def image_type(data):
    if data.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return ".webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return ".gif"
    raise ValueError("Unsupported image")


def cache_image(url, directory):
    digest = sha256(url.encode()).hexdigest()
    cached = next(directory.glob(digest + ".*"), None)
    if cached and cached.is_file() and cached.stat().st_size:
        return cached.as_uri()
    if url.startswith("data:image/"):
        raw = base64.b64decode(url.split(",", 1)[1], validate=True)
        path = directory / (digest + image_type(raw))
        with staged_output(path) as staged:
            staged.write_bytes(raw)
        return path.as_uri()
    if urlparse(url).scheme not in ("https", "http"):
        raise ValueError("Expected an HTTP artwork URL")
    request = Request(url, headers={"User-Agent": "Mozilla/5.0", "Accept": "image/*"})
    for attempt in range(2):
        try:
            with urlopen(request, timeout=16) as reply:
                length = reply.headers.get("Content-Length")
                raw = reply.read(32 * 1024 * 1024 + 1)
                if len(raw) > 32 * 1024 * 1024 or (length is not None and len(raw) != int(length)):
                    raise ValueError("Incomplete or oversized artwork")
            break
        except (OSError, IncompleteRead):
            if attempt:
                raise
    path = directory / (digest + image_type(raw))
    with staged_output(path) as staged:
        staged.write_bytes(raw)
    return path.as_uri()


def cache_feed(doc, snapshot):
    images = CACHE / "media/native"
    images.mkdir(exist_ok=True, parents=True)
    fields = [(item, key) for feed in doc["apps"].values() for group in feed.get("sections", [feed])
              for row in group["items"] for item in (row, row.get("tmdbMatch") or {})
              for key in IMAGE_FIELDS if item.get(key)]
    urls = dict.fromkeys(item[key] for item, key in fields)
    def download(url):
        try:
            return cache_image(url, images)
        except (OSError, ValueError, IncompleteRead) as exc:
            print(f"Could not cache image from {urlparse(url).hostname}: {type(exc).__name__}", flush=True)
            return None
    with ThreadPoolExecutor(max_workers=8) as pool:
        local = dict(zip(urls, pool.map(download, urls)))
    count = sum(bool(path) for path in local.values())
    if any(not local[item[key]] for item, key in fields if key != "largeCard" or not item.get("card")):
        raise RuntimeError(f"Downloaded {count}/{len(local)} images. Previous shelf retained.")
    for item, key in fields:
        if local[item[key]]:
            item[key] = local[item[key]]
        else:
            del item[key]
    with staged_output(snapshot / "shelf-content.json") as staged:
        staged.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")
    print(f"Cached {count} distinct images for {len(doc['apps'])} providers.", flush=True)


def snapshot_feed(host, snapshot, ssh_options=()):
    document = read_tv(host, ssh_options)
    key_file = CACHE / "tvos_suite/config/tmdb.key"
    key = key_file.read_text().strip() if key_file.is_file() else subprocess.check_output(
        ["ssh", "-T", "-o", "BatchMode=yes", *ssh_options, host, "if test -r /media/internal/tvos_suite/config/tmdb.key; then cat /media/internal/tvos_suite/config/tmdb.key; fi"], text=True).strip()
    if not key:
        return document
    model = json.loads((snapshot / "snapshot.json").read_text("utf-8"))
    prefs = model["state"].get("prefs", {})
    # Prefer desktop settings when the user has changed their preview language.
    for dbpath in (CACHE / "local-state" / snapshot.name).rglob("*.sqlite"):
        with sqlite3.connect(dbpath.as_uri() + "?mode=ro", uri=True) as db:
            if db.execute("SELECT 1 FROM sqlite_master WHERE name='kv'").fetchone():
                row = db.execute("SELECT v FROM kv WHERE k='prefs'").fetchone()
                if row:
                    prefs = json.loads(row[0])
                    break
    payload = json.dumps(dict(doc=document, key=key, prefs=prefs, region=model["region"], language=model["language"]))
    proc = subprocess.run(["node", str(Path(__file__).with_name("match-shelves.cjs"))],
                          input=payload.encode(), stdout=subprocess.PIPE, check=True)
    return json.loads(proc.stdout)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tv", help="SSH destination (default: git config tvos-suite.tv)")
    parser.add_argument("--feed", type=Path, help="Cache an already exported preview-safe document")
    args = parser.parse_args()
    snapshot = CACHE / "snapshots" / (CACHE / "current.txt").read_text("ascii").strip()
    if args.feed:
        document = json.loads(args.feed.read_text("utf-8"))
    else:
        host = args.tv or subprocess.check_output(["git", "config", "tvos-suite.tv"], cwd=ROOT, text=True).strip()
        document = snapshot_feed(host, snapshot)
    cache_feed(document, snapshot)
