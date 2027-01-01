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
            (tv, "LIBRARY", self.root / "tvos_suite"),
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
                    "saverMinutes": 15, "saverSelection": "Snoopy",
                    "saverDuringAudio": False, "saverAerialFrequency": "Weekly",
                    "saverHidden": ["test"], "saverAerialHistory": ["device-local"],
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
            "apps/a/background.png": b"custom",
            "airplay-timing.json": b"{}",
            "shelf-content.json": b"{}",
            "photos/family.jpg": b"private",
        }.items():
            tv.atomic((tv.LIBRARY if data.user_file(name) else tv.DATA) / name, body)

    def setdata(self, values):
        with self.db:
            self.db.executemany(
                "INSERT OR REPLACE INTO kv VALUES (?,?)", [(k, json.dumps(v)) for k, v in values.items()]
            )

    def test_sharing_session(self):
        from http.client import HTTPConnection
        with patch.object(sys, "path", [str(ROOT / "app/platform/webos"), *sys.path]):
            from maintenance.sharing import listen
        changes = []
        def request(server, pin):
            client = HTTPConnection(server.host, timeout=3)
            try:
                client.request("GET", "/list/", headers={"X-Access-Code": pin})
                reply = client.getresponse()
                return reply.status, json.loads(reply.read())
            finally:
                client.close()
        for attempts in (5, 1):
            server = listen("127.0.0.1", self.root.resolve(), changes.append)
            self.addCleanup(server.stop)
            wrong = "000000" if server.pin != "000000" else "111111"
            for i in range(attempts):
                self.assertEqual(request(server, wrong), (401, {"remaining": 4-i}))
                if i == 1:
                    self.assertEqual(request(server, server.pin)[0], 200)
            self.assertEqual(server.stopped.is_set(), attempts == 5)
            self.assertEqual(changes, ["sharing"])

    def test_library_boundary(self):
        for name in ("companion/key.pem", "companion/device.json", "spotify-session.json",
                     "config/../privacy/enabled", "apps/demo/run.py", "shelf/providers.py"):
            self.assertFalse(data.user_file(name))
        self.assertFalse(data.user_file("apps/demo/assets/file.png"))
        self.assertFalse(data.user_file("apps/../secret.json"))

    def test_reserve(self):
        for total, reserve in ((2048,256),(10000,500),(40000,1024)):
            with patch.object(archive.shutil,"disk_usage") as usage:
                usage.return_value.total = total * archive.BLOCK
                usage.return_value.free = reserve * archive.BLOCK + 10
                archive.check_space(self.root, 10)
                with self.assertRaises(archive.NoSpace):
                    archive.check_space(self.root, 11)

    def test_album_stream(self):
        image = tv.LIBRARY / "photos/family.jpg"
        tv.atomic(image, b"album" * 250000)
        tv.atomic(tv.LIBRARY / "config/store_ids.json", b"{}")
        tv.atomic(tv.LIBRARY / "apps/demo/adapter.json", b'{"source":{"converter":"user:example"}}')
        tv.atomic(tv.LIBRARY / "converters/example.json", b'{"request":{"file":"content.json"}}')
        tv.atomic(tv.LIBRARY / "apps/demo/card.webp", b"image")
        path = self.root / "album.tvossuite"
        doc = data.export(tv, stream=True)
        with patch.object(archive.shutil, "disk_usage") as usage, patch.object(archive, "cipher") as cipher:
            usage.return_value.total = 1024**3
            usage.return_value.free = 1024
            with self.assertRaises(archive.NoSpace):
                archive.store(path, doc, "")
            cipher.assert_not_called()
            self.assertFalse(path.exists())
        archive.store(path, doc, "password")
        expected = data.export(tv)
        self.assertTrue({"apps/demo/adapter.json", "apps/demo/card.webp", "converters/example.json"} <= set(expected["files"]))
        self.assertEqual(archive.unseal(path.read_bytes(), "password"), expected)
        with self.assertRaises(ValueError):
            archive.unseal(path.read_bytes()[:-1], "password")
        stage = self.root / "stage"
        stage.mkdir()
        tv.atomic(image, b"original")
        for fail in (True, False):
            with path.open("rb") as stream:
                restored = archive.unpack(stream, "password", stage)
            if fail:
                with self.assertRaises(RuntimeError):
                    data.restore(tv, restored, before_commit=lambda: tv.require(False, "rollback"))
                self.assertEqual(image.read_bytes(), b"original")
            else:
                data.restore(tv, restored)
                self.assertEqual(data.export(tv), expected)

    def test_roundtrip(self):
        doc = data.export(tv)
        self.assertEqual(
            set(doc["files"]),
            {
                "companion/device.json",
                "companion/key.pem",
                "companion/certificate.pem",
                "apps/a/background.png",
                "photos/family.jpg",
            },
        )
        self.assertEqual(doc["settings"]["prefs"]["saverMinutes"], 15)
        self.assertNotIn("saverAerialHistory", doc["settings"]["prefs"])
        # An unset portable option means the default, not the destination's prior value.
        self.assertEqual(data.merge({"prefs": {}}, {"prefs": {"saverMinutes": 20, "saverAerialHistory": ["a"]}}),
                         {"prefs": {"saverAerialHistory": ["a"]}})
        self.assertTrue(data.SAVER_PREFERENCES <= doc["settings"]["prefs"].keys())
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
        self.assertEqual(got["prefs"], doc["settings"]["prefs"])
        self.assertEqual(got["hidden"], ["a"])
        self.assertEqual(data.export(tv), doc)
        self.assertEqual((tv.LIBRARY / "photos/family.jpg").read_bytes(), b"private")

    def test_profile_photo(self):
        folder = tv.LIBRARY / "profiles"
        photo = folder / "山 景.jpg"
        tv.atomic(photo, b"portrait")
        tv.atomic(folder / "unused.jpg", b"private")
        with self.db:
            data.apply_setup(self.db, dict(language="en", region="US", useHome=False,
                                           profileName="Alex", profileImage="photo:山 景.jpg"))
        doc = data.export(tv)
        self.assertIn("profiles/山 景.jpg", doc["files"])
        self.assertIn("profiles/unused.jpg", doc["files"])
        photo.unlink()
        data.restore(tv, doc)
        self.assertEqual(photo.read_bytes(), b"portrait")
        self.assertEqual((folder / "unused.jpg").read_bytes(), b"private")

    def test_invalid_archive(self):
        doc = data.export(tv)
        doc["files"]["apps/../../apps.py"] = ""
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
