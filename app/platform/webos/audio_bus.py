"""Small webOS audio and Unix socket client shared with optional output providers."""

import json
import os
import socket
import subprocess
from pathlib import Path

DATA = Path("/var/lib/tvos-suite")
ADAPTER = "com.webos.service.apiadapter/"


def call(uri, params=None):
    read, write = os.pipe()
    try:
        result = subprocess.run(
            ["luna-send", "-w", "1800", "-n", "1", "luna://" + uri, json.dumps(params or {})],
            stdin=read,
            capture_output=True,
            timeout=3,
        )
        return json.loads(result.stdout)
    except (ValueError, subprocess.SubprocessError):
        return {}
    finally:
        os.close(read)
        os.close(write)


def current():
    return call(ADAPTER + "audio/getSoundOutput").get("soundOutput", "")


def bridge(action, data=DATA):
    try:
        with socket.socket(socket.AF_UNIX) as peer:
            peer.settimeout(1 if action == "read" else 8)
            peer.connect(str(data / "airplay.sock"))
            peer.sendall((action + "\n").encode())
            with peer.makefile("rb") as stream:
                return json.loads(stream.readline(16384))
    except (OSError, ValueError):
        return {}
