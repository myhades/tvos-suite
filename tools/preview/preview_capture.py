"""Capture the current 1080p QML scene from a running --live-capture preview."""
from pathlib import Path
import sys
import uuid

from PyQt5.QtCore import QBuffer, QCoreApplication, QElapsedTimer, QIODevice, QSize
from PyQt5.QtNetwork import QLocalServer, QLocalSocket
from PyQt5.QtQuick import QQuickItem

from preview_paths import CACHE, SCRATCH

ADDRESS = CACHE / "capture-address"
TIMEOUT_MS = 15000


def serve(window):
    server = QLocalServer(window)
    server.setSocketOptions(QLocalServer.UserAccessOption)
    name = "tvos-suite-preview-" + uuid.uuid4().hex
    if not server.listen(name):
        raise RuntimeError(server.errorString())
    address_tmp = ADDRESS.with_name(name)
    address_tmp.write_text(name, encoding="ascii")
    address_tmp.replace(ADDRESS)
    # Keep the Qt grab result alive until its asynchronous rendering completes.
    pending = {}

    def accept():
        while server.hasPendingConnections():
            client = server.nextPendingConnection()
            client.disconnected.connect(client.deleteLater)
            home = window.property("home")
            if hasattr(home, "toQObject"):
                home = home.toQObject()
            grab = home.grabToImage(QSize(1920, 1080)) if isinstance(home, QQuickItem) else None
            if not grab:
                client.disconnectFromServer()
                continue
            pending[client] = grab

            def send(client=client, grab=grab):
                if client in pending and client.state() == QLocalSocket.ConnectedState:
                    buffer = QBuffer()
                    buffer.open(QIODevice.WriteOnly)
                    if grab.image().save(buffer, "PNG"):
                        client.write(buffer.data())
                    client.disconnectFromServer()
                pending.pop(client, None)

            client.disconnected.connect(lambda client=client: pending.pop(client, None))
            grab.ready.connect(send)
            window.requestUpdate()

    server.newConnection.connect(accept)
    return server


def capture(path):
    if not ADDRESS.exists():
        raise SystemExit("Start the local preview in review mode first.")
    client = QLocalSocket()
    client.connectToServer(ADDRESS.read_text(encoding="ascii").strip())
    if not client.waitForConnected(1500):
        raise SystemExit("Live preview unavailable. Start review mode in this checkout.")
    timer = QElapsedTimer()
    timer.start()
    data = bytearray()
    while client.state() == QLocalSocket.ConnectedState:
        remaining = TIMEOUT_MS - timer.elapsed()
        if remaining <= 0:
            raise SystemExit("Capture timed out. Keep the preview window visible and retry.")
        client.waitForReadyRead(remaining)
        data.extend(client.readAll())
    data.extend(client.readAll())
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB\x60\x82"):
        raise SystemExit("Preview did not return a complete PNG. Keep its window visible and retry.")
    path.write_bytes(data)


if __name__ == "__main__":
    if len(sys.argv) > 2:
        raise SystemExit("Usage: preview_capture.py [output.png]")
    target = Path(sys.argv[1]) if len(sys.argv) == 2 else SCRATCH / "capture.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    app = QCoreApplication(sys.argv)
    capture(target)
    print(target)
