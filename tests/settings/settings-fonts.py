"""Check the shared QML font selection and the glyphs Qt actually lays out."""
from pathlib import Path
import argparse
import re

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QFont, QGuiApplication, QTextLayout
from PyQt5.QtQml import QQmlComponent, QQmlEngine, QJSEngine

ROOT = Path(__file__).resolve().parents[2]
CJK = re.compile(r"[\u3000-\u303f\u3400-\u9fff\uf900-\ufaff\uff00-\uffef]")
WEIGHTS = {QFont.Normal: 400, QFont.Medium: 500, QFont.DemiBold: 600, QFont.Bold: 700}


def read_table(filename, expression):
    source = (ROOT / "app" / filename).read_text(encoding="utf-8")
    engine = QJSEngine()
    result = engine.evaluate(source.replace(".pragma library", "") + "\n" + expression)
    if result.isError():
        raise ValueError(f"{filename}: {result.toString()}")
    return result.toVariant()


def check(directory):
    app_dir = directory.resolve().parents[1] / "app"
    for path in app_dir.rglob("*.qml"):
        if path in (app_dir / "ui/UiText.qml", app_dir / "ui/UiTextInput.qml"):
            continue
        if re.search(r"^\s*(?:Text|TextInput)\s*\{", path.read_text(encoding="utf-8"), re.MULTILINE):
            raise ValueError(f"{path.name}: use UiText or UiTextInput to inherit the launcher font")
    engine = QQmlEngine()
    component = QQmlComponent(engine)
    # Import exactly the Style singleton paired with the runtime font directory.
    component.setData(b'''
        import QtQuick 2.9
        import "ui"
        UiText {
            property string language: "en"
            onLanguageChanged: Ui.language = language
            font.pixelSize: 38
        }
    ''', QUrl.fromLocalFile(str(app_dir / "font-probe.qml")))
    sample = component.create()
    if sample is None:
        raise ValueError(component.errorString())
    messages, genres, taiwan = read_table("data/Messages.js", "[entries, filmGenres, taiwan]")
    countries = read_table("data/Regions.js", "countries")
    language_labels = (ROOT / "app/ui/Ui.qml").read_text(encoding="utf-8")
    for region, column in (("SC", 1), ("TC", 2)):
        sample.setProperty("language", "zh-Hant" if region == "TC" else "zh-Hans")
        font = sample.property("font")
        if font.family() != f"SF Pro Display, Shelf UI {region}":
            raise ValueError(f"Unexpected QML font stack: {font.family()}")
        text = [language_labels]
        text.extend(row[column] for row in messages.values())
        text.extend(row[column + 1] for row in genres.values())
        text.extend(row[column + 2] for row in countries.values())
        if region == "TC":
            text.extend(taiwan.values())
        required = set(CJK.findall("".join(text)))
        # Previously mixed Shelf UI and desktop PingFang in one word. Include a
        # supplementary Han character absent from UI strings and a Latin/digit run.
        for qt_weight, weight in WEIGHTS.items():
            font.setWeight(qt_weight)
            segments = [("Sony 4K ", "SF Pro Display"), ("条形音响睡眠勿扰𠀋" if region == "SC"
                        else "條形音響睡眠勿擾𠀋", f"Shelf UI {region}"), (" 12:30", "SF Pro Display")]
            layout = QTextLayout("".join(s for s, _ in segments), font)
            layout.beginLayout()
            layout.createLine()
            layout.endLayout()
            offset = 0
            for s, expected in segments:
                count = len(s.encode("utf-16-le")) // 2
                runs = layout.glyphRuns(offset, count)
                if not runs:
                    raise ValueError(f"No glyph runs for {s!r}")
                for run in runs:
                    raw = run.rawFont()
                    actual = int.from_bytes(bytes(raw.fontTable("OS/2"))[4:6], "big")
                    if (raw.familyName(), actual) != (expected, weight) or 0 in run.glyphIndexes():
                        raise ValueError(f"{s!r}: {raw.familyName()} {actual}, expected {expected} {weight}")
                    if expected.startswith("Shelf UI"):
                        han = raw
                offset += count
            missing = sorted(char for char in required if not han.supportsCharacter(ord(char)))
            if missing:
                raise ValueError(f"{region} {weight}: missing {''.join(missing)}")
        print(f"{region}: {len(required)} UI characters covered, mixed glyph runs verified at four weights")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fonts", type=Path, default=ROOT / "assets/fonts")
    args = parser.parse_args()
    app = QGuiApplication([])
    check(args.fonts)
