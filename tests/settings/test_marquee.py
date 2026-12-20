"""Run with uv run --with pyqt5 python tests/settings/test_marquee.py."""
from pathlib import Path

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQml import QQmlApplicationEngine
from PyQt5.QtQuick import QQuickWindow
from PyQt5.QtTest import QTest


def lines(item):
    if item.property("scrollX") is not None:
        yield item
    for child in item.childItems():
        yield from lines(child)


app = QGuiApplication([])
engine = QQmlApplicationEngine()
warnings = []
engine.warnings.connect(lambda messages: warnings.extend(m.toString() for m in messages))
engine.loadData(b"""
import QtQuick 2.9
import QtQuick.Window 2.2
import "../../app/settings"
Window {
    visible: true; width: 960; height: 540
    SettingsView {
        id: view
        scale: .5; transformOrigin: Item.TopLeft
        opened: true; reveal: 1
        Component.onCompleted: present("study", {title:"Study", rows:[
            {label:"Allow Apps to Request to Track", value:"While Using the App", page:"a"},
            {label:"Name", value:"ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789", page:"b"},
            {label:"Always Show Automatic Recommendations for This Television", value:"Yes"},
            {label:"Short", value:"Off"},
            {label:"A long two-line label that should never scroll on focus", detail:"ID", twoLine:true}
        ]}, 0, 0)
    }
    function select(i) { view.selectRow(i) }
}
""", QUrl.fromLocalFile(str(Path(__file__).resolve().with_suffix(".qml"))))
assert engine.rootObjects(), warnings
window = engine.rootObjects()[0]
assert isinstance(window, QQuickWindow)
QTest.qWait(250)
title, value, name, long_value, long_title, yes, *rest = lines(window.contentItem())
assert 435 <= title.width() <= 442 and 221 <= value.width() <= 225
assert name.width() == name.implicitWidth() and long_value.width() > 500
assert yes.width() == yes.implicitWidth() and long_title.width() > 620
clock = title.property("motion")
assert clock.property("distance") == title.property("travel") > value.property("travel") > 0
assert clock.property("initialDelay") == 2000 and clock.property("repeatDelay") == 3000
assert clock.property("speed") == 45 and title.property("scrollX") == 0
clock.setProperty("offset", 90)
assert title.property("scrollX") == value.property("scrollX") == 90
clock.setProperty("offset", value.property("travel") + 5)
assert value.property("scrollX") == 0 < title.property("scrollX")
for index in [1, 2, 0, 3, 4]:
    window.select(index)
    QTest.qWait(140)
    active = [line for line in lines(window.contentItem()) if line.property("travel")]
    assert len(active) == [2, 1, 1, 0, 0][index]
    assert all(line.property("scrollX") == 0 for line in active)
assert not warnings, warnings
print("PASS: width sharing, synchronized scroll, independent finish, focus reset and opt-out")
