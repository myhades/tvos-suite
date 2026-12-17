"""Exercise maintenance on Linux without a television, account or real media."""

import fcntl
import io
import sqlite3
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [
    str(ROOT / p)
    for p in ("tools/device", "components/airplay", "app/platform/webos/maintenance")
]
import archive
import gateway
import lifecycle as tv
import manage
import media_cache
import service
import user_data
from openssl_archive import OpenSSLCipher


class Maintenance(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        for obj, key, p in [
            (tv, "DATA", "data"),
            (tv, "ACTIVE", "installed"),
            (tv, "JOURNAL", "journal"),
            (user_data, "DB", "db"),
            (manage, "ROOT", "component"),
            (service, "BACKUPS", "copies"),
            (service, "COMPONENT", "component"),
        ]:
            stub = patch.object(obj, key, root / p)
            stub.start()
            self.addCleanup(stub.stop)
        tv.DATA.mkdir()
        self.db = sqlite3.connect(user_data.DB)
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE kv (k TEXT PRIMARY KEY, v TEXT)")
        self.db.executemany(
            "INSERT INTO kv VALUES (?,?)",
            [
                (k, "{}")
                for k in ("prefs", "tmdb", "tmdb:en", "nativeShelfMatch:v4:en:walls")
            ],
        )
        self.db.commit()

    def test_clear(self):
        uid = "abcdef01-0000-0000-0000-123456abcdef"
        manual = [
            "screensaver/aerials/" + uid + ".mov",
            "screensaver/snoopy/a",
            "screensaver/photos/a",
            "custom/icons/a",
            "companion/device.json",
            "airplay/options",
        ]
        disposable = (
            [d + "/img" for d in media_cache.MEDIA_DIRS]
            + list(media_cache.INDEXES)
            + [
                "screensaver/aerials/auto/" + uid + ".mov",
                "screensaver/aerials/.rotation-" + uid + ".part",
            ]
        )
        for name in manual + disposable:
            p = tv.DATA / name
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"abcd")
        (tv.DATA / "shelf-tmdb/link").symlink_to(tv.DATA / manual[0])
        self.assertEqual(
            media_cache.size(tv.DATA, user_data.DB), 4 * len(disposable) + 6
        )
        for lock in [".media.lock", "screensaver/aerials/.library.lock"]:
            with (tv.DATA / lock).open("ab") as f, self.assertRaises(BlockingIOError):
                fcntl.flock(f, fcntl.LOCK_SH)
                service.perform(tv, {"action": "clear"})
        self.assertEqual(service.perform(tv, {"action": "clear"}), {"cache": 0})
        self.assertTrue(all((tv.DATA / p).read_bytes() == b"abcd" for p in manual))
        self.assertFalse(any((tv.DATA / p).exists() for p in disposable))
        self.assertEqual(self.db.execute("SELECT k FROM kv").fetchall(), [("prefs",)])

    def test_backup(self):
        self.round_trip(" test 密码 ")

    def test_empty_password(self):
        self.round_trip("")

    def round_trip(self, pw):
        result = service.perform(tv, {"action": "export", "password": pw})
        path = Path(result["path"])
        self.assertEqual(result["backups"], [path.name])
        doc = archive.unseal(path.read_bytes(), pw)
        with patch.object(
            archive,
            "cipher",
            lambda password, salt: OpenSSLCipher(password.encode(), salt),
        ):
            self.assertEqual(archive.unseal(path.read_bytes(), pw), doc)
            path.write_bytes(archive.seal(doc, pw))
        with patch.object(user_data, "perform", return_value=True) as apply:
            request = {"action": "import", "file": path.name, "password": "bad"}
            with self.assertRaises(ValueError):
                service.perform(tv, request)
            apply.assert_not_called()
            self.assertTrue(service.perform(tv, {**request, "password": pw}))
            apply.assert_called_once_with(tv, {"operation": "import", "archive": doc})

    def test_component(self):
        runtime = self.root / "runtime"
        exe = runtime / "python/bin/python3.12"
        exe.parent.mkdir(parents=True)
        exe.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + b"\xb7\x00")
        (runtime / "libgcc_s.so.1").write_bytes(b"test")
        output = self.root / "example.zip"
        digest = manage.pack(ROOT, runtime, output)["sha256"]

        def install(blob):
            return manage.perform(
                tv,
                {
                    "operation": "install-package",
                    "size": len(blob),
                    "sha256": digest,
                    "stream": io.BytesIO(blob),
                },
            )

        with (
            patch.object(tv, "run"),
            patch.object(tv, "active", return_value=False),
            patch.object(manage.os, "sync"),
        ):
            self.assertTrue(install(output.read_bytes())["installed"])
            self.assertTrue(service.info(tv, "airplay")["component"])
            with self.assertRaises(RuntimeError):
                install(b"broken")
            self.assertTrue((manage.ROOT / "adapter/start.sh").is_file())
            self.assertTrue(install(output.read_bytes())["installed"])
            self.assertFalse(
                manage.perform(tv, {"operation": "remove-package"})["installed"]
            )
            self.assertFalse(manage.ROOT.exists())
            self.assertIsNone(service.info(tv, "airplay")["component"])

    def test_nonce(self):
        bridge = SimpleNamespace(lock=threading.Lock())
        req = {"action": "clear"}
        _, token = gateway.dispatch(bridge, "/prepare", req)
        with patch.object(
            gateway.subprocess, "check_output", return_value=b"{}"
        ) as run:
            self.assertEqual(
                gateway.dispatch(bridge, "/", dict(action="reset", **token))[0], 403
            )
            self.assertEqual(gateway.dispatch(bridge, "/", dict(req, **token))[0], 200)
            self.assertEqual(gateway.dispatch(bridge, "/", dict(req, **token))[0], 403)
            run.assert_called_once()

    def test_about(self):
        tv.save(tv.ACTIVE, {"version": "1.0.5", "build": "revision-digest"})
        with patch.object(
            tv,
            "luna",
            side_effect=[
                {"modelName": "TV", "sdkVersion": "11.2.0"},
                {"deviceName": "Room"},
            ],
        ):
            result = service.perform(tv, {"action": "info", "page": "about"})
        self.assertEqual(
            (result["name"], result["model"], result["build"]),
            ("Room", "TV", "revision-digest"),
        )
        self.assertGreater(result["free"], 0)
        self.assertNotIn("cache", result)

    def test_reset(self):
        with (
            patch.object(tv, "active", return_value=False),
            patch.object(tv, "stop_services"),
            patch.object(tv, "stop_launcher"),
            patch.object(tv, "present"),
        ):
            service.perform(tv, {"action": "reset"})
        self.assertEqual(
            self.db.execute("SELECT count(*) FROM kv WHERE k='prefs'").fetchone()[0], 0
        )
        self.assertEqual(self.db.execute("SELECT count(*) FROM kv").fetchone()[0], 3)


if __name__ == "__main__":
    unittest.main()
