from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos/shell"))
import saver_policy


class SaverPolicy(unittest.TestCase):
    def test_saver_sound(self):
        def playing(app, state):
            return saver_policy.media_playing({"foregroundAppInfo": [{"appId": app, "playState": state}]}, "home")

        self.assertTrue(playing("spotify-beehive", "playing"))
        self.assertTrue(playing("video", "MEDIA_PLAYING"))
        self.assertFalse(playing("spotify-beehive", "paused"))
        self.assertFalse(playing("home", "playing"))
        self.assertFalse(saver_policy.media_playing({}, "home"))

    def test_native_overlay_wins_even_with_active_power_and_underlying_app(self):
        windows = [
            {"appId": "netflix", "primary": True, "displayId": 0, "windowType": "_WEBOS_WINDOW_TYPE_CARD"},
            {"appId": saver_policy.NATIVE_APP, "displayId": 0, "windowType": "_WEBOS_WINDOW_TYPE_SCREENSAVER"},
        ]
        self.assertTrue(saver_policy.native_active({"state": "Active"}, windows))
        self.assertFalse(saver_policy.may_present({"state": "Active"}, windows))
        self.assertTrue(saver_policy.native_active({"state": "Screen Saver"}, windows[:1]))
        self.assertFalse(saver_policy.may_present(
            {"state": "Active", "processing": "Request Screen Saver"}, windows[:1]))
        self.assertTrue(saver_policy.may_present({"state": "Active"}, windows[:1]))

    def test_paused_movie_keeps_its_video_decoder_and_window(self):
        session = {"appId": "netflix", "playState": "paused", "type": "media", "mediaId": "movie"}
        video = {"foregroundVideoWindow": [{"appId": "netflix", "context": "movie", "fullScreen": True}]}
        pipelines = [{"id": "movie", "currentAppId": "netflix",
                      "resource": [{"resource": "ADEC"}, {"resource": "VDEC"}]}]
        self.assertEqual(saver_policy.playback("netflix", "launcher", {"foregroundAppInfo": [session]},
                                             video, pipelines), "idle")
        session["playState"] = "playing"
        self.assertEqual(saver_policy.playback("netflix", "launcher", {"foregroundAppInfo": [session]},
                                             video, pipelines), "video")

    def test_missing_session_and_pipeline_only_playback(self):
        media = {"foregroundAppInfo": []}
        video = {"foregroundVideoWindow": []}
        def classify(app, pipes):
            return saver_policy.playback(app, "launcher", media, video, pipes)

        self.assertEqual(classify("netflix", []), "unknown")
        pipe = dict(currentAppId="netflix", mediaState="MEDIA_PLAY", resource=[{"resource": "ADEC"}])
        self.assertEqual(classify("netflix", [pipe]), "video")
        pipe["currentAppId"] = "spotify-beehive"
        self.assertEqual(classify("spotify-beehive", [pipe]), "audio")
        pipe["mediaState"] = "MEDIA_PAUSE"
        self.assertEqual(classify("spotify-beehive", [pipe]), "idle")
        del pipe["mediaState"]
        self.assertEqual(classify("spotify-beehive", [pipe]), "unknown")
        self.assertEqual(classify("settings", []), "idle")

    def test_active_audio_is_distinct_from_unknown_and_video_wins(self):
        audio = {"appId": "music", "playState": "playing", "type": "media", "mediaId": "song"}
        media = {"foregroundAppInfo": [audio]}
        video = {"foregroundVideoWindow": []}
        pipes = [{"id": "song", "currentAppId": "music", "resource": [{"resource": "ADEC"}]}]
        self.assertEqual(saver_policy.playback("music", "launcher", media, video, pipes), "audio")
        self.assertEqual(saver_policy.playback("music", "launcher", media, video, []), "unknown")
        media["foregroundAppInfo"].append({"appId": "browser", "type": "media",
                                           "playState": "playing", "mediaId": "video"})
        video["foregroundVideoWindow"].append({"appId": "browser", "context": "video"})
        self.assertEqual(saver_policy.playback("browser", "launcher", media, video, pipes), "video")
        self.assertEqual(saver_policy.playback("browser", "launcher", {}, video, pipes), "unknown")


if __name__ == "__main__":
    unittest.main()
