"""Verify the TV output gain without an audio server or any media assets."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/screensaver"))
from snoopy.webos_playback import Playback, RATE


class Sound(unittest.TestCase):
    def session(self, volume):
        with patch.object(Playback, "_launch"):
            return Playback("test", iter(()), volume)

    def test_envelope(self):
        block = np.full((RATE // 24, 2), 16000, dtype="<i2").tobytes()
        for level in (1, 0.25, 0):
            player = self.session(level)
            with patch("time.monotonic") as clock:
                def read(t):
                    clock.return_value = t
                    return np.frombuffer(player.scale_output(block), dtype="<i2").reshape(-1, 2)

                self.assertFalse(read(0).any())
                player.set_sound(True, 1)
                ramp = read(.25)
                self.assertEqual(ramp[0, 0], 8000 * level)
                self.assertTrue(np.all(np.diff(ramp[:, 0]) >= 0))
                self.assertTrue(np.array_equal(ramp[:, 0], ramp[:, 1]))
                self.assertTrue(np.all(read(.55) == 16000 * level))
                player.set_sound(False, 3)
                player.set_sound(True, 2)
                self.assertTrue(np.all(np.diff(read(.67)[:, 0]) <= 0))
                self.assertFalse(read(1).any())

    def test_back_during_entry(self):
        player = self.session(1)
        with patch("time.monotonic", return_value=.1):
            player.set_sound(True, 1)
        with patch("time.monotonic", return_value=.21):
            current = player.fade.gain(.21)
            player.set_sound(False, 2)
        self.assertAlmostEqual(current, player.fade.gain(.21))
        self.assertEqual(0, player.fade.gain(.54))


if __name__ == "__main__":
    unittest.main()
