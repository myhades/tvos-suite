"""Launcher lifecycle checks. No TV, display or running shell required."""
import sys
from tempfile import TemporaryDirectory
import time
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos"))
with patch.dict(sys.modules, {"fcntl": object()} if sys.platform == "win32" else {}):
    import home_session as session


class VolumeTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        cache = patch.object(session, "CACHE", Path(tmp.name))
        self.failed = cache.start() / "volume-failed"
        self.addCleanup(cache.stop)

    def adjust(self, code, **status):
        with patch.object(session, "call", side_effect=[
                {"volumeStatus": status}, {"returnValue": True}]) as call:
            session.adjust_volume(session.RELAY_VOLUME[code], time.monotonic())
            return call

    def test_silent_step(self):
        for code, target in [(187, 8), (188, 10)]:
            call = self.adjust(code, soundOutput="tv_speaker", volume=9, maxVolume=100)
            self.assertEqual(call.call_count, 2)
            call.assert_called_with("com.webos.service.audio/master/setVolume",
                                    {"soundOutput": "tv_speaker", "volume": target, "uiDisplay": False})
        self.assertFalse(self.failed.exists())

    def test_bounds_and_failed_read(self):
        for code, level in [(187, 0), (188, 100)]:
            self.assertEqual(self.adjust(code, soundOutput="tv_speaker", volume=level).call_count, 1)
        self.assertFalse(self.failed.exists())
        self.assertEqual(self.adjust(188).call_count, 1)
        self.assertTrue(self.failed.exists())

    def test_receiver_keeps_relative_key(self):
        call = self.adjust(187, soundOutput="external_arc",
                           externalDeviceControl=True, volumeSyncable=False)
        call.assert_called_with("com.webos.service.eim/cec/sendKeyEvent",
                                {"key": session.ARC_KEYS["volume-down"]})


class ReturnCoverTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        directory = Path(tmp.name)/"commands"
        directory.mkdir()
        self.cover = session.ReturnCover(directory)
        self.card = {"primary": True, "appId": "kodi", "windowType": "_WEBOS_WINDOW_TYPE_CARD"}
        self.overlay = {"appId": session.APP, "windowType": "_WEBOS_WINDOW_TYPE_FLOATING"}

    @patch.object(session, "launch")
    def test_wait_for_cover_then_consume_exactly_once(self, launch):
        self.cover.begin("kodi", "kodi-1.jpg")
        marker = self.cover.marker
        now = self.cover.deadline - .1
        self.cover.observe(now, [self.card], False)
        launch.assert_not_called()
        self.assertTrue(marker.exists())
        for _ in range(2):
            self.cover.observe(now, [self.card, self.overlay], False)
        self.assertFalse(marker.exists())
        launch.assert_called_once_with(session.APP, "home", "kodi", "kodi-1.jpg")

    @patch.object(session, "launch")
    def test_timeout_cannot_reuse_another_snapshot(self, launch):
        self.cover.begin("kodi", "previous-0.jpg")
        self.cover.observe(self.cover.deadline, [self.card], False)
        launch.assert_called_once_with(session.APP, "home", "kodi", "")

    @patch.object(session, "launch")
    def test_sleep_or_changed_foreground_cancels(self, launch):
        for blocked, card in [(True, self.card), (False, dict(self.card, appId="other"))]:
            self.cover.begin("kodi", "kodi-0.jpg")
            self.cover.observe(self.cover.deadline, [card, self.overlay], blocked)
            self.assertIsNone(self.cover.deadline)
        launch.assert_not_called()


class Lifecycle(unittest.TestCase):
    @patch.object(session.subprocess, "run")
    @patch.object(session, "call")
    def test_device_restart_only_for_fresh_foreground_request(self, call, run):
        stamp = str(int(time.time()*1000))
        token = "reboot:" + stamp
        for previous, asleep in [(None, False), (token, False), ("idle", True)]:
            session.request_reboot(token, previous, asleep)
        for invalid in ("reboot:1000000000000", "reload:"+stamp, stamp, None, "reboot:"):
            session.request_reboot(invalid, "idle", False)
        session.request_standby(token, "idle", False)
        self.assertIsNone(session.begin_reload(token, "idle", False))
        call.assert_not_called()
        call.return_value = {"appId": "other"}
        session.request_reboot(token, "idle", False)
        run.assert_not_called()
        call.return_value = {"appId": session.APP}
        session.request_reboot(token, "idle", False)
        run.assert_called_once_with(["systemctl", "--no-block", "reboot"], check=True, timeout=4)


    @patch.object(session, "call")
    def test_reload_only_once_from_visible_home(self, call):
        token = f"reload:{int(time.time()*1000)}"
        for previous, asleep in [(None, False), (token, False), ("idle", True)]:
            self.assertIsNone(session.begin_reload(token, previous, asleep))
        self.assertIsNone(session.begin_reload("reload:1000000000000", "idle", False))
        session.request_standby(token, "idle", False)
        call.assert_not_called()
        call.return_value = {"appId": "other"}
        self.assertIsNone(session.begin_reload(token, "idle", False))
        call.side_effect = [{"appId": session.APP}, {"returnValue": True}]
        self.assertIsNotNone(session.begin_reload(token, "idle", False))
        call.assert_called_with("com.webos.applicationManager/closeByAppId", {"id": session.APP})

    @patch.object(session, "call")
    def test_repeated_reclaims_back_off_and_recover(self, call):
        warm = session.WarmHome()
        call.return_value = {"returnValue": True, "running": []}
        for t in (0, .45, 1, 15.45, 16):
            warm.update(t, False, False, True)
            warm.fire(t)
        self.assertEqual(call.call_count, 4)
        self.assertAlmostEqual(warm.due, 105.45)
        warm.fire(106)
        self.assertEqual(call.call_count, 6)
        self.assertEqual(call.call_args.args[1]["preload"], "full")
        warm.update(107, False, False, True)
        warm.update(108, False, True, True)
        self.assertIsNone(warm.due)

    @patch.object(session, "call")
    def test_home_press_racing_preload(self, call):
        warm = session.WarmHome()
        warm.update(0, False, False, True)
        call.return_value = {"returnValue": True, "running": [{"id": session.APP}]}
        warm.fire(1)
        call.assert_called_once_with(session.RUNNING)


if __name__ == "__main__":
    unittest.main()
