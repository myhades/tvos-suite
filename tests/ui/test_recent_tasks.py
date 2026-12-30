"""Exercise the actual switcher with remote keys and the Qt animation clock."""
from pathlib import Path
from PyQt5.QtCore import QUrl, Qt
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQml import QQmlApplicationEngine
from PyQt5.QtQuick import QQuickItem
from PyQt5.QtTest import QTest

app = QGuiApplication([])
engine = QQmlApplicationEngine()
root = Path(__file__).resolve().parents[2]
engine.load(QUrl.fromLocalFile(str(root / "app/shell/RecentTasks.qml")))
view = engine.rootObjects()[0]
assert isinstance(view, QQuickItem)
view.setProperty("homeId", "home")
view.setProperty("ground", ["#202020", "#333333"])
removed = []
view.dismissRequested.connect(lambda row: removed.append(row.toVariant()["id"]))
rows = [dict(id=name, name=name) for name in ("home", "new", "middle", "old")]
view.present(rows, "middle")
QTest.qWait(520)
view.key(Qt.Key_Up, False, False, False)
view.key(Qt.Key_Up, False, False, False)
QTest.qWait(610)
assert removed == ["middle"] and view.property("selected") == 2
view.key(Qt.Key_Up, False, False, True)
assert removed == ["middle"]
view.key(Qt.Key_Up, False, False, False)
QTest.qWait(610)
assert removed == ["middle", "old"] and view.property("selected") == 1
view.key(Qt.Key_Up, False, False, False)
QTest.qWait(610)
view.key(Qt.Key_Up, False, False, False)
assert removed == ["middle", "old", "new"] and view.property("selected") == 0
view.present(rows, "home")
QTest.qWait(520)
view.key(Qt.Key_Left, False, False, False)
view.key(Qt.Key_Up, False, False, False)
QTest.qWait(1300)
assert removed[-1] == "new" and len(removed) == 4
# Interrupt either direction, including the last card where the entire
# stack moves back one slot. Check the actual delegates at the handoff.
for start, key, expected, next_index in [
    ("middle", Qt.Key_Right, "new", 1),
    ("home", Qt.Key_Left, "new", 1),
    ("middle", Qt.Key_Left, "old", 2),
]:
    view.present(rows, start)
    QTest.qWait(510)
    view.key(key, False, False, False)
    QTest.qWait(250)
    cards = [c for c in view.childItems() if c.property("slot") is not None]
    assert len(cards) == len(rows)
    def geometry():
        return [(c.x(), c.y(), c.width()) for c in cards]
    before = geometry()
    position = view.property("position")
    assert .06 < abs(position - view.property("selected")) < .5
    view.key(Qt.Key_Up, False, False, False)
    assert removed[-1] == expected and view.property("removing") >= 0
    assert geometry() == before
    target = next(c for c in cards if c.property("lifting"))
    QTest.qWait(90)
    assert target.y() < 0 and view.property("position") != position
    QTest.qWait(510)
    assert view.property("selected") == next_index and not target.isVisible()
    QTest.qWait(240)
    assert view.property("position") == next_index
print("PASS: middle, oldest, Home, repeat, queued Up and uninterrupted slide-to-lift")
