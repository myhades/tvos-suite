"""Run the TV volume monitor against a simulated LG audio service."""
from pathlib import Path
from tempfile import TemporaryDirectory

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QGuiApplication
from PyQt5.QtQml import QQmlApplicationEngine
from PyQt5.QtTest import QTest

app = QGuiApplication([])
with TemporaryDirectory() as directory:
    root = Path(directory)
    (root / "Service.qml").write_text("""import QtQuick 2.9
Item {
    property string appId
    signal response(string payload)
    function call(uri, method, body) {
        if (body === "{}") {
            parent.reads++;
            response('{"returnValue":true,"volume":23}');
        }
    }
}""")
    path = Path(__file__).resolve().parents[2] / "app/platform/webos/VolumeMonitor.qml"
    source = path.read_text().replace("import WebOSServices 1.0", "")
    source = source.replace("id: monitor", "id: monitor; property int reads: 0")
    (root / "Monitor.qml").write_text(source)
    engine = QQmlApplicationEngine()
    engine.load(QUrl.fromLocalFile(str(root / "Monitor.qml")))
    monitor = engine.rootObjects()[0]
    steps, levels = [], []
    monitor.changed.connect(lambda *args: steps.append(args))
    monitor.updateLevel.connect(lambda *args: levels.append(args))

    def report(route, value):
        monitor.report(dict(returnValue=True, soundOutput=route, volume=value))

    report("airplay", 30)
    monitor.press(1)
    assert not steps
    monitor.setProperty("replacing", True)
    monitor.press(1)
    report("airplay", 31)
    QTest.qWait(180)
    assert monitor.property("reads") == 0
    assert steps == [(.30, 1, False, False, False)] and levels[-1][0] == .31
    # CEC levels arrive independently from the master's absolute reports.
    monitor.setProperty("arcLevel", .25)
    monitor.report(dict(returnValue=True, volumeStatus=dict(
        soundOutput="external_arc", externalDeviceControl=True,
        volumeSyncable=False, volume=70)))
    monitor.press(-1)
    monitor.press(-1)
    report("external_arc", 69)
    assert steps[-1] == (.25, -1, True, False, True)
    assert levels[-1][0] == .25
    monitor.setProperty("arcLevel", .23)
    report("external_arc", 69)
    assert len(steps) == 3 and levels[-1][0] == .23
    report("tv_speaker", 9)
    monitor.press(-1)
    monitor.report(dict(returnValue=True, volumeStatus=dict(
        soundOutput="tv_speaker", volume=8, uiDisplay=False)))
    assert steps[-1] == (.09, -1, False, False, False)
    assert levels[-1][0] == .08 and len(steps) == 4
    QTest.qWait(340)
    assert monitor.property("reads") == 0
    def mute(route, value):
        monitor.report(dict(returnValue=True, volumeStatus=dict(soundOutput=route, muteStatus=value)))
    mute("tv_speaker", False)  # first explicit mute status
    mute("external_arc", True) # fresh route, no animation
    assert len(steps) == 4
    mute("external_arc", False)
    mute("external_arc", False)
    report("external_arc", 10)
    mute("external_arc", True)
    mute("external_arc", True)
    assert steps[4:] == [(-1., 0, True, False, False), (.1, 0, True, True, False)]
    monitor.setProperty("replacing", False)
    mute("external_arc", False)
    monitor.setProperty("replacing", True)
    mute("external_arc", False)
    assert len(steps) == 6
    print("PASS: toggle, absolute, CEC subscription, route change, silent step")
