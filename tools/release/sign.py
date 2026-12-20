"""Create the release catalog from the same manifest as the IPK."""

import argparse
import base64
import json
import os
from pathlib import Path
import sys
import zipfile

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/device"))
import lifecycle as tv
import payload
import check_ipk

KEY = ROOT / "app/platform/webos/maintenance/release.pub"


def check_key(key):
    if (
        not isinstance(key, Ed25519PrivateKey)
        or key.public_key()
        .public_bytes(
            serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo
        )
        .strip()
        != KEY.read_bytes().strip()
    ):
        raise ValueError("Signing key does not match the pinned public key")


def build(directory, key):
    check_key(key)
    manifest, files = payload.runtime()
    version = manifest["version"]
    ipk = directory / f"{tv.ID}_{version}_all.ipk"
    if check_ipk.verify(ipk) != manifest["build"]:
        raise ValueError("Build IPK from this checkout first")
    with zipfile.ZipFile(directory / "airplay.zip") as air:
        if json.loads(air.read("component.json"))["id"] != "airplay" or air.testzip():
            raise ValueError("Invalid AirPlay artifact")
    with (
        zipfile.ZipFile(directory / "runtime.zip", "w", zipfile.ZIP_DEFLATED) as core,
        zipfile.ZipFile(directory / "icons.zip", "w", zipfile.ZIP_DEFLATED) as icons,
    ):
        core.writestr("manifest.json", json.dumps(manifest, sort_keys=True))
        core.writestr("lifecycle.py", payload.source_bytes(Path(tv.__file__)))
        for name, path in sorted(files.items()):
            data = path if isinstance(path, bytes) else payload.source_bytes(path)
            if tv.digest(data) != manifest["files"][name]["sha256"]:
                raise ValueError("Payload changed during packaging")
            core.writestr(name, data)
            if name.startswith("package/assets/icon-packs/"):
                icons.writestr(name, data)
    catalog = {
        "format": 1,
        "id": tv.ID,
        "version": version,
        "build": manifest["build"],
        "files": {},
    }
    for path in [
        ipk,
        *(directory / (name + ".zip") for name in ("runtime", "icons", "airplay")),
    ]:
        catalog["files"][path.name] = {
            "size": path.stat().st_size,
            "sha256": tv.checksum(path),
        }
    data = json.dumps(catalog, sort_keys=True, separators=(",", ":")).encode()
    envelope = {
        "payload": base64.b64encode(data).decode(),
        "signature": base64.b64encode(key.sign(data)).decode(),
    }
    (directory / "release.json").write_text(json.dumps(envelope))
    (directory / "sha256sums").write_text(
        "".join(
            f"{tv.checksum(directory / name)}  {name}\n"
            for name in (*catalog["files"], "release.json")
        )
    )
    print(manifest["build"], version)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--key", type=Path)
    parser.add_argument("--dist", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    pem = (
        args.key.read_bytes()
        if args.key
        else os.environ.pop("TVOS_SUITE_SIGNING_KEY").encode()
    )
    build(args.dist, serialization.load_pem_private_key(pem, password=None))
