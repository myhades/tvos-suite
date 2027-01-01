"""Password-protected user archives. Use the same authenticated format on the workstation and TV."""

import base64
import getpass
import io
import json
import os
import re
import shutil
import tempfile
from pathlib import Path

BACKUPS = Path("/media/internal/tvos_suite/backups")
MAGIC = b"TVOSSUITE\x01"
NAME = re.compile(r"[\w .()-]{1,140}\.tvossuite")


class AuthenticationError(ValueError):
    """The supplied password could not authenticate the archive."""


def backup_paths(directory):
    if directory.resolve() != directory:
        return {}
    return {p.name: p for p in directory.glob("*.tvossuite")
            if NAME.fullmatch(p.name) and not p.is_symlink() and p.is_file()}


def backups(directory):
    return sorted(backup_paths(directory), reverse=True)


def cipher(password, salt):
    try:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        from cryptography.hazmat.primitives.kdf.scrypt import Scrypt
    except ImportError:
        from backup_crypto import OpenSSLCipher

        return OpenSSLCipher(password.encode(), salt)
    return AESGCM(
        Scrypt(salt=salt, length=32, n=2**16, r=8, p=1).derive(password.encode())
    )


def seal(doc, password):
    salt, nonce = os.urandom(16), os.urandom(12)
    header = MAGIC + salt + nonce
    return header + cipher(password, salt).encrypt(
        nonce, json.dumps(doc).encode(), header
    )


def unseal(data, password):
    if data.startswith(STREAM):
        return unpack(io.BytesIO(data), password, None)
    try:
        from cryptography.exceptions import InvalidTag
    except ImportError:
        InvalidTag = ValueError

    offset = len(MAGIC)
    if not data.startswith(MAGIC) or len(data) < offset + 44:
        raise ValueError("Invalid archive")
    header = data[: offset + 28]
    try:
        raw = cipher(password, header[offset : offset + 16]).decrypt(
            header[-12:], data[len(header) :], header
        )
    except InvalidTag:
        raise AuthenticationError("Wrong password or damaged archive") from None
    return json.loads(raw)


# v2 authenticates the manifest first, then each ordered block under a fresh
# per-archive key. No album-sized base64 object is needed on the television.
STREAM = b"TVOSSUITE\x02"
BLOCK = 1024 * 1024
MAX_META = 16 * BLOCK


class NoSpace(OSError):
    pass


def check_space(directory, size):
    usage = shutil.disk_usage(directory)
    reserve = max(256 * BLOCK, min(usage.total // 20, 1024 * BLOCK))
    if usage.free < size + reserve:
        raise NoSpace("Insufficient storage")


def store(path, doc, password):
    uploads = {k:v for k,v in doc["files"].items() if isinstance(v, Path)}
    sizes = {k:v.stat().st_size for k,v in uploads.items()}
    meta = dict(doc, files={k:v for k,v in doc["files"].items() if k not in uploads}, uploads=sizes)
    raw = json.dumps(meta, separators=(",", ":")).encode()
    if len(raw) > MAX_META:
        raise ValueError("Backup index too large")
    salt = os.urandom(16)
    header = STREAM + salt + len(raw).to_bytes(4, "big")
    needed = len(header) + len(raw) + 16 + sum(n + 16*((n+BLOCK-1)//BLOCK) for n in sizes.values())
    check_space(path.parent, needed)
    aes = cipher(password, salt)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        tmp = Path(out.name)
        try:
            out.write(header)
            out.write(aes.encrypt(bytes(12), raw, header))
            index = 0
            remaining = needed - out.tell()
            for name, source in uploads.items():
                with source.open("rb") as src:
                    left = sizes[name]
                    while left:
                        n = min(left, BLOCK)
                        block = src.read(n)
                        if len(block) != n:
                            raise ValueError("Upload changed during export")
                        if index and index % 8 == 0:
                            check_space(path.parent, remaining)
                        index += 1
                        out.write(aes.encrypt(index.to_bytes(12, "big"), block, header))
                        remaining -= n + 16
                        left -= n
                    if src.read(1):
                        raise ValueError("Upload changed during export")
            check_space(path.parent, 0)
            out.flush()
            os.fsync(out.fileno())
            out.close()
            tmp.replace(path)
        finally:
            out.close()
            tmp.unlink(missing_ok=True)


def unpack(stream, password, stage):
    def take(size):
        value = stream.read(size)
        if len(value) != size:
            raise ValueError("Incomplete backup")
        return value

    header = take(len(STREAM)+20)
    if not header.startswith(STREAM):
        stream.seek(0)
        data = stream.read(64 * BLOCK + 1)
        if len(data) > 64 * BLOCK:
            raise ValueError("Oversized legacy archive")
        if stage is not None:
            check_space(stage, len(data))
        return unseal(data, password)
    size = int.from_bytes(header[-4:], "big")
    if size > MAX_META:
        raise ValueError("Backup index too large")
    aes = cipher(password, header[-20:-4])
    try:
        from cryptography.exceptions import InvalidTag
    except ImportError:
        InvalidTag = ValueError

    def decrypt(index, size):
        block = take(size + 16)
        try:
            return aes.decrypt(index.to_bytes(12, "big"), block, header)
        except (InvalidTag, ValueError):
            raise AuthenticationError("Wrong password or damaged archive") from None

    doc = json.loads(decrypt(0, size))
    sizes = doc.pop("uploads")
    if any(type(n) is not int or n < 0 for n in sizes.values()):
        raise ValueError("Invalid upload size")
    if stage is not None:
        remaining = sum(sizes.values()) + 4096 * len(sizes)
        check_space(stage, remaining)
    index = 0
    for sequence, (name, left) in enumerate(sizes.items()):
        if name in doc["files"]:
            raise ValueError("Invalid upload")
        path = stage / str(sequence) if stage is not None else None
        with (path.open("xb") if path else io.BytesIO()) as out:
            while left:
                n = min(left, BLOCK)
                if stage is not None:
                    if index and index % 8 == 0:
                        check_space(stage, remaining)
                    remaining -= n
                index += 1
                out.write(decrypt(index, n))
                left -= n
            if path:
                remaining -= 4096
            doc["files"][name] = path or base64.b64encode(out.getvalue()).decode()
    if stage is not None:
        check_space(stage, 0)
    if stream.read(1):
        raise ValueError("Unexpected data")
    return doc


def transfer(args, remote):
    password = getpass.getpass("Archive password: ")
    if args.action == "import":
        if not args.confirm:
            raise SystemExit(
                "Use --confirm to replace preferences and companion identity and restart Home"
            )
        return remote(
            {"operation": "import", "archive": unseal(args.file.read_bytes(), password)}
        )
    if args.file.exists():
        raise FileExistsError(args.file)
    if password != getpass.getpass("Confirm password: "):
        raise SystemExit("Passwords do not match")
    data = seal(remote({"operation": "export"}), password)
    check_space(args.file.parent, len(data))
    with tempfile.NamedTemporaryFile(dir=args.file.parent, delete=False) as file:
        tmp = Path(file.name)
        try:
            for offset in range(0, len(data), 8 * BLOCK):
                check_space(tmp.parent, len(data) - offset)
                file.write(data[offset:offset + 8 * BLOCK])
            file.flush()
            os.fsync(file.fileno())
            file.close()
            check_space(tmp.parent, 0)
            os.link(tmp, args.file)
        finally:
            file.close()
            tmp.unlink(missing_ok=True)
    return {"exported": str(args.file)}
