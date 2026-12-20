"""Desktop decoder for the local 4K high-frame-rate Himalayan Peaks asset."""
from queue import Empty, Full, Queue
from threading import Event, Thread
from time import monotonic

import av
from PyQt5.QtCore import QRectF, Qt, QTimer, QUrl, pyqtProperty, pyqtSignal
from PyQt5.QtGui import QImage
from PyQt5.QtQuick import QQuickPaintedItem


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
            # ann0120 FRC is length-prefixed HEVC at 239.76 Hz. Decode the two
            # base temporal layers at 29.97 Hz, retaining the original timestamps.
            frc = (video.codec_context.name == "hevc" and video.average_rate > 230
                   and video.codec_context.extradata[21] & 3 == 3)
            for packet in container.demux(video):
                if stop.is_set():
                    return
                if frc and packet.size > 5 and (memoryview(packet)[5] & 7) > 2:
                    continue
                for frame in packet.decode():
                    if stop.is_set():
                        return
                    pixels = frame.reformat(width=1920, height=1080, format="bgra",
                                            interpolation="FAST_BILINEAR").to_ndarray()
                    image = QImage(pixels.data, 1920, 1080, pixels.strides[0], QImage.Format_RGB32)
                    send((round(frame.time * 1000), duration, image))
    except Exception as exc:
        print("Setup background:", exc, flush=True)
    finally:
        send(None)


class SetupVideo(QQuickPaintedItem):
    positionChanged = pyqtSignal()
    frameReadyChanged = pyqtSignal()
    playingChanged = pyqtSignal()
    sourceChanged = pyqtSignal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._source = QUrl()
        self._playing = False
        self._position = self._duration = 0
        self._image = QImage()
        self._clock = None
        self._pending = None
        self._timer = QTimer(self)
        self._timer.setTimerType(Qt.PreciseTimer)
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
        self._timer.start(8)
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
        if not value and self.frameReady:
            self._timer.stop()
        elif value and self._source.isLocalFile():
            self._timer.start(8)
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

    def tick(self):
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
                    self._timer.stop()
                    break
            if self._pending[0] > target and self.frameReady:
                break
            latest, self._pending = self._pending, None
            if self._clock is None:
                break
        if latest is None:
            if self._playing and self.frameReady and self._clock is None:
                self._clock = now - self._position / 1000
            return
        first = not self.frameReady
        self._position, self._duration, self._image = latest
        if self._clock is None and self._playing:
            self._clock = now - self._position / 1000
        if not self._playing:
            self._timer.stop()
        self.update()
        if first:
            self.frameReadyChanged.emit()
        self.positionChanged.emit()

    def paint(self, painter):
        if self.frameReady:
            painter.drawImage(QRectF(0, 0, self.width(), self.height()), self._image, QRectF(self._image.rect()))
