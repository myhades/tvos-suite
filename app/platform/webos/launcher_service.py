"""Local launcher API. The companion listener shares the process but not its lock."""
from pathlib import Path
import json
import logging
import os
import socket
import subprocess
import sys
import threading

from shell import chooser
from launcher_http import UI_PORT, BridgeServer, handler


def local_address():
    # UDP connect selects the interface without transmitting anything.
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        try:
            sock.connect(("192.0.2.1", 9))
            return sock.getsockname()[0]
        except OSError:
            return ""


class LauncherService:
    preferred_host = "tvos-suite.local"

    def __init__(self, directory, name, ui_port=UI_PORT, on_tv=False):
        self.directory = Path(directory)
        self.on_tv = on_tv
        self.journal = None
        self.library = Path("/media/internal/tvos_suite") if on_tv else None
        self.sharing = None
        self.setup_share = None
        self.library_changed = self.refresh_tv
        self.pending_changes = {}
        self.change_lock = threading.Lock()
        self.lock = threading.Lock()
        self.bridge = None
        self.companion_ready = threading.Event()
        self.features = {}
        self.probed = threading.Event()
        if on_tv:
            threading.Thread(target=self.detect_features, daemon=True).start()
        self.address_lock = threading.Lock()
        self.address_changed = threading.Event()
        self.address_worker = None
        self.mdns = None
        self.published = None
        self.server = BridgeServer(("127.0.0.1", ui_port), handler(self, local=True))
        self.local_port = self.server.server_port
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        try:
            from companion.bridge import Bridge
            self.bridge = Bridge(directory, name, ui_port=self.local_port, changed=self.address_changed.set)
            if on_tv:
                self.bridge.notice_dir = Path("/tmp/tvos-suite-app-frames")
            self.address_worker = threading.Thread(target=self.manage_address, daemon=True)
            self.address_worker.start()
        except Exception:
            logging.exception("Companion unavailable, keeping the local launcher API running")
        finally:
            self.companion_ready.set()

    def detect_features(self):
        try:
            from capabilities import probe
            probe(self.features)
        except Exception:
            logging.exception("Platform detection failed")
        finally:
            self.probed.set()

    def capabilities(self):
        features = {key: self.features.get(key, False) for key in ("home", "privacy", "remote", "airplay")}
        features.update(companion=self.bridge is not None, homeChooser=self.on_tv and chooser.installed())
        if features["homeChooser"]:
            features.update(home=False, remote=False)
        return features

    def platform_settings(self):
        data = self.directory.parent
        features = self.capabilities()
        return {"capabilities": features,
                "systemHome": features["homeChooser"] or not (data / "shell/selection.json").exists(),
                "privacyEnabled": (data / "privacy/enabled").is_file() and not (data / "privacy/DISABLE").exists()}

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        if self.setup_share:
            self.setup_share.close()
        if self.sharing:
            self.sharing.stop()
        if self.bridge:
            self.bridge.close()
            self.address_changed.set()
            if self.address_worker:
                self.address_worker.join()
        with self.address_lock:
            self.unpublish()

    def unpublish(self):
        if self.mdns:
            self.mdns.close()
        self.mdns = self.published = None

    def manage_address(self):
        # Sleep indefinitely when off. Check DHCP changes and retry failed
        # registrations only while the network listener is in use.
        while not self.bridge.closed.is_set():
            self.address_changed.clear()
            self.pairing_address(background=True)
            if self.bridge.closed.is_set():
                break
            self.address_changed.wait(60 if self.bridge.network and not self.temporary_listener else None)

    def publish(self, name, host):
        if self.on_tv:
            from companion.avahi import Address
            return Address(name, host)
        from zeroconf import ServiceInfo, Zeroconf
        kind = "_tvos-suite._tcp.local."
        info = ServiceInfo(kind, name.split(".")[0] + "." + kind,
                           addresses=[socket.inet_aton(host)], port=self.bridge.port,
                           server=name + ".")
        mdns = Zeroconf(interfaces=[host])
        try:
            mdns.register_service(info)
        except Exception:
            mdns.close()
            raise
        return mdns

    @property
    def temporary_listener(self):
        # OOBE owns the single attempt until HA commits the first catalog.
        return self.bridge.discoverable and not self.bridge.state.get("enabled")

    def pairing_address(self, *, background=False):
        with self.address_lock:
            bridge = self.bridge
            if not bridge or bridge.closed.is_set() or not bridge.network:
                self.unpublish()
                return ""
            if background and self.temporary_listener:
                return ""
            host = local_address()
            name = self.preferred_host if bridge.discoverable else bridge.device_host
            if self.published == (host, name):
                return name
            self.unpublish()
            if host:
                try:
                    self.mdns = self.publish(name, host)
                    self.published = (host, name)
                    return name
                except Exception as exc:
                    logging.warning("Companion mDNS unavailable: %s", exc)
            return local_address()

    def begin_pairing(self):
        bridge = self.bridge
        if not bridge:
            return ""
        with bridge.lock:
            if not bridge.network and bridge.set_network("enabled", True, temporary=True)[0] != 200:
                return ""
        host = self.pairing_address()
        if not host:
            self.end_pairing()
        return host

    def end_pairing(self):
        bridge = self.bridge
        if not bridge:
            return
        with bridge.lock:
            bridge.replacement = bridge.pairing = None
            if not bridge.state.get("token") and bridge.enabled:
                bridge.set_network("enabled", False)
        self.pairing_address()

    def queue_change(self, name):
        topic = {"config/store_ids.json": "icons", "config/tmdb.key": "tmdb"}.get(name, name.split("/")[0])
        if topic in ("converters", "apple_tv"):
            topic = "apps"
        if topic == "apps" and Path(name).stem in ("icon", "background") and Path(name).suffix != ".json":
            return  # CustomIcons watches these directly.
        with self.change_lock:
            active = topic in self.pending_changes
            self.pending_changes.setdefault(topic, set()).add(name)
            if active:
                return
        threading.Thread(target=self.flush_changes, args=(topic,), daemon=True).start()

    def flush_changes(self, topic):
        import time
        while True:
            time.sleep(.15)  # Collapse bursts of uploads, including changes while a job is running.
            with self.change_lock:
                changed, self.pending_changes[topic] = self.pending_changes[topic], set()
            try:
                self.library_changed(topic, changed)
            except Exception:
                logging.exception("Could not refresh %s", topic)
            with self.change_lock:
                if not self.pending_changes[topic]:
                    del self.pending_changes[topic]
                    return

    def refresh_tv(self, topic, changed):
        import time
        root = Path("/var/lib/tvos-suite")
        jobs = {"apps": ("resources.sh", "--refresh-shelf"), "icons": ("start.sh", "--refresh-store")}
        if topic in jobs:
            script, flag = jobs[topic]
            env = None
            if topic == "apps" and len(changed) <= 64:
                env = dict(os.environ, TVOS_SUITE_SHELF_CHANGED=json.dumps(sorted(changed)))
            subprocess.run(["sh", str(root / "inventory" / script), flag], check=True, env=env)
        # One token per topic. Replacing the filename also signals same-size overwrites.
        marker = root / ("%s-%d.shared" % (topic, time.time_ns()))
        old = list(root.glob(topic + "-*.shared"))
        marker.touch()
        for path in old:
            path.unlink(missing_ok=True)

    def file_sharing(self, enabled):
        import time
        with self.lock:
            if self.sharing and (enabled is False or self.sharing.stopped.is_set()
                                 or time.monotonic() >= self.sharing.deadline):
                self.sharing.stop()
                self.sharing = None
            if enabled is True and not self.sharing:
                from maintenance.sharing import listen
                address = local_address() if self.on_tv else "127.0.0.1"
                if not address or address == "0.0.0.0":
                    return 503, {}
                try:
                    self.sharing = listen(address, self.library, self.queue_change)
                except (OSError, ValueError):
                    return 503, {}
            if not self.sharing:
                return 200, {}
            return 200, {"url": "http://" + self.sharing.host, "code": self.sharing.pin,
                         "remaining": max(1, int(self.sharing.deadline - time.monotonic()) + 1)}

    def setup_complete(self):
        try:
            state = json.loads((self.directory.parent / "setup.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return False
        return isinstance(state, dict) and state.get("complete") is True

    def dispatch(self, method, path, data):
        if self.library and path == "/ui/setup/sharing" and method == "POST":
            from maintenance.sharing import SetupShare
            with self.lock:
                if self.on_tv and data.get("enabled") and self.setup_complete():
                    return 403, {}
                if not self.setup_share:
                    self.setup_share = SetupShare()
                renew = data.get("renew") is True
                return 200, self.setup_share.update("" if renew else local_address(), self.library,
                                                    data.get("enabled"), renew)
        if self.library and path == "/ui/file-sharing" and method == "POST":
            return self.file_sharing(data.get("enabled"))
        if self.on_tv and method == "GET" and path == "/ui/setup":
            complete = self.setup_complete()
            files = []
            if not complete:
                if not self.companion_ready.is_set():
                    self.companion_ready.wait(.3)
                self.probed.wait(1.5)
                try:
                    from maintenance.backup_archive import BACKUPS, backups
                    files = backups(BACKUPS)
                except (ImportError, OSError, ValueError):
                    logging.exception("Backup scan unavailable")
            features = self.capabilities()
            return 200, {"complete": complete, "capabilities": features,
                         "chooserHome": chooser.selected_home() if features["homeChooser"] else "",
                         "paired": bool(self.bridge and self.bridge.state.get("token")),
                         "backups": files}
        if self.on_tv and method == "POST" and path == "/ui/setup/address":
            return 200, {"host": self.begin_pairing()}
        if self.on_tv and method == "POST" and path == "/ui/setup/cancel" and self.bridge:
            self.end_pairing()
            return 200, {}
        if self.on_tv and method == "POST" and path in ("/ui/maintenance/prepare", "/ui/maintenance"):
            from maintenance import gateway
            return gateway.dispatch(self, path, data)
        if self.on_tv and method == "POST" and path == "/ui/diagnostics":
            # Only the loopback server routes here. Do not initialize a sampler at boot.
            from diagnostics import Journal
            from maintenance.user_data import DB
            with self.lock:
                if self.journal is None:
                    self.journal = Journal(DB, self.directory.parent)
            if "action" in data:
                reply = self.journal.manage(data)
                return (200, reply) if reply is not None else (409, {})
            return (200 if self.journal.receive(data) else 409), {}
        if self.on_tv and method == "POST" and path == "/ui/privacy":
            if type(data.get("enabled")) is not bool:
                return 400, {"error": "invalid_setting"}
            action = "enable" if data["enabled"] else "disable"
            try:
                subprocess.run([sys.executable, "/var/lib/tvos-suite/privacy/device_privacy.py", action],
                               stdin=subprocess.DEVNULL, check=True, timeout=100)
            except (OSError, subprocess.SubprocessError):
                return 503, {"error": "privacy_unavailable"}
            return 200, {"settings": {**(self.bridge.settings() if self.bridge else {}),
                                      **self.platform_settings()}}
        if method == "POST" and path == "/ui/presented":
            # Only the loopback UI can acknowledge a pending first frame.
            if self.on_tv and (self.directory.parent / "lifecycle/transaction.json").exists():
                (self.directory.parent / "lifecycle/presented").touch()
            return 200, {}
        if self.bridge:
            try:
                result = self.bridge.route(True, method, path, data, "")
            except Exception:
                logging.exception("Companion request failed: %s", path)
                if not self.on_tv or method != "GET" or path != "/ui":
                    return 503, {"error": "companion_unavailable"}
                result = 200, {"settings": {"enabled": False}}
        elif self.on_tv and method == "GET" and path == "/ui":
            # Software update status remains available without the HA listener.
            result = 200, {}
        else:
            return 503, {"error": "companion_unavailable"}
        if (self.on_tv and result[0] == 200 and isinstance(result[1], dict)
                and (path == "/ui" or "settings" in result[1])):
            settings = result[1].setdefault("settings", {})
            settings.update(self.platform_settings())
            if not self.bridge:
                settings.update(enabled=False, paired=False)
        if self.on_tv and method == "GET" and path == "/ui" and result[0] == 200:
            # Piggyback on the local UI stream. Never expose the transfer token to HA.
            lifecycle = self.directory.parent / "lifecycle"
            status = lifecycle / "software.json"
            if status.is_file() and not (lifecycle / "transaction.json").exists():
                try:
                    update = json.loads(status.read_bytes())
                    if update.get("queued") or Path("/proc", str(int(update["pid"]))).exists():
                        result[1]["software"] = update
                except (OSError, KeyError, TypeError, ValueError):
                    pass
        return result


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
