"""Local launcher API. The companion listener shares the process but not its lock."""
from pathlib import Path
import logging
import subprocess
import sys
import threading

from launcher_http import BridgeServer, handler


class LauncherService:
    def __init__(self, directory, name, ui_port=47991, on_tv=False):
        self.directory = Path(directory)
        self.on_tv = on_tv
        self.lock = threading.Lock()
        self.bridge = None
        self.server = BridgeServer(("127.0.0.1", ui_port), handler(self, local=True))
        self.local_port = self.server.server_port
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        try:
            from companion.bridge import Bridge
            self.bridge = Bridge(directory, name, ui_port=self.local_port)
            if on_tv:
                self.bridge.notice_dir = Path("/tmp/tvos-suite-app-frames")
        except Exception:
            logging.exception("Companion unavailable, keeping the local launcher API running")

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        if self.bridge:
            self.bridge.close()

    def dispatch(self, method, path, data):
        if self.on_tv and method == "POST" and path in ("/ui/maintenance/prepare", "/ui/maintenance"):
            from maintenance import gateway
            return gateway.dispatch(self, path, data)
        if self.on_tv and method == "POST" and path == "/ui/privacy":
            if type(data.get("enabled")) is not bool:
                return 400, {"error": "invalid_setting"}
            action = "enable" if data["enabled"] else "disable"
            try:
                subprocess.run([sys.executable, "/var/lib/tvos-suite/privacy/device_privacy.py", action],
                               stdin=subprocess.DEVNULL, check=True, timeout=100)
            except (OSError, subprocess.SubprocessError):
                return 503, {"error": "privacy_unavailable"}
            return 200, {"settings": self.bridge.settings() if self.bridge else {}}
        if method == "POST" and path == "/ui/presented":
            # Only the loopback UI can acknowledge a pending first frame.
            if self.on_tv and (self.directory.parent / "lifecycle/transaction.json").exists():
                (self.directory.parent / "lifecycle/presented").touch()
            return 200, {}
        if not self.bridge:
            return 503, {"error": "companion_unavailable"}
        return self.bridge.route(True, method, path, data, "")


if __name__ == "__main__":
    import argparse
    import signal

    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("--name", default="tvOS Suite")
    options = parser.parse_args()
    service = LauncherService(options.directory, options.name, on_tv=True)
    try:
        signal.pause()
    finally:
        service.close()
