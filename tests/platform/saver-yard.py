"""Exercise webOS presentation and fallback without a TV or media library."""

import sys
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/screensaver"))
from snoopy import webos_yard as yard
from snoopy.webos_playback import Playback
from snoopy.yard_movie import boxes


class YardTests(unittest.TestCase):
    def setUp(self):
        with patch.object(Playback, "_launch"):
            self.player = Playback("test", iter(()), 0)

    def test_driver_clock(self):
        state = [24, 0, -1, 24, 0]
        timestamps = iter(range(24))

        def advance():
            n = next(timestamps)
            state[4] = state[2]
            return f"PORT0 HEVC\n prev.pts : {7499 + n * 3750}"

        with patch.object(yard, "DISPLAY", read_text=advance):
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
        self.assertEqual(self.player.yard_position, 23)
        self.assertTrue(self.player.holding)
        self.assertEqual(self.player.latest, b"hold")
        self.assertEqual(state[1:3], [23, 23])

    def test_batch_ends_before_next_visit(self):
        scenes = [
            SimpleNamespace(name="idle", duration=40, last_in_yard=last)
            for last in (False, True, True)
        ]
        self.player.hybrid = True
        with patch.object(
            yard, "run", side_effect=lambda *_: self.player.close()
        ) as run:
            self.player._video(iter(scenes), threading.Lock())
        run.assert_called_once_with(self.player, scenes[:2], 0)
        self.assertIsNone(self.player.yard_start)
        self.assertEqual(self.player.yard_path, "")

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
