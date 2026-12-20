"""Check the real QML level animation against normalized tvOS fill measurements."""
from pathlib import Path
from PyQt5.QtCore import QObject, QUrl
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
assert abs(at(100) - .505) < .005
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
assert abs((position - at(100)) / (position - .3) - .465) < .01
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
    assert abs(samples[0]) < .001 and .31 < samples[1] < .45, samples
    assert .72 < samples[3] < .83 and samples[-1] > .999, samples
    assert samples == sorted(samples) and max(samples) <= 1.00001
    assert hud.property("barScale") == 1
    clock.finished.emit()
hud.confirmLevel(.42, False)
mid = at(33)
hud.confirmLevel(.40, False)
assert abs(at(0) - mid) < 1e-6 and .40 < at(33) < mid
print("PASS: initial level, rise, repeats, reversal, fall, CEC and small-step visibility")
