"""Read the finished IPK without extracting any paths into the host filesystem."""

import hashlib
import io
import json
import sys
import tarfile
from pathlib import Path

import lifecycle as tv
import native_abi


def verify(package, *, details=False):
    prefix = "usr/palm/applications/" + tv.ID + "/"
    hashes = {}
    package_info = "usr/palm/packages/" + tv.ID + "/packageinfo.json"
    manifest = info = registration = control = None
    with Path(package).open("rb") as stream:
        tv.require(stream.read(8) == b"!<arch>\n", "Not an IPK")
        for expected in (b"debian-binary", b"control.tar.gz", b"data.tar.gz"):
            header = stream.read(60)
            tv.require(len(header) == 60 and header[58:] == b"`\n"
                       and header[:16].rstrip(b" /") == expected, "Unexpected IPK member")
            size = int(header[48:58])
            tv.require(size > 0, "Invalid IPK member size")
            if expected == b"data.tar.gz":
                tv.require(stream.tell() + size + size % 2 == Path(package).stat().st_size,
                           "Extra or missing IPK data")
                break
            tv.require(size <= 1024**2, "Oversized IPK metadata")
            data = stream.read(size)
            stream.read(size % 2)
            if expected == b"debian-binary":
                tv.require(data == b"2.0\n", "Unknown IPK format")
                continue
            with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as meta:
                entries = [e for e in meta if not e.isdir()]
                tv.require(len(entries) == 1 and entries[0].isfile()
                           and entries[0].name.removeprefix("./") == "control", "Unexpected package scripts")
                fields = meta.extractfile(entries[0]).read().decode().splitlines()
                control = dict(line.split(": ", 1) for line in fields if ": " in line)
        with tarfile.open(fileobj=stream, mode="r|gz") as archive:
            for entry in archive:
                if entry.isdir():
                    continue
                tv.require(entry.isfile(), "Unexpected IPK link or device")
                path = entry.name.removeprefix("./")
                tv.require(all(part not in ("", ".", "..") for part in path.split("/"))
                           and "\\" not in path, "Invalid IPK path")
                if path == package_info:
                    tv.require(registration is None, "Duplicate registration")
                    registration = json.load(archive.extractfile(entry))
                    continue
                tv.require(path.startswith(prefix), "Unexpected IPK path: " + path)
                name = path[len(prefix) :]
                tv.require(name not in hashes, "Duplicate IPK file: " + name)
                content = archive.extractfile(entry).read()
                if name.endswith((".so", "/snoopy/alpha64")):
                    native_abi.check(name, content)
                if name == "app/screensaver/snoopy/alpha64":
                    tv.require(entry.mode & 0o111, "Alpha decoder must be executable")
                hashes[name] = {"sha256": hashlib.sha256(content).hexdigest(), "size": len(content)}
                if name == "bootstrap/runtime.json":
                    manifest = json.loads(content)
                if name == "appinfo.json":
                    info = json.loads(content)
    tv.require(
        info
        and manifest
        and registration
        and info["id"] == manifest["id"] == registration["id"] == registration["app"] == control["Package"] == tv.ID
        and info["version"] == manifest["version"] == registration["version"] == control["Version"]
        and info["type"] == "qml" and info["main"] == "app/main.qml"
        and all(info[k] in hashes for k in ("main", "icon", "largeIcon")),
        "Missing or inconsistent IPK metadata",
    )
    tv.require(
        hashes["bootstrap/lifecycle.py"]["sha256"] == manifest["managerSha256"]
        == tv.digest(Path(tv.__file__).read_bytes().replace(b"\r\n", b"\n")),
        "Unexpected bootstrap implementation",
    )
    expected = {"appinfo.json", "bootstrap/lifecycle.py", "bootstrap/runtime.json"}
    for group, names in (("hooks", tv.HOOKS), ("support", tv.COPIES)):
        tv.require({key.split("/", 1)[1] for key in manifest["files"] if key.startswith(group + "/")}
                   == set(names), "Incomplete IPK " + group)
    for key, entry in manifest["files"].items():
        group, name = key.split("/", 1)
        if group == "hooks":
            name = "bootstrap/" + key
        elif group == "support":
            name = "app/" + tv.COPIES[name]
        else:
            tv.require(group == "package", "Unexpected IPK component")
        expected.add(name)
        tv.require(hashes.get(name) == entry, "IPK content mismatch: " + name)
    tv.require(set(hashes) == expected, "Unexpected IPK files: " + str(sorted(set(hashes) - expected)[:5]))
    if details:
        return {
            "size": Path(package).stat().st_size,
            "unpacked": sum(item["size"] for item in hashes.values()),
            "sha256": tv.checksum(Path(package)),
            "manifest": hashes["bootstrap/runtime.json"]["sha256"],
            "manager": manifest["managerSha256"],
        }
    return manifest["build"]


if __name__ == "__main__":
    print("Verified", verify(sys.argv[1]))
