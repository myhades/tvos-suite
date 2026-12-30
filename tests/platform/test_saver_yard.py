"""Exercise webOS presentation and fallback without a TV or media library."""

import json
import sys
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/screensaver"))
from snoopy import webos_yard as yard, webos_plane as display
from snoopy.webos_playback import Playback
from snoopy.yard_movie import boxes


class YardTests(unittest.TestCase):
    def setUp(self):
        with patch.object(Playback, "_launch"):
            self.player = Playback("test", iter(()), 0)

    def test_display_window_only_for_own_video(self):
        plane = dict(
            appId="io.github.myhades.tvossuite",
            connectedSource="VDEC",
            connected=True,
            sink="MAIN",
            context="clip",
            fullScreen=False,
            displayOutput={"width": 0},
        )

        def status():
            return SimpleNamespace(
                stdout=json.dumps(dict(returnValue=True, video=[plane]))
            )

        with patch.object(
            display.subprocess, "run", side_effect=lambda *a, **kw: status()
        ) as run:
            display.expose_video()
            self.assertEqual(
                json.loads(run.call_args.args[0][-1]),
                {"context": "clip", "fullScreen": True},
            )
            plane.update(fullScreen=True, displayOutput={"width": 3840})
            run.reset_mock()
            display.expose_video()
            run.assert_called_once()
            plane.update(appId="other")
            run.reset_mock()
            with self.assertRaises(RuntimeError):
                display.expose_video()
            run.assert_called_once()

    def test_exit_frame_requires_own_plane_throughout_capture(self):
        temp = display.tempfile.TemporaryDirectory
        def real_temp(**kwargs):
            return temp()
        self.player.video_context = "active"
        active = dict(connected=True, context="active", appId="io.github.myhades.tvossuite",
                      sink="MAIN", fullScreen=True)
        for before, after, expected in (("other", "other", None), ("active", "other", None),
                                        ("active", "active", b"picture")):
            contexts = iter((before, after))
            captured = []
            def request(uri, **params):
                if uri.endswith("getStatus"):
                    return {"video": [dict(active, context=next(contexts))]}
                captured.append(Path(params["path"]))
                captured[-1].write_bytes(b"picture")
                return {}
            with patch.object(display, "_request", side_effect=request), patch.object(
                    display.tempfile, "TemporaryDirectory", side_effect=real_temp):
                self.assertEqual(display.exit_frame(self.player), expected)
            self.assertEqual(bool(captured), before == "active")
            self.assertFalse(any(path.exists() for path in captured))

    def test_window_subscription(self):
        def event(context, width):
            return json.dumps(
                {
                    "video": [
                        dict(
                            context=context,
                            connected=True,
                            displayOutput={"width": width},
                        )
                    ]
                }
            )

        restored = threading.Event()
        self.player.video_context = "active"
        with (
            patch.object(display.subprocess, "Popen") as process,
            patch.object(display, "expose_video", side_effect=restored.set) as expose,
        ):
            bus = process.return_value.__enter__.return_value
            bus.stdout = [event("other", 0), event("active", 3840), event("active", 0)]
            with display.watch_window(self.player):
                self.assertTrue(restored.wait(1))
            expose.assert_called_once_with()
            bus.terminate.assert_called_once_with()
            self.assertIsNone(self.player.video_context)

    def test_driver_clock(self):
        state = [24, 0, -1, 24, 0]
        timestamps = iter(range(24))

        def advance():
            n = next(timestamps)
            state[4] = state[2]
            return f"PORT0 HEVC\n prev.pts : {7499 + n * 3750}"

        with (
            patch.object(display, "DISPLAY", read_text=advance),
            patch.object(display, "expose_video") as expose,
        ):
            yard.present(
                self.player,
                "yard",
                state,
                24,
                0,
                threading.Event(),
                Mock(poll=lambda: None),
                b"hold",
            )
        expose.assert_called_once_with()
        self.assertEqual(self.player.yard_position, 23)
        self.assertTrue(self.player.holding)
        self.assertEqual(self.player.latest, b"hold")
        self.assertEqual(state[1:3], [23, 23])

    def test_late_matte_keeps_advancing(self):
        state = [24, 0, -1, 24, 0]
        timestamps = iter(range(32))

        def advance():
            n = next(timestamps)
            state[4] = state[2]
            # After the prebuffer empties each new frame is one tick late.
            state[0] = max(24, n)
            return f"PORT0 HEVC\n prev.pts : {7499 + n * 3750}"

        with (
            patch.object(display, "DISPLAY", read_text=advance),
            patch.object(display, "expose_video") as expose,
        ):
            yard.present(
                self.player,
                "yard",
                state,
                32,
                0,
                threading.Event(),
                Mock(poll=lambda: None),
                None,
            )
        expose.assert_called_once_with()
        self.assertEqual(state[2], 30)

    def test_movie_uses_video_plane(self):
        scene = SimpleNamespace(
            name="film", duration=960, ambience_wipes=(0, 0, 930, 960)
        )
        self.enterContext(patch.object(display, "watch_window"))
        self.player.hybrid = True
        with patch(
            "snoopy.webos_film.run", side_effect=lambda *_: self.player.close()
        ) as run:
            self.player._video(iter([scene]), threading.Lock())
        run.assert_called_once_with(self.player, scene, 0)

    def test_batch_ends_before_next_visit(self):
        scenes = [
            SimpleNamespace(name="idle", duration=40, last_in_yard=last)
            for last in (False, True, True)
        ]
        self.enterContext(patch.object(display, "watch_window"))
        self.player.hybrid = True
        with patch.object(
            yard, "run", side_effect=lambda *_: self.player.close()
        ) as run:
            self.player._video(iter(scenes), threading.Lock())
        run.assert_called_once_with(self.player, scenes[:2], 0)
        self.assertIsNone(self.player.yard_start)
        self.assertEqual(self.player.yard_path, "")

    def test_hold_groups_keep_clip_order(self):
        pose = Path("101_BP001.mov")
        intro = Path("intro.mov")
        long = Path("102_BP005.mov")
        clips = [intro, pose, pose, pose, long, long]
        with patch.object(yard.media, "clip_info", side_effect=[(40, 24), (70, 24)]):
            groups = list(yard.alpha_groups(clips))
        self.assertEqual(groups, [(1, [intro]), (3, [pose]), (1, [long, long])])
        self.assertEqual([p for count, group in groups for p in group * count], clips)

    def test_worker_failure(self):
        with self.assertRaises(RuntimeError):
            yard.present(
                self.player,
                "yard",
                [0] * 5,
                24,
                0,
                threading.Event(),
                Mock(poll=lambda: 5),
                None,
            )
        self.assertFalse(self.player.video_ready.is_set())

    def test_invalid_mov(self):
        for bad in (b"x", bytes(8), bytes.fromhex("000001006d646174")):
            with self.assertRaises(ValueError):
                list(boxes(bad))


if __name__ == "__main__":
    unittest.main()
