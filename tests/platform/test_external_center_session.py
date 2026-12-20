"""Exercise the QML lifecycle with the same PyQt5 used by the desktop preview."""
from pathlib import Path
import unittest

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQml import QQmlComponent, QQmlEngine


class CenterSessionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.gui = QGuiApplication.instance() or QGuiApplication([])
        cls.engine = QQmlEngine()
        path = Path(__file__).resolve().parents[2] / "app/shell/ExternalCenterSession.qml"
        cls.component = QQmlComponent(cls.engine, QUrl.fromLocalFile(str(path)))

    def setUp(self):
        self.session = self.component.create()
        self.assertIsNotNone(self.session, self.component.errorString())
        self.events = []
        for name in ("mount", "prepare", "reveal", "discard"):
            getattr(self.session, name).connect(lambda name=name: self.events.append(name))

    def test_frame_arriving_during_mount(self):
        self.session.mount.connect(self.session.frameReady)
        self.session.present(False)
        self.session.frameReady()
        self.session.present(False)
        self.assertEqual(self.events, ["mount", "prepare", "reveal"])

    def test_cancel_then_open_with_cached_frame(self):
        self.session.present(False)
        self.assertTrue(self.session.property("waitingForFrame"))
        self.session.close()
        self.session.frameReady()
        self.assertFalse(self.session.property("active"))
        self.session.present(True)
        self.assertFalse(self.session.property("waitingForFrame"))
        self.session.close()
        self.assertEqual(self.events, ["mount", "prepare", "discard", "mount", "prepare", "reveal"])

    def test_wait_for_first_frame(self):
        self.session.present(False)
        self.assertEqual(self.events, ["mount", "prepare"])
        self.session.frameReady()
        self.session.frameReady()
        self.assertEqual(self.events, ["mount", "prepare", "reveal"])


if __name__ == "__main__":
    unittest.main()
