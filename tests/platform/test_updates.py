"""Exercise release handling with an ephemeral signing key and isolated TV roots."""

import base64
import io
import json
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import patch
import zipfile

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

fixture = runpy.run_path(str(Path(__file__).with_name("test_lifecycle.py")))["Runtime"]
sys.path.insert(
    0, str(Path(__file__).resolve().parents[2] / "app/platform/webos/maintenance")
)
import updates
import lifecycle as tv


class Releases(unittest.TestCase):
    setUp = fixture.setUp
    upload = fixture.upload
    assert_user = fixture.assert_user

    def initialize(self):
        self.enterContext(patch.object(updates, "night", return_value="night-1"))
        foreground = patch.object(tv, "foreground", return_value=tv.ID)
        foreground.start()
        self.addCleanup(foreground.stop)
        self.upload()
        tv.activate(b"manager")
        tv.save(tv.ACTIVE, {**tv.read(tv.ACTIVE), "version": "0.1.0"})
        self.files["package/app/main.qml"] = b"newer"
        m = {
            **tv.read(tv.ACTIVE),
            "version": "0.2.0",
            "build": "second",
            "managerSha256": tv.digest(b"# test bootstrap"),
            "files": {
                k: {"sha256": tv.digest(v), "size": len(v)}
                for k, v in self.files.items()
            },
        }
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as archive:
            for name, data in self.files.items():
                archive.writestr(name, data)
            archive.writestr("manifest.json", json.dumps(m))
            archive.writestr("lifecycle.py", b"# test bootstrap")
        self.body = buf.getvalue()
        self.doc = {k: m[k] for k in ("version", "build", "format", "id")}
        self.doc["files"] = {
            name: {"size": len(self.body), "sha256": tv.digest(self.body)}
            for name in ("runtime.zip", "icons.zip", "airplay.zip")
        }
        key = Ed25519PrivateKey.generate()
        public = self.root / "public.pem"
        public.write_bytes(
            key.public_key().public_bytes(
                serialization.Encoding.PEM,
                serialization.PublicFormat.SubjectPublicKeyInfo,
            )
        )
        payload = json.dumps(self.doc).encode()
        self.envelope = {
            "signature": base64.b64encode(key.sign(payload)).decode(),
            "payload": base64.b64encode(payload).decode(),
        }
        for name, value in (
            ("PUBLIC", public),
            (
                "request",
                lambda url: io.BytesIO(
                    json.dumps(self.envelope).encode()
                    if url.endswith("/release.json")
                    else self.body
                ),
            ),
        ):
            mock = patch.object(updates, name, value)
            mock.start()
            self.addCleanup(mock.stop)

    def test_night_boundary(self):
        stamp = updates.datetime.datetime.fromisoformat
        def night(at):
            return updates.night(stamp(at).timestamp())
        self.assertIsNone(night("2026-12-17T19:59"))
        self.assertEqual(night("2026-12-17T20:00"), night("2026-12-18T05:59"))
        self.assertIsNone(night("2026-12-18T06:00"))
        self.assertNotEqual(night("2026-12-17T20:00"), night("2026-12-18T20:00"))

    def test_failed_check_consumes_night(self):
        self.initialize()
        updates.perform(tv, {"action":"auto-setting", "enabled":True})
        with patch.object(updates, "latest", side_effect=OSError) as fetch:
            with self.assertRaises(OSError):
                updates.perform(tv, {"action":"automatic"})
            self.assertEqual(updates.perform(tv, {"action":"automatic"}), {})
            fetch.assert_called_once()
        updates.perform(tv, {"action":"check"})
        self.assertEqual(updates.perform(tv, {"action":"automatic"}), {})
        with patch.object(updates, "night", return_value="night-2"):
            self.assertTrue(updates.perform(tv, {"action":"automatic"})["queued"])

    def test_check_history(self):
        self.initialize()
        self.assertEqual(updates.last_check(tv), 0)
        with patch.object(updates.time, "time", return_value=100000):
            result = updates.perform(tv, {"action": "check"})
        self.assertEqual(result["lastCheck"], 100000)
        self.assertEqual(result["build"], "second")
        self.assertEqual(updates.last_check(tv), 100000)
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        with patch.object(updates.time, "time", return_value=100010):
            self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        queued = updates.perform(tv, {"action": "check"})
        self.assertEqual(queued["lastCheck"], 100010)
        self.assertEqual(queued["build"], "second")
        updates.perform(tv, {"action": "auto-setting", "enabled": False})
        self.assertEqual(updates.last_check(tv), 100010)
        self.assert_user()

    def test_current_automatic_check(self):
        self.initialize()
        tv.save(tv.ACTIVE, {**tv.read(tv.ACTIVE), "version": "0.2.0"})
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        with patch.object(updates.time, "time", return_value=200000):
            updates.perform(tv, {"action": "automatic"})
        self.assertEqual(updates.last_check(tv), 200000)
        with patch.object(updates.time, "time", return_value=200010):
            updates.perform(tv, {"action": "automatic"})
            self.assertEqual(updates.last_check(tv), 200000)
            self.assertFalse(updates.perform(tv, {"action": "check"})["version"])
        self.assertEqual(updates.last_check(tv), 200010)
        self.assertNotIn("time", tv.read(tv.STATE / "last-check.json"))

    def test_signature(self):
        self.initialize()
        self.assertEqual(updates.perform(tv, {"action": "check"})["version"], "0.2.0")
        self.envelope["payload"] = base64.b64encode(b"{}").decode()
        with self.assertRaises(ValueError):
            updates.perform(tv, {"action": "check"})

    def test_install(self):
        self.initialize()
        request = {"action": "update", "version": "0.2.0", "token": "t"}
        updates.perform(tv, request)
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.2.0")
        self.assertEqual(tv.read(tv.ACTIVE)["baseVersion"], "1")
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"newer")
        tv.verify(tv.read(tv.ACTIVE))
        with self.assertRaises(RuntimeError):
            updates.perform(tv, request)
        self.assert_user()

    def test_standby(self):
        self.initialize()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        self.assertTrue(updates.perform(tv, {"action": "check"})["queued"])
        self.assertEqual((tv.APP / "app/main.qml").read_bytes(), b"updated")
        updates.perform(tv, {"action": "auto-setting", "enabled": False})
        self.assertFalse((tv.STATE / "next.py").exists())
        self.assert_user()

    def test_automatic_with_system_home(self):
        self.initialize()
        tv.SELECTION.unlink()
        tv.present.reset_mock()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        self.assertTrue(updates.perform(tv, {"action": "automatic"})["queued"])
        with patch.object(tv, "in_standby", return_value=True), patch.object(tv, "running", return_value=False):
            result = tv.dispatch({"action": "standby"}, None, (tv.STATE / "next.py").read_bytes())
        self.assertEqual(result["trial"], "second")
        self.assertFalse(tv.SELECTION.exists())
        self.assertFalse(set(tv.HOME_SERVICES).intersection(tv.healthy.call_args.args[0]))
        tv.present.assert_not_called()
        (tv.STATE / "presented").touch()
        with patch.object(tv, "running", return_value=True):
            tv.confirm_trial()
        self.assertEqual(tv.read(tv.ACTIVE)["build"], "second")
        self.assertFalse(tv.SELECTION.exists())

    def test_resident_standby(self):
        self.initialize()
        updates.perform(tv, {"action": "auto-setting", "enabled": True})
        updates.perform(tv, {"action": "automatic"})

        def start():
            return tv.dispatch(
                {"action": "standby"}, None, (tv.STATE / "next.py").read_bytes()
            )

        tv.stop_launcher.reset_mock()
        tv.present.reset_mock()
        with (
            patch.object(tv, "in_standby", side_effect=[True, False]),
            patch.object(tv, "running", return_value=True),
        ):
            self.assertTrue(start()["deferred"])
        tv.stop_launcher.assert_not_called()
        with (
            patch.object(tv, "in_standby", return_value=True),
            patch.object(tv, "running", side_effect=[True, False, False, False]),
        ):
            self.assertEqual(start()["trial"], "second")
        tv.stop_launcher.assert_called_once()
        tv.present.assert_not_called()
        (tv.STATE / "presented").touch()
        with patch.object(tv, "running", return_value=True):
            tv.confirm_trial()
        self.assert_user()

    def test_cancel_corrupt(self):
        self.initialize()
        tv.save(tv.STATE / "cancel.json", {"token": "stop"})
        with self.assertRaises(InterruptedError):
            updates.perform(tv, {"action": "download", "token": "stop"})
        self.body = self.body[:-1] + b"!"
        with self.assertRaises(RuntimeError):
            updates.perform(
                tv, {"action": "update", "version": "0.2.0", "token": "new"}
            )
        self.assertFalse(list(self.root.glob(".suite-download-*")))
        self.assert_user()

    def test_icons(self):
        self.initialize()
        path = self.root / "icons.zip"
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(updates.ICONS + "index.json", '{"schemaVersion":1,"apps":{}}')
        updates.stage_archive(tv, self.doc, path, True, False)
        tv.verify(tv.read(tv.ACTIVE))
        self.assertEqual(tv.read(tv.ACTIVE)["version"], "0.1.0")
        self.assert_user()


del fixture

if __name__ == "__main__":
    unittest.main()
