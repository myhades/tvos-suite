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
import backup_archive as archive
import gateway
import lifecycle as tv
import airplay_manager as manage
import media_cache
import service
import user_data
from backup_crypto import OpenSSLCipher


class Maintenance(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        for obj, key, p in [
            (tv, "DATA", "data"),
            (tv, "ACTIVE", "installed"),
            (tv, "SELECTION", "selection"),
            (tv, "CACHE", "cache"),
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
            entry = manage.ROOT / "adapter/start.sh"
            entry.rename(entry.with_suffix(".missing"))
            broken = service.info(tv, "airplay")
            self.assertTrue(broken["managed"])
            self.assertIsNone(broken["component"])
            entry.with_suffix(".missing").rename(entry)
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

    def test_standalone_controls(self):
        with patch.object(tv, "SELECTION", self.root / "selection"), patch.object(tv, "run") as run, \
                patch.object(tv, "luna") as luna, patch.object(tv, "stop_launcher") as stop, patch.object(tv, "present") as show:
            for action in ("restart-device", "power-off", "restart-launcher"):
                self.assertTrue(service.perform(tv, {"action": action})["returnValue"])
            stop.assert_called_once()
            show.assert_called_once()
            run.assert_called_once_with("systemctl", "--no-block", "reboot", timeout=4)
            luna.assert_called_once_with("com.webos.service.tvpower/power/powerOff", reason="remoteKey")
            tv.SELECTION.touch()
            with self.assertRaises(RuntimeError):
                service.perform(tv, {"action":"restart-device"})

    def test_setup_home_is_opt_in(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        with (
            patch.object(tv, "profile", side_effect=lambda _: tv.SELECTION.touch()) as select,
            patch.object(tv, "active", return_value=False),
            patch.object(tv, "start_services") as start,
            patch.object(tv, "healthy") as health,
        ):
            service.perform(tv, {"action": "setup-save", "step": "home", "useHome": True})
            select.assert_not_called()
            self.assertFalse(tv.SELECTION.exists())
            request = {"action": "setup-finish", "useHome": True}
            self.assertTrue(service.perform(tv, request)["selected"])
            self.assertTrue(service.perform(tv, request)["complete"])
            select.assert_called_once_with("enable")
            start.assert_called_once_with(["home", "shell"])
            health.assert_called_once_with(["home", "shell"])

    def test_setup_import_and_finish(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        service.perform(tv, {"action": "setup-save", "step": "backup", "useHome": True})
        file = Path(service.perform(tv, {"action": "export", "password": ""})["path"])
        self.assertNotIn("setup.json", archive.unseal(file.read_bytes(), "")["files"])
        req = dict(action="import", file=file.name, password="", resumeStep="remote")
        with (
            patch.object(tv, "active", return_value=False), patch.object(tv, "stop_services"),
            patch.object(tv, "stop_launcher"), patch.object(tv, "start_services"), patch.object(tv, "present"),
        ):
            service.perform(tv, req)
        state = service.info(tv, "setup")
        self.assertEqual(state["step"], "remote")
        self.assertTrue(state["imported"] and state["useHome"])
        finish = {"action": "setup-finish", "useHome": True}
        with (
            patch.object(tv, "profile", side_effect=lambda _: tv.SELECTION.touch()),
            patch.object(tv, "active", return_value=False), patch.object(tv, "start_services"),
            patch.object(tv, "healthy", side_effect=RuntimeError("remote")),
            patch.object(tv, "restore_home", side_effect=tv.SELECTION.unlink),
        ):
            with self.assertRaisesRegex(RuntimeError, "remote"):
                service.perform(tv, finish)
        self.assertFalse(tv.SELECTION.exists())
        self.assertFalse(service.info(tv, "setup")["complete"])
        self.assertTrue(service.perform(tv, dict(finish, useHome=False))["complete"])
        self.assertFalse(service.perform(tv, finish)["selected"])

    def test_reset(self):
        tv.save(tv.DATA / "setup.json", {"complete": True})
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
        self.assertFalse(service.info(tv, "setup")["complete"])


if __name__ == "__main__":
    unittest.main()
