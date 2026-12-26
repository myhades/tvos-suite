"""Build the independent catalog or probe public resources without credentials."""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import ssl
import sys
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
SAVER = ROOT / "app/screensaver"
sys.path[:0] = [str(ROOT / "app/platform/webos/maintenance"), str(ROOT / "app/platform/webos/inventory")]
import resources
import store_icons
sys.path.insert(0, str(SAVER))
from snoopy.library import HTTP_HEADERS

APPLE_TLS = ssl.create_default_context()
APPLE_TLS.load_verify_locations(str(SAVER / "aerials/apple-root.pem"))


def document():
    def read(name):
        return json.loads((SAVER / name).read_bytes())
    pack = read("snoopy/pack.json")
    return resources.validate(dict(
        id=resources.KIND, format=1, revision=time.time_ns() // 1_000_000,
        aerials=read("aerials/catalog.json"),
        snoopy=dict(source=read("snoopy/source.json"), base=pack["base"],
                    theater=pack["films"], extra=read("snoopy/extra.json")),
    ))


def sign_document(doc):
    from cryptography.hazmat.primitives import serialization
    from sign import check_key
    key = serialization.load_pem_private_key(os.environ.pop("TVOS_SUITE_SIGNING_KEY").encode(), password=None)
    check_key(key)
    data = json.dumps(doc, separators=(",", ":"), sort_keys=True).encode()
    envelope = json.dumps(dict(payload=base64.b64encode(data).decode(),
                               signature=base64.b64encode(key.sign(data)).decode())).encode()
    if len(envelope) > resources.LIMIT:
        raise ValueError("Catalog exceeds device limit")
    Path(resources.ASSET).write_bytes(envelope)


def probe(label, url, kind, offset=0, size=None):
    headers = HTTP_HEADERS if size else {"Accept-Encoding": "identity"}
    request = Request(url, headers={**headers, "Range": f"bytes={offset}-{offset+31}"})
    with urlopen(request, timeout=18, context=None if size else APPLE_TLS) as reply:
        if reply.geturl().split(":")[0] != "https":
            raise ValueError("unexpected redirect")
        if size:
            if (reply.status != 206 or reply.headers.get("Content-Range") != f"bytes {offset}-{offset+31}/{size}"
                    or reply.read(4) != b"PK\x03\x04"):
                raise ValueError("archive range or ZIP header changed")
        elif reply.status not in (200, 206) or not reply.headers.get_content_type().startswith(kind):
            raise ValueError("unexpected media response")


def checks(doc):
    for item in doc["aerials"]:
        for name, kind in (("url", "video/"), ("preview", "image/")):
            yield item["id"] + " " + name, probe, (item[name], kind)
    snoopy = doc["snoopy"]
    source = snoopy["source"]
    for key in ("base", "theater", "extra"):
        groups = [snoopy[key]] if key == "base" else [film["files"] for film in snoopy[key].values()]
        offsets = sorted(row[0] for group in groups for row in group.values())
        for offset in (offsets[0], offsets[-1]):
            yield f"{key} offset {offset}", probe, (source["url"], None, offset, source["size"])

    def pattern(label):
        with urlopen(Request(source["pattern"], headers=HTTP_HEADERS), timeout=18) as reply:
            if hashlib.sha256(reply.read(1024 * 1024 + 1)).hexdigest() != source["patternSha256"]:
                raise ValueError("pattern changed")
    yield "halftone", pattern, ()


def service_check(label, url, expected):
    # No account data or API keys. For protected APIs check the authentication boundary only.
    try:
        response = urlopen(url, timeout=15)
    except HTTPError as exc:
        response = exc
    with response:
        if response.status != expected or response.headers.get_content_type() != "application/json":
            raise ValueError(f"unexpected HTTP {response.status}")


def store_check(label):
    store_id = store_icons.BUILTIN["netflix"]
    page = store_icons.get(f"https://apps.apple.com/us/app/id{store_id}?platform=tv")
    if not store_icons.own_tv_icon(page, store_id):
        raise ValueError("App Store TV artwork not found")
    if not store_icons.search("Netflix"):
        raise ValueError("App Store search failed")


def run(test):
    label, fn, args = test
    for attempt in range(3):
        try:
            fn(label, *args)
            return True
        except Exception as exc:
            if attempt == 2:
                print(f"::error::{label} failed ({type(exc).__name__}, {exc})", flush=True)
                return False
            time.sleep(2 ** attempt)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["check", "sign", "validate", "catalog-check"])
    args = parser.parse_args()
    doc = document()
    if args.action == "sign":
        sign_document(doc)
    elif args.action in ("check", "catalog-check"):
        tasks = list(checks(doc))
        if args.action == "check":
            tasks.extend([
                ("App Store", store_check, ()),
                ("Spotify accounts", service_check, ("https://accounts.spotify.com/.well-known/openid-configuration", 200)),
                ("Spotify API", service_check, ("https://api.spotify.com/v1/me", 401)),
                ("TMDB API", service_check, ("https://api.themoviedb.org/3/configuration", 401)),
            ])
        with ThreadPoolExecutor(5) as pool:
            results = list(pool.map(run, tasks))
        print(f"{sum(results)}/{len(results)} public resource checks passed")
        sys.exit(0 if all(results) else 1)
