"""Audit an installed library or stage authorized media for a Range-capable HTTPS origin."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import sys
import tempfile
from urllib.parse import urlsplit
from zipfile import ZipFile, ZipInfo
import zlib

from screen_resources import ROOT, SAVER, document, resources

sys.path.insert(0, str(SAVER))
from snoopy import library


def audit(cache, index):
    missing = 0
    hashes = {}
    for key in library.PACKAGE_KEYS:
        folder = library.assets(cache, key)
        files = library.package_files(key, index[key])
        count = 0
        for name, (_, _, size, crc, _) in files.items():
            path = folder / name
            if not path.is_file() or path.stat().st_size != size:
                continue
            digest = sha256()
            actual = 0
            with path.open("rb") as src:
                for block in iter(lambda: src.read(1024 * 1024), b""):
                    actual = zlib.crc32(block, actual)
                    digest.update(block)
            if actual != crc:
                raise ValueError(f"CRC mismatch for {path}")
            hashes[name] = digest.hexdigest()
            if "sha256" in index["source"] and hashes[name] != index["source"]["sha256"][name]:
                raise ValueError(f"SHA-256 mismatch for {path}")
            count += 1
        print(f"{key}  {count}/{len(files)} verified")
        missing += len(files) - count
    art = library.assets(cache, "base") / "halftone.png"
    pattern = art.read_bytes() if art.is_file() else b""
    valid = sha256(pattern).hexdigest() == index["source"]["patternSha256"]
    print("halftone  " + ("verified" if valid else "missing or changed"))
    if missing or not valid:
        raise ValueError(f"{missing} missing or wrong-size media files. Complete all four inputs before staging.")
    return hashes, pattern


def stage(cache, catalog, hashes, pattern, origin, output):
    resources.secure(origin)
    if urlsplit(origin).query or urlsplit(origin).fragment:
        raise ValueError("Use a permanent HTTPS directory URL without a query or fragment")
    origin = origin.rstrip("/")
    output = output.resolve()
    if output.exists() or not output.is_relative_to(ROOT / "dist"):
        raise ValueError("Choose a new directory under dist/")
    index = catalog["snoopy"]
    scratch = ROOT / ".preview/tmp"
    scratch.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch, prefix="snoopy-") as work:
        result = Path(work) / "mirror"
        public = result / "media"
        configs = result / "catalog"
        public.mkdir(parents=True)
        configs.mkdir()
        archive = public / "media.zip"
        # Keep each package contiguous so the TV can merge nearby requests.
        with ZipFile(archive, "x", allowZip64=True) as dest:
            for key in library.PACKAGE_KEYS:
                for name, entry in sorted(library.package_files(key, index[key]).items()):
                    info = ZipInfo(name)
                    digest = sha256()
                    with (library.assets(cache, key) / name).open("rb") as src, dest.open(info, "w") as out:
                        for block in iter(lambda: src.read(1024 * 1024), b""):
                            digest.update(block)
                            out.write(block)
                    if digest.hexdigest() != hashes[name]:
                        raise ValueError(f"Source changed while staging {name}")
                    entry[:] = [info.header_offset, info.compress_size, info.file_size, info.CRC, info.compress_type]
        (public / "halftone.png").write_bytes(pattern)
        index["source"] = dict(url=origin + "/media.zip", size=archive.stat().st_size, sha256=hashes,
                               pattern=origin + "/halftone.png", patternSha256=sha256(pattern).hexdigest())
        resources.validate(catalog)
        for name, data in [("source", index["source"]), ("pack", dict(base=index["base"], films=index["theater"])),
                           ("extra", index["extra"])]:
            (configs / (name + ".json")).write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
        output.parent.mkdir(exist_ok=True, parents=True)
        result.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path, help="Local library containing base, theater and extra")
    parser.add_argument("--origin", help="Versioned HTTPS directory for the two media objects")
    parser.add_argument("--output", type=Path, help="New directory under dist/ for local staging only")
    args = parser.parse_args()
    if bool(args.origin) != bool(args.output):
        parser.error("Provide both --origin and --output or neither for an audit")
    try:
        doc = document()
        hashes, pattern = audit(args.cache, doc["snoopy"])
        if args.origin:
            stage(args.cache, doc, hashes, pattern, args.origin, args.output)
    except (OSError, ValueError) as error:
        raise SystemExit(str(error))
