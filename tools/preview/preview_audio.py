"""One SDL output for navigation. The GUI only posts timestamped cues."""
import os
from array import array
import queue
import sys
import threading
import time

from PyQt5.QtCore import QObject, pyqtSlot


class NavigationSounds(QObject):
    def __init__(self, directory):
        super().__init__()
        self.requests = queue.Queue(maxsize=8)
        self.closing = threading.Event()
        self.audible = threading.Event()
        self.audible.set()
        self.mono = False
        self.worker = threading.Thread(target=self._run, args=(directory,), daemon=True)
        self.worker.start()

    @pyqtSlot(bool)
    def setMono(self, mono):
        self.mono = mono

    @pyqtSlot(str, float, float)
    def play(self, cue, left, right):
        try:
            self.requests.put_nowait((time.monotonic(), ("mono/" if self.mono and cue else "") + cue, left, right))
        except queue.Full:
            pass

    def close(self):
        self.closing.set()
        self.play("", 0, 0)
        self.worker.join(timeout=1)

    @pyqtSlot(bool)
    def setAudible(self, value):
        if value:
            self.audible.set()
        else:
            self.audible.clear()
        self.play("", 0, 0)

    @staticmethod
    def _open_mixer(mixer, paths):
        mixer.init(frequency=48000, size=-16, channels=2, buffer=512)
        mixer.set_num_channels(10)
        samples = {cue: mixer.Sound(str(path)) for cue, path in paths.items()}
        for sample in samples.values():
            peak = max(map(abs, array("h", sample.get_raw())), default=0)
            if peak > 2949:
                sample.set_volume(2949 / peak)
        return samples, [mixer.Channel(i) for i in range(10)]

    def _run(self, directory):
        os.environ.setdefault("PYGAME_HIDE_SUPPORT_PROMPT", "1")
        from pygame import mixer, error

        paths = {path.stem: path for path in directory.glob("*.wav")}
        paths.update({"mono/" + path.stem: path for path in (directory / "mono").glob("*.wav")})
        samples = {}
        retry_at = 0
        reported_failure = False

        def release():
            samples.clear()
            if mixer.get_init():
                mixer.quit()

        try:
            while not self.closing.is_set():
                wait = None
                if not self.audible.is_set():
                    release()
                    retry_at = 0
                elif not mixer.get_init():
                    if time.monotonic() >= retry_at:
                        try:
                            samples, channels = self._open_mixer(mixer, paths)
                            reported_failure = False
                        except (error, OSError) as exc:
                            release()
                            retry_at = time.monotonic() + 0.25
                            if not reported_failure:
                                print(f"Navigation audio unavailable: {exc}", file=sys.stderr)
                                reported_failure = True
                    if not mixer.get_init():
                        wait = max(0, retry_at - time.monotonic())

                try:
                    started, cue, left, right = self.requests.get(timeout=wait)
                except queue.Empty:
                    continue
                if not self.audible.is_set() or cue not in samples or time.monotonic() - started > 0.09:
                    continue
                pool = channels[6:] if cue.rsplit("/", 1)[-1].startswith("navigation_") else channels[:6]
                try:
                    for channel in pool:
                        if not channel.get_busy():
                            channel.set_volume(left, right)
                            channel.play(samples[cue])
                            break
                except error:
                    release()
                    retry_at = time.monotonic() + 0.25
        finally:
            release()
