"""Exercise the actual Qt notification shader/decoder with a loopback JPEG WebSocket peer."""
import json
import unittest
from tempfile import TemporaryDirectory
from pathlib import Path
from time import monotonic

from PyQt5.QtCore import QBuffer, QByteArray, QIODevice, QUrl
from PyQt5.QtGui import QColor, QGuiApplication, QImage
from PyQt5.QtNetwork import QHostAddress
from PyQt5.QtQuick import QQuickView
from PyQt5.QtTest import QTest
from PyQt5.QtWebSockets import QWebSocketServer


def jpeg(color):
    image = QImage(120, 68, QImage.Format_RGB32)
    image.fill(QColor(color))
    result = QByteArray()
    buffer = QBuffer(result)
    buffer.open(QIODevice.WriteOnly)
    assert image.save(buffer, "JPEG")
    return result


class DoorbellMediaTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.gui = QGuiApplication.instance() or QGuiApplication([])

    def until(self, predicate):
        deadline = monotonic() + 4
        while not predicate() and monotonic() < deadline:
            QTest.qWait(15)
        self.assertTrue(predicate())

    def test_preloaded_thumbnail_preserves_horizontal_detail(self):
        with TemporaryDirectory() as directory:
            path = Path(directory)
            image = QImage(160, 90, QImage.Format_RGB32)
            image.fill(QColor("red"))
            for x in range(80, 160):
                for y in range(90):
                    image.setPixelColor(x, y, QColor("blue"))
            self.assertTrue(image.save(str(path / "still.png")))
            ui = (Path(__file__).resolve().parents[2] / "app/ui").as_uri()
            wrapper = path / "Card.qml"
            wrapper.write_text(f'''import QtQuick 2.9
import "{ui}" as UI
UI.DoorbellNotice {{
    width: 444; height: 322
    preparedThumbnail: Image {{ visible: false; sourceSize.width: 640; source: "still.png" }}
}}''', encoding="utf-8")
            view = QQuickView()
            view.setSource(QUrl.fromLocalFile(str(wrapper)))
            self.assertEqual(view.status(), view.Ready)
            view.resize(444, 322)
            view.show()
            self.assertTrue(QTest.qWaitForWindowExposed(view))
            QTest.qWait(100)
            try:
                self.until(lambda: view.rootObject().property("thumbnailReady"))
                self.until(lambda: view.grabWindow().pixelColor(95, 100).red() > 225
                           and view.grabWindow().pixelColor(350, 100).blue() > 225)
            finally:
                view.close()

    def test_still_then_real_frame_and_disconnect(self):
        server = QWebSocketServer("doorbell-test", QWebSocketServer.NonSecureMode)
        self.assertTrue(server.listen(QHostAddress.LocalHost, 0))
        sockets, requests = [], []

        def connected():
            socket = server.nextPendingConnection()
            sockets.append(socket)
            socket.textMessageReceived.connect(lambda message: requests.append(json.loads(message)))

        server.newConnection.connect(connected)
        view = QQuickView()
        view.setSource(QUrl.fromLocalFile(str(Path(__file__).resolve().parents[2] / "app/ui/DoorbellNotice.qml")))
        self.assertEqual(view.status(), view.Ready)
        card = view.rootObject()
        card.setWidth(444)
        card.setHeight(322)
        view.resize(444, 322)
        view.show()
        thumbnail = "data:image/jpeg;base64," + bytes(jpeg("red").toBase64()).decode()
        card.setProperty("camera", QUrl(thumbnail))
        card.setProperty("stream", {"url": f"ws://127.0.0.1:{server.serverPort()}/live",
                                    "transport": "jpeg-websocket", "subscribe": '{"mode":"preview"}'})
        try:
            self.until(lambda: requests and card.property("thumbnailReady"))
            self.assertEqual(requests, [{"mode": "preview"}])
            def channel(name):
                image = view.grabWindow()
                color = image.pixelColor(image.width() // 2, image.height() // 3)
                return getattr(color, name)()
            self.until(lambda: channel("red") > 225)
            self.assertFalse(card.property("liveReady"))
            sockets[0].sendBinaryMessage(QByteArray(b"not a JPEG"))
            QTest.qWait(60)
            self.assertFalse(card.property("liveReady"))
            sockets[0].sendBinaryMessage(jpeg("lime"))
            self.until(lambda: card.property("liveReady") and channel("green") > 225)
            sockets[0].close()
            self.until(lambda: not card.property("liveReady") and channel("red") > 225)
            card.setProperty("stream", QUrl())
            QTest.qWait(30)
            self.assertFalse(card.property("liveReady"))
            # Backends that can report a decoded native frame use an offscreen texture.
            with TemporaryDirectory() as directory:
                player = Path(directory) / "Frame.qml"
                player.write_text("""import QtQuick 2.9
Rectangle {
    property url source
    readonly property bool presentedFrame: source.toString() !== ""
    readonly property real frameAspect: 16 / 9
    color: "blue"
}""", encoding="utf-8")
                card.setProperty("playerComponent", QUrl.fromLocalFile(str(player)))
                card.setProperty("stream", QUrl("camera:test"))
                self.until(lambda: card.property("liveReady") and channel("blue") > 225)
                card.setProperty("stream", QUrl())
                self.until(lambda: not card.property("liveReady"))
        finally:
            view.close()
            server.close()


if __name__ == "__main__":
    unittest.main()
