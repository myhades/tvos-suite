"""Firmware and per-feature failures, independent of TV hardware."""
from pathlib import Path
import sys
import tempfile
import json
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / path) for path in ("app/platform/webos", "app/screensaver", "tools/device")]
import capabilities
import device_privacy as privacy
import lifecycle as tv
import native_abi
from snoopy import firmware


class Privacy(unittest.TestCase):
    def test_supported_settings_and_independent_readback(self):
        current = {"lmt": "off", "screenSaverAd": "on", "aiNudge": "unknown"}
        writes = []
        def request(uri, payload):
            if payload["category"] != "general":
                return {}
            if uri.endswith("getSystemSettings"):
                if len(payload["keys"]) > 1:
                    return {"returnValue": False}
                return {"settings": {key: current.get(key) for key in payload["keys"]}}
            writes.append(payload["settings"])
            if "lmt" in payload["settings"]:
                current.update(payload["settings"])
            return {}
        with tempfile.TemporaryDirectory() as tmp, patch.object(privacy, "DATA", Path(tmp)), \
                patch.object(privacy, "luna", side_effect=request):
            self.assertTrue(privacy.supported())
            self.assertEqual(privacy.configure(), 1)
            self.assertEqual(writes, [{"lmt":"on"}, {"screenSaverAd":"off"}])

    def test_group_failure_rolls_back_only_its_changes(self):
        def restrict(group, changes):
            if group == "recognition":
                changes["mounts"].append("acr2")
            if group == "ads":
                changes["mounts"].append("adoverlay-service")
                raise OSError("mount error")
            if group == "reports":
                changes["units"]["service-logger"] = True
                privacy.record(changes)
        with tempfile.TemporaryDirectory() as tmp, patch.object(privacy, "JOURNAL", Path(tmp)/"journal"), \
                patch.object(privacy, "active", return_value=False), patch.object(privacy, "healthy", return_value=True), \
                patch.object(privacy, "restrict", side_effect=restrict), patch.object(privacy, "undo") as undo:
            self.assertTrue(privacy.apply_groups({}))
            undo.assert_called_once_with({"units": {}, "mounts": ["adoverlay-service"]})
            self.assertEqual(json.loads(privacy.JOURNAL.read_text()),
                             {"units": {"service-logger": True}, "mounts": ["acr2"]})
            self.assertNotIn("admanager", repr(privacy.GROUPS))


class Compatibility(unittest.TestCase):
    def test_release(self):
        for version in ("10.0.0", "11.2.0", "12.0"):
            self.assertTrue(tv.compatible_release({"ID": "starfish", "VERSION_ID": version}))
        for version in ("9.9", "10.bad", "11.", "", None):
            self.assertFalse(tv.compatible_release({"ID": "starfish", "VERSION_ID": version}))
        self.assertFalse(tv.compatible_release({"ID": "ubuntu", "VERSION_ID": "25.04"}))

    def test_independent_probes(self):
        def failed():
            raise OSError("no input")

        result = {}
        with patch.object(capabilities, "CHECKS", {"remote":failed, "home":lambda: True}), self.assertLogs():
            capabilities.probe(result)
        self.assertEqual(result, {"remote":False, "home":True})

    def test_optional_service_and_core_service(self):
        with patch.object(tv, "active", return_value=False), patch.object(tv, "run", side_effect=OSError):
            tv.start_services(["audio", "snoopy"])
            with self.assertRaises(OSError):
                tv.start_services(["apps"])

    def test_scheduler_required_only_for_standby_trial(self):
        with patch.object(tv, "active", return_value=False), patch.object(tv, "wait_for") as wait:
            tv.healthy(["maintenance"])
            wait.assert_not_called()
            tv.healthy(["maintenance"], standby=True)
            self.assertFalse(wait.call_args.args[0]())

    def test_firmware_adapters(self):
        def load(name):
            if name.endswith(".58"):
                raise OSError
        with patch.object(firmware.ctypes, "CDLL"):
            self.assertEqual(firmware.media_abi()[0], "libsnoopymedia.so")
        with patch.object(firmware.ctypes, "CDLL", side_effect=load):
            self.assertEqual(firmware.media_abi()[0], "libsnoopymedia5.so")
        with patch.object(firmware.ctypes, "CDLL", side_effect=OSError):
            with self.assertRaises(OSError):
                firmware.media_abi()

    def test_binary_baseline(self):
        path = ROOT / "app/platform/webos/center/libcenterfeed.so"
        data = path.read_bytes()
        native_abi.check(path, data)
        for old, new in [(b"GLIBCXX_3.4.29", b"GLIBCXX_3.4.30"),
                         (b"libQt5Core.so.5", b"libQt6Core.so.6")]:
            with self.assertRaises(RuntimeError):
                native_abi.check(path, data.replace(old, new))
        with self.assertRaises(RuntimeError):
            native_abi.check("libsnoopymedia5.so", (ROOT / "app/screensaver/snoopy/libsnoopymedia.so").read_bytes())


if __name__ == "__main__":
    unittest.main()
