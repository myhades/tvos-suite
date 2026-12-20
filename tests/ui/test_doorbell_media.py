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

    def test_expand_snapshot_before_first_live_frame(self):
        with TemporaryDirectory() as directory:
            ui = (Path(__file__).resolve().parents[2] / "app/notifications").as_uri()
            still = Path(directory) / "still.jpg"
            still.write_bytes(bytes(jpeg("red")))
            wrapper = Path(directory) / "Snapshot.qml"
            wrapper.write_text(f"""import QtQuick 2.9
import "{ui}" as UI
Item {{
    width: 800; height: 450
    UI.NotificationHost {{ id: card; x:305; y:50 }}
    function ring() {{ card.present("doorbell","Test","{still.as_uri()}","","abc","",10,true); }}
    function home() {{ card.toggleCamera(); }}
}}""", encoding="utf-8")
            view = QQuickView()
            view.setSource(QUrl.fromLocalFile(str(wrapper)))
            self.assertEqual(view.status(), view.Ready)
            view.show()
            try:
                # Wait for the native surface before the first grabWindow on Windows.
                self.assertTrue(QTest.qWaitForWindowExposed(view))
                root = view.rootObject()
                root.ring()
                self.until(lambda: view.grabWindow().pixelColor(500, 140).red() > 225)
                root.home()
                QTest.qWait(900)
                frame = view.grabWindow()
                for y in (50, 180, 300):
                    self.assertGreater(frame.pixelColor(120, y).red(), 225)
                root.home()
                QTest.qWait(750)
                self.assertGreater(view.grabWindow().pixelColor(500, 140).red(), 225)
            finally:
                view.close()

    def test_expand_keeps_stream_and_returns_after_expiry(self):
        server = QWebSocketServer("notice-test", QWebSocketServer.NonSecureMode)
        self.assertTrue(server.listen(QHostAddress.LocalHost, 0))
        sockets = []
        server.newConnection.connect(lambda: sockets.append(server.nextPendingConnection()))
        with TemporaryDirectory() as directory:
            ui = (Path(__file__).resolve().parents[2] / "app/notifications").as_uri()
            wrapper = Path(directory) / "Notice.qml"
            wrapper.write_text(f"""import QtQuick 2.9
import "{ui}" as UI
Item {{
    width: 800; height: 450
    UI.NotificationHost {{ id: card; x:305; y:50 }}
    readonly property bool full: card.expanded
    readonly property bool showing: card.showing
    function ring() {{
        card.present("doorbell","Test","",{{url:"ws://127.0.0.1:{server.serverPort()}/live",
                     transport:"jpeg-websocket"}},"abc","",2,true);
    }}
    function home() {{ card.toggleCamera(); }}
    function back() {{ card.dismiss(); }}
}}""", encoding="utf-8")
            view = QQuickView()
            view.setSource(QUrl.fromLocalFile(str(wrapper)))
            self.assertEqual(view.status(), view.Ready)
            view.show()
            try:
                root = view.rootObject()
                root.ring()
                self.until(lambda: sockets)
                sockets[0].sendBinaryMessage(jpeg("lime"))
                self.until(lambda: view.grabWindow().pixelColor(500, 140).green() > 225)
                root.home()
                QTest.qWait(2100)
                self.assertTrue(root.property("full") and root.property("showing"))
                sockets[0].sendBinaryMessage(jpeg("blue"))
                self.until(lambda: view.grabWindow().pixelColor(120, 140).blue() > 225)
                root.back()
                self.until(lambda: not root.property("full"))
                QTest.qWait(300)
                self.assertTrue(root.property("showing"))
                self.assertGreater(view.grabWindow().pixelColor(500, 140).blue(), 225)
                self.assertEqual(len(sockets), 1)
                root.back()
                self.until(lambda: not root.property("showing"))
            finally:
                view.close()
                for socket in sockets:
                    socket.close()
                server.close()

    def test_preloaded_thumbnail_preserves_horizontal_detail(self):
        with TemporaryDirectory() as directory:
            path = Path(directory)
            image = QImage(160, 90, QImage.Format_RGB32)
            image.fill(QColor("red"))
            for x in range(80, 160):
                for y in range(90):
                    image.setPixelColor(x, y, QColor("blue"))
            self.assertTrue(image.save(str(path / "still.png")))
            ui = (Path(__file__).resolve().parents[2] / "app/notifications").as_uri()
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
        view.setSource(QUrl.fromLocalFile(str(Path(__file__).resolve().parents[2] / "app/notifications/DoorbellNotice.qml")))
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
