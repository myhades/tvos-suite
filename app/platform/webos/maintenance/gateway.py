"""Only the TV loopback listener may enter this handler."""

import json
import secrets
import subprocess
import sys
import time
from pathlib import Path

ACTIONS = {
    "restrictions",
    "setup-verify",
    "setup-finish",
    "clear",
    "restart-device",
    "power-off",
    "reset",
    "restart-launcher",
    "restore",
    "repair-services",
    "set-home",
    "uninstall",
    "export",
    "import",
    "remove",
    "check",
    "update",
    "install-update",
    "download",
    "icons",
    "auto-setting",
    "beta-setting",
    "cancel-transfer",
}


def dispatch(bridge, path, data):
    action = data.get("action")
    if action != "info":
        if action not in ACTIONS:
            return 400, {"error": "unknown"}
        with bridge.lock:
            if path.endswith("/prepare"):
                token = secrets.token_hex(16)
                bridge.pendingMaintenance = (action, token, time.monotonic() + 12)
                return 200, {"token": token}
            op, token, until = getattr(bridge, "pendingMaintenance", (None, None, 0))
            if action != op or token != data.get("token") or time.monotonic() > until:
                return 403, {"error": "expired"}
            bridge.pendingMaintenance = (None, None, 0)
    if action == "setup-finish":
        bridge.end_pairing()
    cmd = [sys.executable, "-B", str(Path(__file__).with_name("service.py"))]
    if action in (
        "reset",
        "restart-launcher",
        "import",
        "uninstall",
        "restore",
        "repair-services",
        "set-home",
        "remove",
        "update",
        "install-update",
        "download",
        "icons",
    ):
        cmd = ["systemd-run", "--quiet", "--collect", "--wait", "--pipe", *cmd]
    try:
        raw = subprocess.check_output(
            cmd,
            input=json.dumps(data).encode(),
            timeout=1800 if action in ("update", "download", "icons", "export", "import", "setup-verify") else 200,
        )
        return 200, json.loads(raw)
    except (ValueError, OSError, subprocess.SubprocessError):
        return 503, {"error": "failed"}
