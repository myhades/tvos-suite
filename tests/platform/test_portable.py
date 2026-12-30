"""Isolated round trips with synthetic identity and layout records."""

import base64
import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools/device"), str(ROOT / "app/platform/webos/maintenance")]
import backup_archive as archive
import lifecycle as tv
import airplay_manager as manage
import payload
import user_data as data


class Transfer(unittest.TestCase):
    def setUp(self):
        if sys.platform == "win32":
            sync = patch.object(tv, "sync_dir")
            sync.start()
            self.addCleanup(sync.stop)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for obj, key, value in [
            (tv, "DATA", self.root / "data"),
            (data, "DB", self.root / "test.sqlite"),
            (manage, "ROOT", self.root / "air"),
        ]:
            p = patch.object(obj, key, value)
            p.start()
            self.addCleanup(p.stop)
        self.db = sqlite3.connect(data.DB)
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT)")
        self.setdata(
            {
                "prefs": {
                    "saverMinutes": 20,
                    "snoopySound": "On",
                    "homeEntityAppearance": {"camera.front": {"room": "门廊"}},
                },
                "order": ["missing", "b", "a"],
                "hidden": ["a"],
                "seen": {"a": "shown"},
                "remoteButtons": {"home": "Home"},
                "tmdb:localized": "cache",
            }
        )
        for name, body in {
            "companion/device.json": b'{"id":"test","token":"fake","catalog":{}}',
            "companion/key.pem": b"dummy",
            "companion/certificate.pem": b"dummy",
            "companion/camera-snapshots/old.jpg": b"photo",
            "custom/icons/a.background.png": b"custom",
            "airplay-timing.json": b"{}",
            "shelf-content.json": b"{}",
            "screensaver/photos/family.jpg": b"private",
        }.items():
            tv.atomic(tv.DATA / name, body)

    def setdata(self, values):
        with self.db:
            self.db.executemany(
                "INSERT OR REPLACE INTO kv VALUES (?,?)", [(k, json.dumps(v)) for k, v in values.items()]
            )

    def test_roundtrip(self):
        doc = data.export(tv)
        self.assertEqual(
            set(doc["files"]),
            {
                "companion/device.json",
                "companion/key.pem",
                "companion/certificate.pem",
                "custom/icons/a.background.png",
            },
        )
        self.assertNotIn("saverMinutes", doc["settings"]["prefs"])
        self.assertNotIn("tmdb:localized", doc["settings"])
        blob = archive.seal(doc, "test")
        self.assertNotIn(b"dummy", blob)
        for value, key in [(blob, "wrong"), (blob[:-1] + bytes([blob[-1] ^ 1]), "test")]:
            with self.assertRaises(ValueError):
                archive.unseal(value, key)
        self.setdata({"prefs": {"saverMinutes": 0, "other": 1}, "hidden": []})
        (tv.DATA / "companion/device.json").unlink()
        data.restore(tv, archive.unseal(blob, "test"))
        got = data.settings(self.db)
        self.assertEqual(got["prefs"], dict(doc["settings"]["prefs"], saverMinutes=0))
        self.assertEqual(got["hidden"], ["a"])
        self.assertEqual(data.export(tv), doc)
        self.assertEqual((tv.DATA / "screensaver/photos/family.jpg").read_bytes(), b"private")

    def test_profile_photo(self):
        folder = tv.DATA / "custom/profiles"
        photo = folder / "山 景.jpg"
        tv.atomic(photo, b"portrait")
        tv.atomic(folder / "unused.jpg", b"private")
        with self.db:
            data.apply_setup(self.db, dict(language="en", region="US", useHome=False,
                                           profileName="Alex", profileImage="photo:山 景.jpg"))
        doc = data.export(tv)
        self.assertIn("custom/profiles/山 景.jpg", doc["files"])
        self.assertNotIn("custom/profiles/unused.jpg", doc["files"])
        photo.unlink()
        data.restore(tv, doc)
        self.assertEqual(photo.read_bytes(), b"portrait")
        self.assertEqual((folder / "unused.jpg").read_bytes(), b"private")

    def test_invalid_archive(self):
        doc = data.export(tv)
        doc["files"]["custom/icons/../../apps.py"] = ""
        with self.assertRaises(RuntimeError):
            data.restore(tv, doc)
        doc = data.export(tv)
        del doc["files"]["companion/key.pem"]
        with self.assertRaises(RuntimeError):
            data.restore(tv, doc)

    def test_rollback(self):
        doc = data.export(tv)
        changed = data.export(tv)
        changed["settings"]["order"] = []
        changed["files"]["profile.json"] = base64.b64encode(b"{}").decode()
        real = tv.atomic

        def fail(path, *args):
            if path.name == "profile.json":
                raise OSError("full")
            real(path, *args)

        with patch.object(tv, "atomic", side_effect=fail), self.assertRaises(OSError):
            data.restore(tv, changed)
        self.assertEqual(data.export(tv), doc)

    def test_component(self):
        app = manage.ROOT / "python/bin/python3.12"
        tv.atomic(app, b"runtime")
        self.assertFalse(manage.perform(tv, {"operation": "status"})["managed"])
        req = {"operation": "deploy", "files": manage.bundle(ROOT)}
        with patch.object(tv, "active", return_value=False), patch.object(tv, "run"):
            with self.assertRaises(RuntimeError):
                manage.perform(tv, req)
            tv.save(manage.ROOT / "component.json", {"id":"airplay", "format":1})
            installed = manage.perform(tv, req)
            self.assertEqual(
                manage.perform(tv, dict(req, operation="verify"))["verified"], installed["build"]
            )
            self.assertNotIn("sender.py", str(list(payload.paths())))
            manage.perform(tv, {"operation": "remove"})
            self.assertTrue(app.exists())
            self.assertFalse((manage.ROOT / "adapter").exists())


if __name__ == "__main__":
    unittest.main()
