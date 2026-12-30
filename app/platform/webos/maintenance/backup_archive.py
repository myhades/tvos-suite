"""Password-protected user archives. Use the same authenticated format on the workstation and TV."""

import getpass
import json
import os
import re
from pathlib import Path

BACKUPS = Path("/media/internal/Backups")
MAGIC = b"TVOSSUITE\x01"
NAME = re.compile(r"[\w .()-]{1,140}\.tvossuite")


class AuthenticationError(ValueError):
    """The supplied password could not authenticate the archive."""


def backups(directory):
    if directory.resolve() != directory:
        return []
    return sorted(
        (
            p.name
            for p in directory.glob("*.tvossuite")
            if NAME.fullmatch(p.name) and not p.is_symlink() and p.is_file()
        ),
        reverse=True,
    )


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
    with args.file.open("xb") as file:
        file.write(data)
    return {"exported": str(args.file)}
