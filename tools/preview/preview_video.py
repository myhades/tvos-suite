"""Qt 5 desktop wheels omit the QtMultimediaQuick DLL. Bridge the installed Qt media backend to Quick."""
from PyQt5.QtCore import QRectF, QUrl, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt5.QtGui import QImage
from PyQt5.QtMultimedia import QAbstractVideoBuffer, QAbstractVideoSurface, QMediaContent, QMediaPlayer, QVideoFrame
from PyQt5.QtQuick import QQuickPaintedItem


class Surface(QAbstractVideoSurface):
    frame = pyqtSignal(QImage)

    def supportedPixelFormats(self, handle=QAbstractVideoBuffer.NoHandle):
        if handle != QAbstractVideoBuffer.NoHandle:
            return []
        return [QVideoFrame.Format_RGB32, QVideoFrame.Format_ARGB32, QVideoFrame.Format_RGB24]

    def present(self, frame):
        frame = QVideoFrame(frame)
        if not frame.map(QAbstractVideoBuffer.ReadOnly):
            return False
        try:
            image = QImage(frame.bits(), frame.width(), frame.height(), frame.bytesPerLine(),
                           QVideoFrame.imageFormatFromPixelFormat(frame.pixelFormat()))
            self.frame.emit(image.copy())
        finally:
            frame.unmap()
        return True


class AerialVideo(QQuickPaintedItem):
    sourceChanged = pyqtSignal()
    frameAvailableChanged = pyqtSignal()
    frameAspectChanged = pyqtSignal()
    mutedChanged = pyqtSignal()
    ended = pyqtSignal()
    failed = pyqtSignal(str)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._source = QUrl()
        self.image = QImage()
        self.surface = Surface(self)
        self.surface.frame.connect(self.show_frame)
        self.player = QMediaPlayer(self, QMediaPlayer.VideoSurface)
        self.player.setMuted(True)
        self.player.setVideoOutput(self.surface)
        self.player.mediaStatusChanged.connect(self.status)
        self.player.stateChanged.connect(lambda _: self.frameAvailableChanged.emit())
        self.player.error.connect(lambda _: self.failed.emit(self.player.errorString()))

    @pyqtProperty(bool, notify=mutedChanged)
    def muted(self):
        return self.player.isMuted()

    @muted.setter
    def muted(self, value):
        if self.player.isMuted() != value:
            self.player.setMuted(value)
            self.mutedChanged.emit()

    def status(self, status):
        if status == QMediaPlayer.EndOfMedia:
            self.ended.emit()

    @pyqtSlot()
    def replay(self):
        self.player.setPosition(0)
        self.player.play()

    @pyqtProperty(QUrl, notify=sourceChanged)
    def source(self):
        return self._source

    @source.setter
    def source(self, url):
        if url == self._source:
            return
        self._source = url
        if not self.image.isNull():
            self.image = QImage()
            self.frameAvailableChanged.emit()
            self.update()
        self.player.setMedia(QMediaContent(url))
        if not url.isEmpty():
            self.player.play()
        self.sourceChanged.emit()

    @pyqtProperty(bool, notify=frameAvailableChanged)
    def hasFrame(self):
        return not self.image.isNull() and self.player.state() == QMediaPlayer.PlayingState

    @pyqtProperty(float, notify=frameAspectChanged)
    def frameAspect(self):
        return self.image.width() / self.image.height() if self.image.height() else 0.0

    def show_frame(self, image):
        first = self.image.isNull()
        size_changed = self.image.size() != image.size()
        self.image = image
        if size_changed:
            self.frameAspectChanged.emit()
        if first:
            self.frameAvailableChanged.emit()
        self.update()

    def paint(self, painter):
        if not self.image.isNull():
            painter.drawImage(QRectF(0, 0, self.width(), self.height()), self.image, QRectF(self.image.rect()))
