"""Regression checks for mutually exclusive Home actions. No TV or Linux input needed."""
import importlib.util
from pathlib import Path
import sys
import unittest
from tempfile import TemporaryDirectory
from unittest.mock import patch

path = Path(__file__).resolve().parents[2] / "app/platform/webos/shell/remote.py"
spec = importlib.util.spec_from_file_location("remote", path)
remote = importlib.util.module_from_spec(spec)
if sys.platform == "win32":
    with patch.dict(sys.modules, {"fcntl": object()}):
        spec.loader.exec_module(remote)
else:
    spec.loader.exec_module(remote)


class ButtonOverride(unittest.TestCase):
    def test_explicit_opt_in(self):
        with TemporaryDirectory() as root, patch.object(remote, "_last_mapping", {}):
            db = Path(root) / "prefs.sqlite"
            with patch.object(remote, "DB", db):
                for key in remote.DEFAULTS:
                    self.assertFalse(remote.mapping(key)[0])
                with remote.sqlite3.connect(db) as connection:
                    connection.execute("CREATE TABLE kv(k,v)")
                    connection.execute("INSERT INTO kv VALUES('remoteButtons',?)",
                                       ('{"home":{"enabled":true},"settings":{"long":"quick"}}',))
                connection.close()
                self.assertTrue(remote.mapping("home")[0])
                self.assertFalse(remote.mapping("settings")[0])
                db.unlink()
                self.assertFalse(remote.mapping("home")[0])


class VolumeOverride(unittest.TestCase):
    def test_enabled_by_default_with_running_launcher(self):
        with TemporaryDirectory() as root:
            directory = Path(root)
            db = directory / "prefs.sqlite"
            with patch.object(remote, "DB", db), patch.object(remote, "FRAME_DIR", directory):
                running = directory / "running.json"
                running.write_text('{"launcher":true}')
                self.assertFalse(remote.replace_volume())
                with remote.sqlite3.connect(db) as connection:
                    connection.execute("CREATE TABLE kv(k,v)")
                    connection.execute("INSERT INTO kv VALUES('prefs','{}')")
                    connection.commit()
                    self.assertTrue(remote.replace_volume())
                    connection.execute("UPDATE kv SET v=?", ('{"replaceVolumeSlider":false}',))
                    connection.commit()
                    self.assertFalse(remote.replace_volume())
                    connection.execute("UPDATE kv SET v=?", ('{"replaceVolumeSlider":true}',))
                connection.close()
                self.assertTrue(remote.replace_volume())
                running.write_text('{"launcher":false}')
                self.assertFalse(remote.replace_volume())
                running.write_text('{"launcher":true}')
                (directory / "volume-failed").touch()
                self.assertFalse(remote.replace_volume())


class PointerOverride(unittest.TestCase):
    def test_motion_scroll_and_ok(self):
        with TemporaryDirectory() as root, patch.object(remote, "DB", Path(root)/"prefs.sqlite"):
            pointer = remote.PointerFilter()
            self.assertEqual(pointer.filter(1, 1198, 1, 0), 1198)
            db = remote.sqlite3.connect(remote.DB)
            db.execute("CREATE TABLE kv(k,v)")
            db.execute("INSERT INTO kv VALUES('prefs',?)", ('{"disablePointer":true}',))
            db.commit()
            for kind, code in [(3, 0), (3, 1), (2, 8), (1, 1198), (1, 1225)]:
                self.assertIsNone(pointer.filter(kind, code, 1, 1))
            for code in (1199, 28, 773, 115):
                self.assertEqual(pointer.filter(1, code, 1, 1), code)
            self.assertEqual(pointer.filter(1, 272, 1, 1), 28)
            db.execute("UPDATE kv SET v='{}'")
            db.commit()
            db.close()
            self.assertEqual(pointer.filter(1, 272, 0, 2), 28)
            self.assertEqual(pointer.filter(2, 8, 1, 2), 8)
            self.assertEqual(pointer.filter(1, 272, 1, 2), 272)


class NoticeKeys(unittest.TestCase):
    def test_notice_owns_only_its_controls(self):
        with TemporaryDirectory() as root:
            directory = Path(root)
            commands = directory / "commands"
            commands.mkdir()
            marker = directory / "notice-active"
            self.assertFalse(remote.notice_key(remote.HOME, directory))
            marker.write_text("abc:text")
            self.assertFalse(remote.notice_key(remote.HOME, directory))
            self.assertTrue(remote.notice_key(remote.BACK, directory))
            marker.write_text("abc:door")
            self.assertTrue(remote.notice_key(remote.HOME, directory, probe=True))
            self.assertEqual(len(list(commands.iterdir())), 1)
            self.assertTrue(remote.notice_key(remote.HOME, directory))
            self.assertFalse(remote.notice_key(105, directory))
            marker.write_text("abc:sleep")
            self.assertTrue(remote.notice_key(remote.HOME, directory))
            self.assertFalse(remote.notice_key(105, directory))
            marker.write_text("abc:full")
            self.assertTrue(remote.notice_key(105, directory))
            self.assertTrue(remote.notice_key(remote.HOME, directory))
            self.assertTrue(remote.notice_key(remote.BACK, directory))
            with patch.object(remote.time, "time", return_value=marker.stat().st_mtime + 3):
                self.assertFalse(remote.notice_key(remote.HOME, directory))


class HomeGestures(unittest.TestCase):
    def setUp(self):
        self.actions = []
        self.keys = remote.Gestures(self.actions.append)

    def test_single_waits_for_second_press(self):
        self.keys.key(1, 0)
        self.keys.key(0, .08)
        self.keys.advance(.28)
        self.assertEqual(self.actions, ["prepare"])
        self.keys.advance(.35)
        self.assertEqual(self.actions, ["prepare", "home"])

    def test_repeat_and_release_after_hold(self):
        self.keys.key(1, 0)
        self.keys.key(2, .20)
        self.keys.advance(.56)
        self.keys.key(2, .65)
        self.keys.key(0, .70)
        self.keys.advance(2)
        self.assertEqual(self.actions, ["prepare", "center"])

    def test_double_suppresses_single(self):
        for value, at in [(1, 0), (0, .07), (1, .20), (0, .32)]:
            self.keys.key(value, at)
        self.keys.advance(1)
        self.assertEqual(self.actions, ["prepare", "recents"])

    def test_settings_mapping(self):
        keys = remote.Gestures(self.actions.append, "settings")
        keys.key(1, 0)
        keys.key(0, .05)
        keys.advance(.4)
        keys.key(1, 1)
        keys.advance(1.6)
        keys.key(0, 1.7)
        keys.key(1, 2)
        keys.key(0, 2.04)
        keys.key(1, 2.15)
        keys.key(0, 2.19)
        self.assertEqual(self.actions, ["quick", "settings", "none"])

    def test_holding_second_press_only_fires_hold(self):
        for value, at in [(1, 0), (0, .07), (1, .20), (0, .90)]:
            self.keys.key(value, at)
        self.keys.advance(1)
        self.assertEqual(self.actions, ["prepare", "center"])


if __name__ == "__main__":
    unittest.main()
