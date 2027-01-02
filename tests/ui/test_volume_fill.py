"""Check the real QML level animation against normalized tvOS fill measurements."""
from pathlib import Path
from PyQt5.QtCore import QObject, QUrl
from PyQt5.QtTest import QTest
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQuick import QQuickItem
from PyQt5.QtQml import QQmlApplicationEngine

app = QGuiApplication([])
engine = QQmlApplicationEngine()
root = Path(__file__).resolve().parents[2]
engine.load(QUrl.fromLocalFile(str(root / "app/audio/VolumeIndicator.qml")))
hud = engine.rootObjects()[0]
assert isinstance(hud, QQuickItem)
clock = next(c for c in hud.findChildren(QObject) if c.property("coefficient") is not None)


def at(ms):
    clock.setProperty("elapsed", ms)
    return hud.property("displayedLevel")


hud.step(.4, 1, False, False, False)
assert at(0) == .4
hud.step(.6, 1, False, False, False)
assert .4 < at(100) < .6
hud.confirmLevel(.6, False)
assert clock.property("elapsed") == 100
speed = clock.property("velocity")
position = at(100)
hud.confirmLevel(.7, False)
assert abs(at(0) - position) < 1e-6
assert abs(clock.property("velocity") - speed) < 1e-6
position = at(75)
hud.confirmLevel(.3, False)
assert abs(at(0) - position) < 1e-6
assert abs(clock.property("velocity")) < 1e-6
assert .3 < at(100) < position
assert .3 <= at(400) < .31
hud.step(.2, 1, True, False, True)
assert hud.property("displayedLevel") == .2 and not clock.property("running")
hud.step(.2, 1, True, False, True)
assert hud.property("displayedLevel") == .2 and not clock.property("running")
hud.confirmLevel(.4, False)
assert abs(at(100) - .305) < .005

# A small confirmed step should be visible in the first two frames, even
# after the HUD has finished contracting. Its outer height remains stable.
for timer in hud.findChildren(QObject):
    if timer.property("duration") == 500:
        timer.setProperty("elapsed", 500)
clock.finished.emit()
for origin, delta in ((.40, .02), (.42, -.02), (.40, .01), (.41, -.01)):
    hud.step(origin + delta, 1 if delta > 0 else -1, True, False, False)
    samples = [(at(t) - origin) / delta for t in (0, 33, 67, 100, 167, 300, 500)]
    assert abs(samples[0]) < .001 and samples[-1] > .999
    assert samples == sorted(samples) and max(samples) <= 1.00001
    assert hud.property("barScale") == 1
    clock.finished.emit()
hud.confirmLevel(.42, False)
mid = at(33)
hud.confirmLevel(.40, False)
assert abs(at(0) - mid) < 1e-6 and .40 < at(33) < mid
print("PASS: initial level, rise, repeats, reversal, fall, CEC and small-step visibility")

# A repeated key stretches only the pressed end. Late reports must not
# create another pulse, and reversing direction immediately releases it.
limit = next(c for c in hud.findChildren(QObject) if c.property("stretch") is not None)
bar = hud.childItems()[0]
hud.setHeight(1080)
for level, direction in ((1, 1), (0, -1)):
    hud.step(level, direction, False, False, False)
    assert not limit.property("running")
    top, bottom, width = bar.y(), bar.y() + bar.height(), bar.width()
    hud.step(level, direction, False, False, False)
    limit.setProperty("elapsed", 90)
    assert abs(bar.height() / (bottom - top) - 1.04) < .001
    assert abs(bar.width() / width - .9) < .001
    assert abs(bar.y() + bar.height() - bottom if direction > 0 else bar.y() - top) < .001
    limit.setProperty("elapsed", 217)
    hud.confirmLevel(level, False)
    assert limit.property("elapsed") == 217
    height = bar.height()
    hud.step(level, direction, False, False, False)
    assert abs(bar.height() - height) < .001
    hud.step(level - .02 * direction, -direction, False, False, False)
    assert not limit.property("running")
    hud.step(level, direction, True, False, True)
    hud.step(level, direction, True, False, True)
    assert not limit.property("running")
print("PASS: limit stretch, repeat, reversal and pending CEC")

# A confirmed mute edge should expand a compact HUD without creating a CEC sweep.
QTest.qWait(550)
assert hud.property("narrow") == 1
hud.step(.4, 0, True, True, False)
assert hud.property("muted") and hud.property("shown")
QTest.qWait(550)
assert hud.property("narrow") == 0 and hud.property("displayedLevel") == 0
hud.step(.4, 0, True, False, False)
assert not hud.property("muted") and not hud.property("compact")
assert 0 < at(100) < .4 and not hud.property("pendingShade")
print("PASS: mute and unmute reveal the glyph and restore the level")

for silent in (True, False):
    hud.dismiss()
    QTest.qWait(550)
    assert not hud.property("drawing")
    hud.step(.36, 0, True, silent, False)
    start, mid, end = at(0), at(100), at(500)
    assert (start > mid > end) if silent else (start < mid < end)
    assert hud.property("shown") and hud.property("muted") == silent
print("PASS: standalone mute and unmute animate from the previous fill")
