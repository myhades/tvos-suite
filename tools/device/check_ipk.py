"""Read the finished IPK without extracting any paths into the host filesystem."""

import hashlib
import json
import sys
import tarfile
from pathlib import Path

import lifecycle as tv


def verify(package):
    prefix = "usr/palm/applications/" + tv.ID + "/"
    hashes = {}
    manifest = info = None
    with Path(package).open("rb") as stream:
        tv.require(stream.read(8) == b"!<arch>\n", "Not an IPK")
        while header := stream.read(60):
            size = int(header[48:58])
            if header[:16].rstrip(b" /") == b"data.tar.gz":
                break
            stream.seek(size + size % 2, 1)
        else:
            raise ValueError("IPK has no payload")
        with tarfile.open(fileobj=stream, mode="r|gz") as archive:
            for entry in archive:
                if not entry.isfile():
                    continue
                path = entry.name.removeprefix("./")
                if not path.startswith(prefix):
                    continue
                name = path[len(prefix) :]
                tv.require(name not in hashes, "Duplicate IPK file: " + name)
                content = archive.extractfile(entry).read()
                if name == "app/screensaver/snoopy/alpha64":
                    tv.require(entry.mode & 0o111, "Alpha decoder must be executable")
                hashes[name] = hashlib.sha256(content).hexdigest()
                if name == "bootstrap/runtime.json":
                    manifest = json.loads(content)
                if name == "appinfo.json":
                    info = json.loads(content)
    tv.require(
        info
        and manifest
        and info["id"] == manifest["id"] == tv.ID
        and info["version"] == manifest["version"],
        "Missing or inconsistent IPK metadata",
    )
    tv.require(
        hashes.get("bootstrap/lifecycle.py") == manifest["managerSha256"]
        == tv.digest(Path(tv.__file__).read_bytes().replace(b"\r\n", b"\n")),
        "Unexpected bootstrap implementation",
    )
    for key, entry in manifest["files"].items():
        group, name = key.split("/", 1)
        if group == "hooks":
            name = "bootstrap/" + key
        elif group == "support":
            name = "app/" + tv.COPIES[name]
        else:
            tv.require(group == "package", "Unexpected IPK component")
        tv.require(hashes.get(name) == entry["sha256"], "IPK content mismatch: " + name)
    return manifest["build"]


if __name__ == "__main__":
    print("Verified", verify(sys.argv[1]))
