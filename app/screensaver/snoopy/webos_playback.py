"""Run the shared scene timeline against webOS's local audio server."""
from collections import Counter
from contextlib import closing
from itertools import tee
import logging
from queue import Empty, Full, Queue
import threading
import time

import numpy as np

from . import webos_film, webos_plane, webos_raster, webos_yard
from .audio_fade import AudioFade
from .webos_audio import PulseOutput
from .renderer import Ambience, RATE, YardPlayback, pictures, soundtrack
from .timeline import FPS


FORMAT = (1280, 720)
LEASE_SECONDS = 4


class Playback:
    def __init__(self, token, scenes, volume, output=PulseOutput, dimensions=FORMAT, hybrid=False, overlay=False, mono=False):
        self.token = token
        self.volume = volume
        self.mono = mono
        self.fade = AudioFade(volume)
        self.sound_lock = threading.Lock()
        self.sound_revision = 0
        self.last_read = time.monotonic()
        self.latest = None
        self.error = ""
        self.video, self.audio = Queue(5), Queue(8)
        self.quit = threading.Event()
        self.audio_ended = threading.Event()
        self.video_ready = threading.Event()
        self.clock_ready = threading.Event()
        self.start_time = 0
        self.audio_delay = 0
        self.output = output
        self.dimensions = dimensions
        self.hybrid = hybrid and webos_yard.available()
        self.overlay = overlay
        self.yard_path = ""
        self.video_context = None
        self.plane_moving = False
        self.holding = self.hold_ready = False
        self.yard_start = self.yard_position = None
        self.playhead = self.decoded = -1
        lock = threading.Lock()
        video, audio = tee(scenes) if volume else (scenes, None)
        self._launch(self._video, video, lock)
        if audio is not None:
            self._launch(self._audio, audio, lock)
        else:
            self.audio_ended.set()
        self._launch(self._present)
        self._launch(self._play)

    def _launch(self, target, *args):
        def run():
            try:
                target(*args)
            except Exception:
                logging.exception("Snoopy playback failed in %s", target.__name__)
                self.error = "Snoopy playback failed"
                self.quit.set()
        threading.Thread(target=run, daemon=True).start()

    def _queue(self, queue, value):
        while not self.quit.is_set():
            try:
                queue.put(value, timeout=.05)
                return True
            except Full:
                pass
        return False

    def _hardware(self, scene, scenes, lock, scene_start):
        # One video pipeline per residency, never restart it at a pose cut.
        self.holding = self.hold_ready = False
        self.yard_start = scene_start
        group = [scene]
        with lock:
            while scene.name == "idle" and not group[-1].last_in_yard:
                group.append(next(scenes))
        try:
            with webos_plane.watch_window(self):
                if scene.name != "idle":
                    webos_film.run(self, scene, scene_start)
                else:
                    webos_yard.run(self, group, scene_start)
            return scene_start + sum(item.duration for item in group), []
        except Exception:
            logging.exception("Falling back to software playback")
            self.hybrid = False
            pending = group
            while pending and scene_start + pending[0].duration <= self.playhead:
                scene_start += pending.pop(0).duration
            return scene_start, pending
        finally:
            if self.clock_ready.is_set():
                self.start_time = time.monotonic() - (self.playhead+1)/FPS
            self.yard_start = self.yard_position = None
            self.yard_path = ""

    def _video(self, scenes, lock):
        view = None
        cache = webos_raster.SpriteCache()
        scene_start = 0
        pending = []
        try:
            while not self.quit.is_set():
                if pending:
                    scene = pending.pop(0)
                else:
                    with lock:
                        scene = next(scenes)
                if self.hybrid and (scene.name == "idle" or scene.ambience_wipes):
                    scene_start, pending = self._hardware(scene, scenes, lock, scene_start)
                    continue
                if view is None:
                    view = YardPlayback(scene.base, *self.dimensions, webos_raster, cache.read)
                    # Warm a short recurring opening pose before starting the
                    # clock. The rest of the scene still composites live.
                    repeats = Counter(cue.path for cue in scene.layers if cue.kind == "sprite")
                    for cue in scene.layers:
                        if repeats[cue.path] <= 1 or cue.end-cue.start > 2*FPS:
                            continue
                        with closing(view.open_layer(cue)) as opening:
                            deadline = time.monotonic()+3.5
                            for _ in opening:
                                if self.quit.is_set() or self.expired():
                                    return
                                if time.monotonic() >= deadline:
                                    break
                        break
                # A decoder that runs slower than the audio clock cannot catch up
                # by discarding every subsequent picture. Keep presenting, and
                # pace the clock to the decoder when the fallback queue empties.
                with closing(pictures(scene, view)) as stream:
                    for offset, picture in enumerate(stream):
                        if self.quit.is_set():
                            return
                        self.decoded = scene_start + offset
                        frame = scene_start + offset, webos_raster.encoded(picture, *self.dimensions)
                        if not self._queue(self.video, frame):
                            return
                        self.video_ready.set()
                scene_start += scene.duration
        finally:
            if view is not None:
                view.close()

    def _audio(self, scenes, lock):
        bed = Ambience()
        try:
            while not self.quit.is_set():
                with lock:
                    scene = next(scenes)
                with closing(soundtrack(scene, bed, self.mono)) as stream:
                    for samples in stream:
                        if not self._queue(self.audio, samples):
                            return
        finally:
            bed.close()
            self.audio_ended.set()

    def _take(self, queue, optional=False):
        while not self.quit.is_set() and not (optional and self.audio_ended.is_set() and queue.empty()):
            try:
                return queue.get(timeout=.06)
            except Empty:
                if self.expired():
                    self.quit.set()
        return None

    def set_sound(self, enabled, revision):
        if type(enabled) is not bool or type(revision) is not int:
            raise ValueError("Invalid sound command")
        with self.sound_lock:
            if revision > self.sound_revision:
                self.sound_revision = revision
                self.fade.set_enabled(enabled, time.monotonic())

    def scale_output(self, samples):
        # A visible Qt overlay alone doesn't prove the movie beneath it moved.
        if (self.overlay and self.yard_start is not None and self.playhead >= self.yard_start
                and not self.plane_moving):
            return bytes(len(samples))
        # Apply the ramp after dequeue, so prebuffered frames also fade on Back.
        now = time.monotonic()
        with self.sound_lock:
            start = self.fade.gain(now)
            end = self.fade.gain(now + len(samples) / (4 * RATE))
        if start == end == 1:
            return samples
        if start == end == 0:
            return bytes(len(samples))
        pcm = np.frombuffer(samples, dtype="<i2").reshape(-1, 2)
        gain = start if start == end else np.linspace(start, end, len(pcm), endpoint=False, dtype=np.float32)[:, None]
        return (pcm * gain).astype("<i2").tobytes()

    def _play(self):
        sink = None
        try:
            while not self.video_ready.wait(.06):
                if self.quit.is_set() or self.expired():
                    return
            index = 0
            while not self.quit.is_set() and not self.expired():
                samples = self._take(self.audio, optional=True) if self.volume else None
                if self.quit.is_set() or self.expired():
                    break
                if not index:
                    if samples is not None:
                        try:
                            sink = self.output()
                        except OSError:
                            logging.exception("Snoopy audio unavailable, continuing without sound")
                    self.start_time = time.monotonic()
                while (boundary := self.yard_start) is not None and index >= boundary:
                    position = self.yard_position
                    if position is not None and position >= index:
                        self.start_time = time.monotonic() - index/FPS
                        break
                    if self.quit.wait(.003) or self.expired():
                        return
                while self.yard_start is None and index > self.decoded + 2:
                    if self.quit.wait(.005) or self.expired():
                        return
                    self.start_time = time.monotonic() - index/FPS
                self.playhead = index
                deadline = self.start_time + index/FPS
                if self.quit.wait(max(0, deadline-time.monotonic())):
                    break
                try:
                    latency = sink.write(self.scale_output(samples)) if sink and samples else None
                except OSError:
                    logging.exception("Snoopy audio stopped, continuing without sound")
                    sink.close()
                    sink, latency = None, None
                if latency is not None:
                    delay = max(0, time.monotonic() - deadline + latency-1/FPS)
                    self.audio_delay = delay if not index else .9*self.audio_delay + .1*delay
                self.clock_ready.set()
                index += 1
        finally:
            self.quit.set()
            if sink:
                sink.close()

    def _present(self):
        while not self.clock_ready.wait(.06):
            if self.quit.is_set() or self.expired():
                return
        while not self.quit.is_set():
            frame = self._take(self.video)
            if frame is None:
                return
            index, jpeg = frame
            time_due = self.frame_time(index)
            if self.quit.wait(max(0, time_due-time.monotonic())):
                return
            self.latest = jpeg

    def frame_time(self, index):
        return self.start_time + index/FPS + self.audio_delay

    def expired(self):
        return time.monotonic() - self.last_read > LEASE_SECONDS

    def close(self):
        self.quit.set()

