"""Exercise the launcher renderer with a real Qt Quick scene and the shipped artwork."""
from pathlib import Path
import sys
import json
from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QGuiApplication, QImage
from PyQt5.QtQml import QQmlApplicationEngine
from PyQt5.QtQuick import QQuickWindow
from PyQt5.QtTest import QTest

root = Path(__file__).resolve().parents[2]
app = QGuiApplication([])
for path in (root / "assets/ui/home-symbols").rglob("*.png"):
    assert not QImage(str(path)).isNull(), path
profiles = json.loads((root / "app/ui/SymbolVariants.js").read_text().split("var profiles = ")[1])
expected = {f"{name}@{style}.png" for entries in profiles.values() for name, style in entries.items()}
for name in ("homepod.fill", "homepodmini.fill"):
    mask = f"{name}@semibold-mask.png"
    expected.add(mask)
    art = root / "assets/ui/home-symbols"
    assert QImage(str(art / "optical" / mask)).size() == QImage(
        str(art / "hierarchy" / f"{name}@semibold.png")).size()
assert expected == {p.name for p in (root / "assets/ui/home-symbols/optical").glob("*.png")}
engine = QQmlApplicationEngine()
engine.loadData(b"""
import QtQuick 2.9
import QtQuick.Window 2.2
import "../../app/ui"
import "../../app/ui/Symbols.js" as Symbols
Window {
    visible: true; width: 720; height: 240
    function asset(symbol, glyph, profile, weight) {
        return Symbols.resolve(symbol, glyph, "auto", false, weight, profile).path
    }
    Column {
        Repeater {
            model: 2
            Rectangle {
                id: row
                width: 720; height: 120
                color: index ? "#b3b3b3" : "#1d1d1d"
                property color ink: index ? "black" : "white"
                Row {
                    Repeater {
                        model: [
                            {glyph:"tv-speakers"}, {symbol:"tv.fill"},
                            {symbol:"cloud.rain.fill", mode:"mono"},
                            {symbol:"cloud.rain.fill", mode:"hierarchy"},
                            {symbol:"cloud.rain.fill", mode:"color"}, {glyph:"wifi"}
                        ]
                        Item {
                            width: 120; height: 120
                            SymbolIcon {
                                anchors.centerIn: parent
                                width: 84; height: 84
                                symbol: modelData.symbol || ""
                                glyph: modelData.glyph || ""
                                ink: row.ink
                                mode: modelData.mode || "auto"
                            }
                        }
                    }
                }
            }
        }
    }
}
""", QUrl.fromLocalFile(str(Path(__file__).resolve().with_suffix(".qml"))))
window = engine.rootObjects()[0]
assert isinstance(window, QQuickWindow)
assert window.asset("", "tv-speakers", "", "semibold").endswith("hierarchy/tv.and.hifispeaker.fill@semibold.png")
assert window.asset("", "tv-speakers", "outputs", "").endswith("optical/tv.and.hifispeaker.fill@medium@large.png")
assert window.asset("", "camera-grid", "camera", "").endswith("optical/rectangle.grid.2x2.fill@semibold@large.png")
assert window.asset("web.camera.fill", "", "cameraBadge", "").endswith("optical/web.camera@semibold@small.png")
assert window.asset("web.camera.fill", "", "camera", "").endswith("optical/web.camera@semibold@medium.png")
assert window.asset("checkmark", "", "settings", "") != window.asset("checkmark", "", "controls", "")
QTest.qWait(450)
image = window.grabWindow().scaled(720, 240)
if len(sys.argv) > 1:
    assert image.save(sys.argv[1])
for y in (0, 120):
    for index in range(6):
        tile = image.copy(120 * index, y, 120, 120)
        colors = [tile.pixelColor(x, z).getRgb()[:3] for x in range(120) for z in range(120)]
        chroma = sum(max(c) - min(c) > 30 for c in colors)
        if index >= 4:
            assert chroma > 100
            if index == 4:
                assert colors.count((255, 255, 255)) > 100
        else:
            assert chroma == 0
            bg, fg = (179, 0) if y else (29, 255)
            coverage = [round((c[0] - bg) * 255 / (fg - bg)) for c in colors]
            assert coverage.count(255) > 100
            mid = sum(60 <= a <= 68 or 124 <= a <= 132 for a in coverage)
            assert mid < 90 if index == 2 else mid > 120, (index, mid)
print("PASS: mono, hierarchical, multicolor, automatic and template tint on both backgrounds")
