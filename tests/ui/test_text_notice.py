"""Exercise the local notification contract and the actual Qt text layout."""
from collections import deque
from pathlib import Path
import sys
import threading

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQml import QQmlApplicationEngine
from PyQt5.QtQuick import QQuickWindow
from PyQt5.QtTest import QTest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos"))
from companion.bridge import Bridge

# No listeners, device state or real services for this test.
bridge = Bridge.__new__(Bridge)
bridge.lock = threading.Condition()
bridge.replacement = None
bridge.enabled, bridge.pairing, bridge.images = True, None, {}
bridge.events, bridge.state = deque(), {"token": "test"}


def send(**fields):
    return bridge.route(False, "POST", "/v1/notify", fields, "Bearer test")[0]


assert send(content="body") == send(title="  ") == send(title="x", duration=0) == 400
assert send(title="Front Door") == 200
event = bridge.events.pop()[1]
assert (event["content"], event["icon"], event["duration"]) == ("", "", 10)
assert send(title="Front\nDoor", content="Locked\r\nJust now", icon="house.fill") == 200
event = bridge.events.pop()[1]
assert (event["title"], event["content"]) == ("Front Door", "Locked Just now")

app = QGuiApplication([])
engine = QQmlApplicationEngine()
warnings = []
engine.warnings.connect(lambda messages: warnings.extend(m.toString() for m in messages))
engine.loadData(b"""
import QtQuick 2.9
import QtQuick.Window 2.2
import "../../app/notifications"
Window {
    width: 650; height: 480; visible: true
    NotificationHost { id: card }
    function showText(title, body, icon) {
        card.present("companion", body, "", "", "", icon, 10, false, "", title)
    }
    function showSleep() {
        card.cameraHost = {statusShown: true, surface: {statusWidth: 212, statusLayoutWidth: 228}, deviceStatus: {deadline: Date.now()+11500}}
        card.present("sleep", "")
    }
    function closeBanner() { card.dismiss() }
}
""", QUrl.fromLocalFile(str(Path(__file__).with_suffix(".qml"))))
assert engine.rootObjects(), warnings
window = engine.rootObjects()[0]
assert isinstance(window, QQuickWindow)
card = window.contentItem().childItems()[0]


def descendants(obj):
    for child in obj.childItems():
        yield child
        yield from descendants(child)


def check(title, body, icon, expected):
    window.showText(title, body, icon)
    QTest.qWait(400)
    assert card.property("companionSymbol") == expected
    icons = [item for item in descendants(card) if item.property("ready") and item.isVisible()
             and item.property("imageMask") is not None]
    assert len(icons) == 1
    assert (icons[0].property("symbol") or icons[0].property("glyph")) == (expected or "home-tab")
    return [item for item in descendants(card) if item.property("travel")]


assert not check("前门", "", "", "")
assert card.height() == 66
long_title = "门锁状态" * 10
long_body = "前门已上锁，家中的照明和其他设备已经关闭。" * 3
for title, body, scrolling in [(long_title, "已上锁", long_title),
                               ("前门", long_body, long_body),
                               (long_title, long_body, long_body)]:
    moving = check(title, body, "house.fill", "house.fill")
    assert [item.property("text") for item in moving] == [scrolling]
    assert card.width() == 392 and card.height() < 90
assert any(item.isVisible() and item.property("text") == long_title and item.property("truncated")
           for item in descendants(card))
QTest.qWait(2250)
assert moving[0].property("scrollX") > 0
assert not check("Front Door", "Locked", "unknown.symbol", "")
window.closeBanner()
QTest.qWait(400)
window.showSleep()
QTest.qWait(650)
assert card.property("sleep") and card.property("phase") == "holding"
expanded_width = card.width()
assert card.height() == 80 and expanded_width >= 360
banner = next(i for i in descendants(card) if i.property("remainingMs") is not None)
remaining = banner.property("remainingMs")
QTest.qWait(85)
assert 0 < banner.property("remainingMs") < remaining
banner.setProperty("deadline", 0)
banner.setProperty("remainingMs", 10900)
assert 0 < banner.property("digitScale") < 1
banner.setProperty("remainingMs", 11080)
assert banner.property("phase") < 0
banner.setProperty("remainingMs", 10820)
assert 1 < banner.property("digitScale") < 1.1
window.closeBanner()
QTest.qWait(150)
assert card.property("startWidth") == 228
assert 228 <= card.width() < expanded_width and card.property("travel") > 0
QTest.qWait(500)
assert card.property("phase") == "idle"
assert not warnings, warnings
print("PASS: text layout, scroll priority and sleep banner return to status")
