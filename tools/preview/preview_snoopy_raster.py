"""Qt painter for the live Snoopy scene graph in desktop preview."""
from PyQt5.QtCore import QRect
from PyQt5.QtGui import QColor, QImage, QPainter


def qt_image(pixels, opaque=False):
    h, w, _ = pixels.shape
    return QImage(pixels.data, w, h, pixels.strides[0], QImage.Format_RGBX8888 if opaque else QImage.Format_RGBA8888)


def backdrop(base, width, height, palette):
    canvas = QImage(width, height, QImage.Format_RGB32)
    def color(rgba):
        red, green, blue, alpha = rgba
        return QColor.fromRgbF(red/255, green/255, blue/255, alpha)

    canvas.fill(color(palette.background))
    painter = QPainter(canvas)
    try:
        painter.setRenderHint(QPainter.SmoothPixmapTransform)
        if palette.overlay:
            painter.fillRect(canvas.rect(), color(palette.overlay))
        painter.setOpacity(.1)
        painter.drawImage(canvas.rect(), QImage(str(base/"halftone.png")))
    finally:
        painter.end()
    return canvas


def draw(painter, rect, pixels, opaque=False):
    painter.setRenderHint(QPainter.SmoothPixmapTransform)
    painter.drawImage(QRect(*rect), qt_image(pixels, opaque))


def background(painter, image):
    painter.drawImage(0, 0, image)


def yard(image, centerpiece):
    result = image.copy()
    if centerpiece is not None:
        rect, pixels = centerpiece
        painter = QPainter(result)
        draw(painter, rect, pixels)
        painter.end()
    return result


def blend(first, second, alpha):
    painter = QPainter(first)
    painter.setOpacity(alpha)
    background(painter, second)
    painter.end()
    return first
