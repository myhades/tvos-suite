"""Sync one private, offline desktop preview snapshot from the configured LG."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import time
from urllib.request import urlopen
import uuid
from preview_shelf_cache import cache_feed, snapshot_feed

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / ".preview"


def cache_image(url):
    match = re.fullmatch(r"https://image\.tmdb\.org/t/p/(original|w[0-9]+)/([A-Za-z0-9_-]+\.(?:jpg|png|webp))", url)
    if not match:
        raise ValueError("Unexpected TMDB image address")
    dest = CACHE / "media" / match[1] / match[2]
    if dest.is_file() and dest.stat().st_size:
        return dest.relative_to(CACHE).as_posix()
    dest.parent.mkdir(parents=True, exist_ok=True)
    for attempt in range(3):
        try:
            with urlopen(url, timeout=35) as src, tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as out:
                temp = Path(out.name)
                try:
                    if not src.headers.get_content_type().startswith("image/"):
                        raise ValueError("Expected a TMDB image")
                    shutil.copyfileobj(src, out)
                    length = src.headers.get("Content-Length")
                    if not out.tell() or (length and out.tell() != int(length)):
                        raise IOError("Incomplete image")
                except BaseException:
                    out.close()
                    temp.unlink(missing_ok=True)
                    raise
            os.replace(temp, dest)
            return dest.relative_to(CACHE).as_posix()
        except OSError:
            if attempt == 2:
                raise
            time.sleep(1 + attempt)


def sync(host, identity):
    snapshots = CACHE / "snapshots"
    snapshots.mkdir(parents=True, exist_ok=True)
    name = uuid.uuid4().hex
    with tempfile.TemporaryDirectory(dir=CACHE) as temp:
        stage = Path(temp)
        archive = stage / "assets.tar.gz"
        with archive.open("wb") as out:
            subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-i", str(identity),
                            host, "python3 -"], input=(Path(__file__).with_name("preview_export.py")).read_bytes(),
                           stdout=out, check=True)
        data = stage / "data"
        with tarfile.open(archive, "r:gz") as source:
            for entry in source:
                if not entry.isfile():
                    raise ValueError("Unexpected archive member")
                source.extract(entry, data, filter="data")
        model = json.loads((data / "snapshot.json").read_text("utf-8"))
        cache_feed(snapshot_feed(host, data, ("-i", str(identity))), data)
        apps = json.loads((data / "apps.json").read_text("utf-8"))["apps"]
        for app in apps:
            for key in ("tileIcon", "tileBg", "storeTile"):
                if app.get(key) and not (data / app[key]).is_file():
                    raise FileNotFoundError(app[key])
        items = model["state"].get("tmdb", {}).get("items", {})
        entries = [item for group in items.values() for item in group]
        fields = [(item, key) for item in entries for key in ("backdrop", "card", "logo") if item.get(key)]
        urls = sorted({item[key] for item, key in fields})
        print(f"Copying {len(urls)} distinct images for {len(entries)} recommendations...", flush=True)
        with ThreadPoolExecutor(max_workers=6) as pool:
            local = dict(zip(urls, pool.map(cache_image, urls)))
        for item, key in fields:
            item[key] = local[item[key]]
        (data / "snapshot.json").write_text(json.dumps(model, ensure_ascii=False), "utf-8")
        data.rename(snapshots / name)
        pointer = stage / "current.txt"
        pointer.write_text(name, "ascii")
        os.replace(pointer, CACHE / "current.txt")
    print(f"Ready: {len(apps)} apps, {len(items)} providers, {len(entries)} recommendations. {snapshots / name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tv", help="SSH destination (default: git config tvos-suite.tv)")
    parser.add_argument("--identity", type=Path, default=Path.home() / ".ssh/id_ed25519")
    args = parser.parse_args()
    host = args.tv or subprocess.check_output(["git", "config", "--get", "tvos-suite.tv"], cwd=ROOT, text=True).strip()
    sync(host, args.identity.expanduser())
