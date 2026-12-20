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


assert send(content="body") == send(title="  ") == send(title="x", multiline="false") == 400
assert send(title="Front Door") == 200
event = bridge.events.pop()[1]
assert (event["content"], event["multiline"], event["icon"], event["duration"]) == ("", False, "", 10)
assert send(title="Front Door", content="Locked", icon="house.fill", multiline=True) == 200
assert bridge.events.pop()[1]["multiline"] is True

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
    function showText(title, body, icon, wrap) {
        card.present("companion", body, "", "", "", icon, 10, false, "", title, wrap)
    }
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


def check(title, body, icon, wrap, expected):
    window.showText(title, body, icon, wrap)
    QTest.qWait(400)
    assert card.property("companionSymbol") == expected
    icons = [item for item in descendants(card) if item.property("ready") and item.isVisible()
             and item.property("imageMask") is not None]
    assert len(icons) == 1
    assert (icons[0].property("symbol") or icons[0].property("glyph")) == (expected or "home-tab")
    return [item for item in descendants(card) if item.property("travel")]


check("前门", "", "", False, "")
assert card.height() == 66
long_body = "前门已上锁，家中的照明和其他设备已经关闭。" * 3
moving = check("前门", long_body, "house.fill", False, "house.fill")
assert len(moving) == 1 and moving[0].property("text") == long_body
assert card.height() < 90
QTest.qWait(2000)
assert moving[0].property("scrollX") > 0
moving = check("门锁状态" * 10, long_body, "magnifyingglass", True, "magnifyingglass")
assert len(moving) == 1 and moving[0].property("text").startswith("门锁")
assert card.height() > 90
check("Front Door", "Locked", "unknown.symbol", False, "")
assert not warnings, warnings
print("PASS: title, defaults, icon resolution, text scrolling and wrapping")
