#!/usr/bin/env python3
"""Ensure the application role for tvos-suite's QML service.
Called during installation and repair. Keeps the installer manifest and existing permissions;
adds an app-id role matching the ApplicationClient used by WebOSServices.Service.
"""

import json
import os
from pathlib import Path
import subprocess

APP_ID = "io.github.myhades.tvossuite"
BASE = Path("/var/luna-service2-dev")


def configuration(manifest, permissions, base=BASE):
    role_path = base / "roles.d" / (APP_ID + ".app.json")
    name = APP_ID + "-*"
    role = {
        "appId": APP_ID,
        "type": "regular",
        "allowedNames": [name],
        "permissions": [{"service": name, "outbound": ["*"]}],
    }
    updated = dict(manifest)
    updated["roleFiles"] = list(dict.fromkeys(manifest.get("roleFiles", []) + [str(role_path)]))
    clients = dict(permissions)
    # Public API access suffices for the normal app launch API. Do not elevate the app.
    clients[name] = list(dict.fromkeys(clients.get(name, []) + ["public"]))
    return role, updated, clients


def bus(method, path):
    master, slave = os.openpty()
    try:
        result = subprocess.run(
            [
                "luna-send",
                "-n",
                "1",
                "luna://com.webos.service.bus/" + method,
                json.dumps({"path": str(path), "prefix": ""}),
            ],
            stdin=slave,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=15,
            check=True,
            text=True,
        )
        reply = json.loads(result.stdout)
        if not reply.get("returnValue"):
            raise RuntimeError(result.stdout)
        return reply
    finally:
        os.close(master)
        os.close(slave)


def main():
    manifest_path = BASE / "manifests.d" / (APP_ID + ".json")
    client_path = BASE / "client-permissions.d" / (APP_ID + ".app.json")
    role_path = BASE / "roles.d" / (APP_ID + ".app.json")
    manifest = json.loads(manifest_path.read_text())
    permissions = json.loads(client_path.read_text())
    role, updated, clients = configuration(manifest, permissions, BASE)
    paths = [role_path, manifest_path, client_path]
    originals = {path: path.read_bytes() if path.exists() else None for path in paths}
    if (
        role_path.exists()
        and json.loads(role_path.read_bytes()) == role
        and updated == manifest
        and clients == permissions
    ):
        return
    # Unload before changing the files: the hub reads the old manifest to remove it.
    bus("removeOneManifest", manifest_path)
    try:
        for path, value in [(role_path, role), (client_path, clients), (manifest_path, updated)]:
            path.write_text(json.dumps(value, indent=2) + "\n")
        bus("addOneManifest", manifest_path)
    except Exception:
        for path in paths:
            if originals[path] is not None:
                path.write_bytes(originals[path])
            elif path.exists():
                path.unlink()
        bus("addOneManifest", manifest_path)
        raise
    print("QML application role loaded.")


if __name__ == "__main__":
    main()
