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
from unittest.mock import ANY, patch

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
import scheduler
import service
import user_data
from backup_crypto import OpenSSLCipher


class Maintenance(unittest.TestCase):
    def test_only_explicit_suite_removal_starts_cleanup(self):
        event = dict(returnValue=True, change="removed", changeReason="appUninstalled", app={"id": tv.ID})
        self.assertTrue(scheduler.suite_removed(event))
        for other in ({"apps": []}, dict(event, change="updated", changeReason="updateCompleted"),
                      dict(event, changeReason="rescan"), dict(event, app={"id": tv.ID + ".other"}),
                      dict(event, returnValue=False), dict(event, app=None)):
            self.assertFalse(scheduler.suite_removed(other))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        for obj, key, p in [
            (tv, "DATA", "data"),
            (tv, "LIBRARY", "tvos_suite"),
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
        tv.LIBRARY.mkdir()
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

    def test_restrictions_stay_on_device(self):
        def code(mode, current="", new=""):
            return user_data.passcode({"mode": mode, "current": current, "newCode": new})

        self.assertTrue(code("create", new="0134")["ok"])
        self.assertIn("error", code("create", new="4578"))
        self.db.execute("INSERT INTO kv VALUES('accessRules', ?)", ('{"apps":["demo"]}',))
        self.db.commit()
        snapshot = user_data.export(tv)
        self.assertFalse({"accessCode", "accessRules", "accessEnabled"} & snapshot["settings"].keys())
        self.assertTrue(code("change", "0134", "6789")["ok"])
        user_data.restore(tv, snapshot)
        self.assertTrue(code("verify", "0134")["incorrect"])
        self.assertTrue(code("verify", "6789")["ok"])
        for _ in range(11):
            self.assertEqual(code("off", "1111"), {"incorrect": True})
        self.assertTrue(code("off", "6789")["ok"])
        self.assertIsNone(self.db.execute("SELECT v FROM kv WHERE k='accessCode'").fetchone())
        self.assertEqual(self.db.execute("SELECT v FROM kv WHERE k='accessRules'").fetchone()[0],
                         '{"apps":["demo"]}')

    def test_clear(self):
        uid = "abcdef01-0000-0000-0000-123456abcdef"
        manual = [
            "screensaver/aerials/" + uid + ".mov",
            "screensaver/snoopy/a",
            "screensaver/photos/a",
            "custom/icons/a",
            "companion/device.json",
            "airplay/options",
            f"cache/{tv.ID}/qmlcache/keep.txt",
            "cache/other.app/qmlcache/keep.qmlc",
        ]
        disposable = (
            [d + "/img" for d in media_cache.MEDIA_DIRS]
            + list(media_cache.INDEXES)
            + [
                f"cache/{tv.ID}/qmlcache/screen.qmlc",
                f"cache/{tv.ID}/qmlcache/script.jsc",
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
            media_cache.size(tv, user_data.DB), 4 * len(disposable) + 6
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
            apply.assert_called_once_with(tv, {"operation": "import", "archive": doc},
                                          before_commit=ANY, on_rollback=ANY)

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
            with patch.object(tv, "foreground", return_value=tv.ID), patch.object(tv, "finish_progress"):
                service.perform(tv, {"action": "restart-launcher"})
            for action in ("restart-device", "power-off"):
                self.assertTrue(service.perform(tv, {"action": action})["returnValue"])
            stop.assert_called_once()
            show.assert_called_once_with(after_update=True)
            run.assert_called_once_with("systemctl", "--no-block", "reboot", timeout=4)
            luna.assert_called_once_with("com.webos.service.tvpower/power/powerOff", reason="remoteKey")
            tv.SELECTION.touch()
            with self.assertRaises(RuntimeError):
                service.perform(tv, {"action":"restart-device"})

    def test_selected_home_restart_releases_cover_even_if_launch_fails(self):
        with (patch.object(tv, "SELECTION", self.root / "selection"),
              patch.object(tv, "finish_progress"), patch.object(tv, "foreground", return_value=tv.ID),
              patch.object(tv, "MaintenanceCover") as factory, patch.object(tv, "stop_launcher"),
              patch.object(tv, "present", side_effect=RuntimeError("launch failed")) as show):
            tv.SELECTION.touch()
            cover = factory.return_value
            cover.launch_args.return_value = {"cover": cover}
            with self.assertRaisesRegex(RuntimeError, "launch failed"):
                service.perform(tv, {"action": "restart-launcher"})
            cover.start.assert_called_once()
            show.assert_called_once_with(after_update=True, cover=cover)
            cover.close.assert_called_once()

    def test_set_home_uses_setup_and_undoes_failed_selection(self):
        tv.save(tv.DATA / "setup.json", {"complete": True})
        with (patch.object(service.setup, "select_home") as select,
              patch.object(tv, "default_home", return_value=True),
              patch.object(tv, "restore_home") as restore):
            self.assertTrue(service.perform(tv, {"action":"set-home"})["defaultHome"])
            select.assert_called_once_with(tv, True)
            def fail(*args):
                tv.SELECTION.touch()
                raise RuntimeError("Not ready")
            select.side_effect = fail
            with self.assertRaises(RuntimeError):
                service.perform(tv, {"action":"set-home"})
            restore.assert_called_once()

    def test_home_chooser_owns_setup_and_restore(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        with patch.object(tv, "home_managed", return_value=True), patch.object(tv, "profile") as select, \
                patch.object(tv, "start_services") as start:
            request = dict(action="setup-finish", useHome=True, remote=True, language="en",
                           region="US", automatic=False, privacy=False)
            self.assertTrue(service.perform(tv, request)["complete"])
            self.assertFalse(user_data.settings(self.db)["remoteButtons"]["home"]["enabled"])
            self.assertFalse(user_data.settings(self.db)["prefs"]["replaceVolumeSlider"])
            service.setup.select_home(tv, True)  # Backup asking for Home takeover.
            with self.assertRaises(RuntimeError):
                service.perform(tv, {"action": "restore"})
            self.assertEqual(service.perform(tv, {"action": "set-home"}), {"error": "home-chooser"})
            select.assert_not_called()
            start.assert_not_called()

    def test_home_chooser_arrives_during_selection(self):
        tv.save(tv.DATA / "setup.json", {"complete": True})

        def install_chooser(action):
            self.assertEqual(action, "enable")
            managed.return_value = True
            return {"homeChooser": True}

        with (patch.object(tv, "home_managed", return_value=False) as managed,
              patch.object(tv, "profile", side_effect=install_chooser),
              patch.object(tv, "start_services") as start):
            self.assertEqual(service.perform(tv, {"action": "set-home"}), {"error": "home-chooser"})
            start.assert_not_called()

    def test_setup_home_is_opt_in(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        with (
            patch.object(tv, "profile", side_effect=lambda _: tv.SELECTION.touch()) as select,
            patch.object(tv, "active", return_value=False),
            patch.object(tv, "start_services") as start,
            patch.object(tv, "healthy") as health,
        ):
            self.assertFalse(service.info(tv, "setup")["complete"])
            select.assert_not_called()
            self.assertFalse(tv.SELECTION.exists())
            request = dict(action="setup-finish", useHome=True, language="ja", region="JP", automatic=False, privacy=False)
            self.assertTrue(service.perform(tv, request)["selected"])
            self.assertTrue(service.perform(tv, request)["complete"])
            select.assert_called_once_with("enable")
            start.assert_called_once_with(["home", "shell"])
            health.assert_called_once_with(["home", "shell"])

    def test_analytics_stays_on_device(self):
        for mode, expected in [(None, "off"), ("unknown", "off"), ("limited", "limited"), ("full", "off")]:
            with self.db:
                self.db.execute("INSERT OR REPLACE INTO kv VALUES('analytics', ?)", ('{"scope":"full"}',))
                user_data.apply_setup(self.db, dict(language="en", region="US", useHome=False, analytics=mode))
            self.assertEqual(self.db.execute("SELECT v FROM kv WHERE k='analyticsMode'").fetchone()[0], f'"{expected}"')
            self.assertFalse(self.db.execute("SELECT 1 FROM kv WHERE k='analytics'").fetchone())
        with self.db:
            self.db.execute("INSERT OR REPLACE INTO kv VALUES('analyticsMode', ?)", ('"full"',))
            self.db.execute("INSERT OR REPLACE INTO kv VALUES('analytics', ?)", ('{"scope":"full"}',))
        doc = user_data.export(tv)
        self.assertNotIn("analytics", doc["settings"])
        self.assertNotIn("analyticsMode", doc["settings"])
        self.assertFalse(user_data.portable("analyticsMode"))

    def test_setup_not_now_commits_once(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        req = dict(action="setup-finish", useHome=False, language="es", region="ES",
                   privacy=True, automatic=True)
        with patch.object(tv, "profile") as select, patch.object(service.setup, "set_privacy") as privacy:
            self.assertFalse(service.info(tv, "setup")["complete"])
            self.assertTrue(service.perform(tv, req)["complete"])
            self.assertTrue(service.perform(tv, req)["complete"])
            select.assert_not_called()
            privacy.assert_called_once_with(tv, True)
            self.assertTrue((tv.DATA / "automatic-updates").exists())
            saved = user_data.settings(self.db)
            self.assertEqual(saved["prefs"]["uiLanguage"], "es")
            self.assertEqual(saved["prefs"]["tmdbRegion"], "ES")
            self.assertTrue(saved["prefs"]["replaceVolumeSlider"])
            self.assertFalse(saved["remoteButtons"]["home"]["enabled"])

    def test_failed_privacy_opt_in_does_not_block_setup(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        req = dict(action="setup-finish", useHome=False, language="es", region="ES",
                   privacy=True, automatic=False)
        with patch.object(service.setup, "set_privacy", side_effect=RuntimeError("unsupported")):
            result = service.perform(tv, req)
        self.assertTrue(result["complete"])
        self.assertEqual(result["unavailable"], ["privacy"])
        self.assertFalse((tv.DATA / "privacy/enabled").exists())
        self.assertEqual(user_data.settings(self.db)["prefs"]["uiLanguage"], "es")

    def test_incomplete_privacy_cleanup_is_not_ignored(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        req = dict(action="setup-finish", useHome=False, language="es", region="ES",
                   privacy=True, automatic=False)
        marker = tv.DATA / "privacy/pending"
        marker.parent.mkdir(exist_ok=True)
        marker.touch()
        with patch.object(service.setup, "set_privacy", side_effect=RuntimeError("rollback failed")):
            with self.assertRaises(RuntimeError):
                service.perform(tv, req)
        self.assertFalse(service.setup.state(tv)["complete"])

    def test_settings_import_reconciles_privacy_without_changing_home(self):
        flag = tv.DATA / "privacy/enabled"
        tv.atomic(flag, b"1")
        doc = user_data.export(tv)
        flag.unlink()
        doc["useHome"] = True
        with (
            patch.object(tv, "active", return_value=False), patch.object(tv, "stop_services"),
            patch.object(tv, "stop_launcher"), patch.object(tv, "start_services"), patch.object(tv, "present"),
            patch.object(service.setup, "apply_privacy") as privacy,
            patch.object(service.setup, "select_home") as home,
        ):
            service.restore_backup(tv, {"action":"import"}, doc)
            privacy.assert_called_once_with(tv, True)
            home.assert_not_called()
            self.assertTrue(flag.exists())

    def test_setup_import_cold_starts_home(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        file = Path(service.perform(tv, {"action": "export", "password": ""})["path"])
        self.assertNotIn("setup.json", archive.unseal(file.read_bytes(), "")["files"])
        req = dict(action="import", file=file.name, password="", finishSetup=True)
        probe = dict(req, action="setup-verify")
        self.assertEqual(service.perform(tv, dict(probe,password="wrong"))["verification"], "password")
        self.assertEqual(service.perform(tv, probe)["verification"], "ready")
        self.assertFalse(service.info(tv, "setup")["complete"])
        with (
            patch.object(tv, "active", return_value=False), patch.object(tv, "stop_services"),
            patch.object(tv, "stop_launcher") as stop, patch.object(tv, "start_services"),
            patch.object(tv, "present") as present,
        ):
            service.perform(tv, req)
        stop.assert_called_once()
        present.assert_called_once()
        state = service.info(tv, "setup")
        self.assertTrue(state["complete"])
        self.assertNotIn("step", state)

    def test_setup_import_failure_restores_database_and_files(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        tv.SELECTION.touch()
        profile = tv.DATA / "profile.json"
        profile.write_bytes(b'{"name":"old"}')
        file = Path(service.perform(tv, {"action": "export", "password": ""})["path"])
        tv.SELECTION.unlink()
        profile.write_bytes(b'{"name":"current"}')
        with self.db:
            self.db.execute("UPDATE kv SET v=? WHERE k='prefs'", ('{"uiLanguage":"ja"}',))
        with (
            patch.object(tv, "active", return_value=False), patch.object(tv, "stop_services"),
            patch.object(tv, "stop_launcher"), patch.object(tv, "start_services"),
            patch.object(tv, "present") as present,
            patch.object(tv, "profile", side_effect=lambda _: tv.SELECTION.touch()),
            patch.object(tv, "healthy", side_effect=RuntimeError("remote")),
            patch.object(tv, "restore_home", side_effect=tv.SELECTION.unlink),
        ):
            with self.assertRaisesRegex(RuntimeError, "remote"):
                service.perform(tv, dict(action="import", file=file.name, password="", finishSetup=True))
        self.assertEqual(user_data.settings(self.db)["prefs"], {"uiLanguage": "ja"})
        self.assertEqual(profile.read_bytes(), b'{"name":"current"}')
        self.assertFalse(service.setup.state(tv)["complete"])
        self.assertFalse(tv.SELECTION.exists())
        present.assert_called_once()

    def test_setup_failed_home_activation(self):
        tv.save(tv.ACTIVE, {"id": tv.ID})
        finish = dict(action="setup-finish", useHome=True, language="ja", region="JP", automatic=False, privacy=False)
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

    def test_restore_waits_for_system_home_and_preserves_setup(self):
        tv.save(tv.DATA / "setup.json", {"complete": True})
        with (
            patch.object(tv, "restore_home", return_value={"selection": "system"}),
            patch.object(tv, "luna") as launch,
            patch.object(tv, "foreground", return_value="system") as foreground,
            patch.object(tv, "stop_launcher") as stop,
        ):
            self.assertEqual(service.perform(tv, {"action": "restore"}), {"home": "system"})
            launch.assert_called_once_with(tv.SAM + "launch", id="system")
            foreground.assert_called_once()
            stop.assert_called_once_with()
        self.assertTrue(service.info(tv, "setup")["complete"])

    def test_reset(self):
        with patch.object(tv, "reset", return_value={"reset": True}) as reset:
            with self.assertRaises(RuntimeError):
                service.perform(tv, {"action": "unknown"})
            reset.assert_not_called()
            self.assertEqual(service.perform(tv, {"action": "reset"}), {"reset": True})
            reset.assert_called_once_with()


if __name__ == "__main__":
    unittest.main()
