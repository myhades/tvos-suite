"""Desktop decoder for the bundled Himalayan Peaks setup background."""
from queue import Empty, Full, Queue
from threading import Event, Thread
from time import monotonic

import av
from PyQt5.QtCore import Qt, QTimer, QUrl, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt5.QtGui import QImage
from PyQt5.QtQuick import QQuickItem, QSGSimpleTextureNode, QSGTexture
from PyQt5 import sip


def decode(path, frames, stop):
    def send(value):
        while not stop.is_set():
            try:
                frames.put(value, timeout=.05)
                return
            except Full:
                continue

    try:
        with av.open(path) as container:
            video = container.streams.video[0]
            video.thread_type = "AUTO"
            video.thread_count = 5
            duration = round(video.duration * video.time_base * 1000)
            converter = av.video.reformatter.VideoReformatter()
            for packet in container.demux(video):
                if stop.is_set():
                    return
                for frame in packet.decode():
                    if stop.is_set():
                        return
                    pixels = converter.reformat(frame, width=1920, height=1080, format="bgra",
                                                interpolation="FAST_BILINEAR")
                    # The scene graph can retain a native image after the Python
                    # wrapper and its decoder buffer have been released.
                    plane = pixels.planes[0]
                    image = QImage(memoryview(plane), pixels.width, pixels.height,
                                   plane.line_size, QImage.Format_RGB32).copy()
                    send((round(frame.time * 1000), duration, image))
    except Exception as exc:
        print("Setup background:", exc, flush=True)
    finally:
        send(None)


class SetupVideo(QQuickItem):
    positionChanged = pyqtSignal()
    frameReadyChanged = pyqtSignal()
    playingChanged = pyqtSignal()
    sourceChanged = pyqtSignal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setFlag(QQuickItem.ItemHasContents)
        self._ended = False
        self._source = QUrl()
        self._playing = False
        self._position = self._duration = 0
        self._image = QImage()
        self._clock = None
        self._pending = None
        self._timer = QTimer(self)
        self._timer.setTimerType(Qt.PreciseTimer)
        self._timer.setSingleShot(True)
        self._timer.timeout.connect(self.tick)
        self._stop = Event()
        self.destroyed.connect(self._stop.set)

    @pyqtProperty(QUrl, notify=sourceChanged)
    def source(self):
        return self._source

    @source.setter
    def source(self, url):
        if not url.isLocalFile() or self._source == url:
            return
        self._source = url
        self._frames = Queue(maxsize=6)
        Thread(target=decode, args=(url.toLocalFile(), self._frames, self._stop), daemon=True).start()
        self._timer.start(0)
        self.sourceChanged.emit()

    @pyqtProperty(bool, notify=playingChanged)
    def playing(self):
        return self._playing

    @playing.setter
    def playing(self, value):
        if self._playing == value:
            return
        self._playing = value
        self._clock = None
        if self.frameReady:
            if value:
                self._clock = monotonic() - self._position / 1000
                self._timer.start(0)
            else:
                self._timer.stop()
        self.playingChanged.emit()

    @pyqtProperty(bool, notify=frameReadyChanged)
    def frameReady(self):
        return not self._image.isNull()

    @pyqtProperty(int, notify=positionChanged)
    def position(self):
        return self._position

    @pyqtProperty(int, notify=positionChanged)
    def duration(self):
        return self._duration

    @pyqtSlot()
    def tick(self):
        if self._ended or not self._source.isLocalFile():
            return
        now = monotonic()
        target = self._position if self._clock is None else (now - self._clock) * 1000
        latest = None
        while True:
            if self._pending is None:
                try:
                    self._pending = self._frames.get_nowait()
                except Empty:
                    break
                if self._pending is None:
                    self._ended = True
                    break
            if self._pending[0] > target and self.frameReady:
                break
            latest, self._pending = self._pending, None
            if self._clock is None:
                break
        if latest is not None:
            first = not self.frameReady
            self._position, self._duration, self._image = latest
            if self._clock is None and self._playing:
                self._clock = now - self._position / 1000
            self.update()
            if first:
                self.frameReadyChanged.emit()
            self.positionChanged.emit()
        # Follow the clip's presentation timestamps even when the scene is idle.
        # A paused loop partner only needs its first frame.
        if not self._ended and (self._playing or not self.frameReady):
            delay = 4
            if self._pending is not None and self._clock is not None:
                delay = max(1, round(self._pending[0] - (monotonic() - self._clock) * 1000))
            self._timer.start(delay)

    def updatePaintNode(self, node, data):
        if not self.frameReady:
            return None
        if node is None:
            node = QSGSimpleTextureNode()
        texture = self.window().createTextureFromImage(self._image)
        # The scene graph node releases the previous texture on replacement.
        sip.transferto(texture, None)
        node.setTexture(texture)
        node.setFiltering(QSGTexture.Linear)
        node.setOwnsTexture(True)
        node.setRect(0, 0, self.width(), self.height())
        return node
