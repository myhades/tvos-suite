"""Present the running Snoopy timeline against the sound device's sample clock."""
from itertools import tee
from contextlib import closing
import logging
from queue import Empty, Full, Queue
import threading
import time

from PyQt5.QtCore import QObject, QRectF, QTimer, Qt, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt5.QtMultimedia import QAudio, QAudioDeviceInfo, QAudioFormat, QAudioOutput
from PyQt5.QtQuick import QQuickPaintedItem

import preview_snoopy_raster

from snoopy.audio_fade import AudioFade
from snoopy.renderer import Ambience, RATE, SAMPLES, YardPlayback, pictures, soundtrack
from snoopy.timeline import FPS

WIDTH, HEIGHT = 2560, 1440
FRAME_BYTES = SAMPLES * 2 * 2
BUFFER_FRAMES = 5


def produce(scenes, scene_lock, packets, errors, stop, video, mono=False):
    # Both consumers see each randomly selected timeline once. Video decoding
    # at a wipe boundary must never hold up the sound device.
    ambience = None if video else Ambience()
    yard = None
    try:
        number = 0
        while not stop.is_set():
            with scene_lock:
                scene = next(scenes)
            if video and yard is None:
                yard = YardPlayback(scene.base, WIDTH, HEIGHT, preview_snoopy_raster)
            with closing(pictures(scene, yard) if video else soundtrack(scene, ambience, mono)) as stream:
                for index, frame in enumerate(stream):
                    packet = (number, scene.name, index, frame) if video else frame
                    while not stop.is_set():
                        try:
                            packets.put(packet, timeout=.05)
                            break
                        except Full:
                            continue
                    if stop.is_set():
                        return
                    number += 1
    except Exception as exc:
        logging.exception("Snoopy playback failed")
        errors.put(exc)
    finally:
        if ambience is not None:
            ambience.close()
        if yard is not None:
            yard.close()


class SceneVideo(QQuickPaintedItem):
    failed = pyqtSignal(str)
    frameReadyChanged = pyqtSignal()

    @pyqtProperty(bool, notify=frameReadyChanged)
    def frameReady(self):
        return self.picture is not None

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setOpaquePainting(True)
        self.stop_event = None
        self.audio = None
        self.device = None
        self.picture = None
        self.timer = QTimer(self)
        self.schedule = None
        self.timer.setTimerType(Qt.PreciseTimer)
        self.timer.setInterval(6)
        self.timer.timeout.connect(self.present)

    @pyqtSlot("QVariantMap")
    def updateEnvironment(self, environment):
        if self.schedule is not None:
            self.schedule.environment = environment

    @pyqtSlot(QObject, float, "QVariantMap", str, bool)
    def start(self, library, volume, environment, opening="", mono=False):
        self.close()
        self.pictures = Queue(BUFFER_FRAMES)
        self.sounds = Queue(2 * BUFFER_FRAMES)
        self.errors = Queue()
        self.stop_event = threading.Event()
        self.next_picture = None
        self.tail = b""
        self.written = 0
        self.started = None
        self.volume = volume
        self.fade = AudioFade(volume)
        lock = threading.Lock()
        self.schedule = library.take_schedule(opening)
        self.updateEnvironment(environment)
        video, audio = tee(self.schedule.scenes())
        for scenes, packets, is_video in ((video, self.pictures, True), (audio, self.sounds, False)):
            threading.Thread(target=produce, args=(scenes, lock, packets, self.errors, self.stop_event, is_video, mono),
                             daemon=True).start()
        self.timer.start()

    @pyqtSlot(bool)
    def setSound(self, enabled):
        if self.schedule is not None:
            self.fade.set_enabled(enabled, time.monotonic())

    def start_audio(self):
        fmt = QAudioFormat()
        fmt.setCodec("audio/pcm")
        fmt.setSampleRate(RATE)
        fmt.setSampleSize(16)
        fmt.setSampleType(QAudioFormat.SignedInt)
        fmt.setByteOrder(QAudioFormat.LittleEndian)
        fmt.setChannelCount(2)
        output = QAudioDeviceInfo.defaultOutputDevice()
        if self.volume and not output.isNull() and output.isFormatSupported(fmt):
            self.audio = QAudioOutput(output, fmt, self)
            self.audio.setVolume(0.0)
            self.audio.setBufferSize(BUFFER_FRAMES * FRAME_BYTES)
            self.device = self.audio.start()
        self.started = time.monotonic()

    @pyqtSlot()
    def close(self):
        self.timer.stop()
        self.schedule = None
        if self.stop_event:
            self.stop_event.set()
            self.stop_event = None
        if self.audio is not None:
            self.audio.stop()
            self.audio.deleteLater()
            self.audio = self.device = None
        had_picture = self.picture is not None
        self.picture = None
        if had_picture:
            self.frameReadyChanged.emit()
        self.next_picture = None
        self.sounds = self.pictures = None
        self.update()

    def present(self):
        if not self.errors.empty():
            self.timer.stop()
            self.failed.emit(str(self.errors.get_nowait()))
            return
        if self.started is None:
            if self.pictures.qsize() < BUFFER_FRAMES or self.sounds.qsize() < BUFFER_FRAMES:
                return
            self.start_audio()
        if self.device:
            gain = self.fade.gain(time.monotonic())
            if abs(self.audio.volume() - gain) > 0.00001:
                self.audio.setVolume(gain)
        if self.device and self.audio.error() in (QAudio.FatalError, QAudio.IOError):
            self.timer.stop()
            self.failed.emit("The audio output device stopped.")
            return
        clock = (self.audio.processedUSecs()/1e6 if self.device else time.monotonic()-self.started)
        playhead = int(clock*FPS)
        while self.written < (playhead + BUFFER_FRAMES) * FRAME_BYTES:
            if self.device and self.audio.bytesFree() <= 0:
                break
            if not self.tail:
                try:
                    self.tail = self.sounds.get_nowait()
                except Empty:
                    break
            size = len(self.tail)
            if self.device:
                size = self.device.write(self.tail[:self.audio.bytesFree()])
                if size <= 0:
                    break
            self.written += size
            self.tail = self.tail[size:]
            if self.tail:
                break

        while True:
            if self.next_picture is None:
                try:
                    self.next_picture = self.pictures.get_nowait()
                except Empty:
                    break
            if self.next_picture[0] > playhead:
                break
            first_picture = self.picture is None
            _, self.scene_name, self.scene_frame, self.picture = self.next_picture
            if first_picture:
                self.frameReadyChanged.emit()
            self.next_picture = None
            self.update()

    def paint(self, painter):
        picture = self.picture
        if picture:
            painter.save()
            painter.scale(self.width()/WIDTH, self.height()/HEIGHT)
            picture.paint(painter)
            painter.restore()
        else:
            painter.fillRect(QRectF(0, 0, self.width(), self.height()), Qt.black)
