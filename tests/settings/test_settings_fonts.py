"""Check the shared QML font selection and the glyphs Qt actually lays out."""
from pathlib import Path
import argparse
import re

from PyQt5.QtCore import QUrl
from PyQt5.QtGui import QFont, QGuiApplication, QTextLayout
from PyQt5.QtQml import QQmlComponent, QQmlEngine, QJSEngine

ROOT = Path(__file__).resolve().parents[2]
CJK = re.compile(r"[\u3000-\u30ff\u3400-\u9fff\uf900-\ufaff\uff00-\uffef]")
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
            font: Style.homeAppName
            readonly property font rowFont: Style.rowLabel(text, false)
            readonly property bool fontsReady: Style.fontsReady
        }
    ''', QUrl.fromLocalFile(str(app_dir / "font-probe.qml")))
    sample = component.create()
    if sample is None:
        raise ValueError(component.errorString())
    if not sample.property("fontsReady"):
        raise ValueError("A bundled typeface did not load")
    messages, genres = read_table("data/Messages.js", "[entries, filmGenres]")
    setup = read_table("setup/SetupPages.js", "copy")
    countries = read_table("data/Regions.js", "countries")
    language_labels = (ROOT / "app/ui/Ui.qml").read_text(encoding="utf-8")
    # Check actual Qt fallback, including accents, punctuation and kana.
    # Localized data follows English in the region/genre tables. In messages
    # English is the key, so its column index is -1.
    for column, language in enumerate(("en", "de", "zh-Hans", "zh-Hant", "es", "fr", "ja"), -1):
        region = "TC" if language == "zh-Hant" else "SC"
        sample.setProperty("language", language)
        if not sample.property("fontsReady"):
            raise ValueError(f"{language}: a bundled typeface did not load")
        sample.setProperty("text", {"ja": "プロフィール", "zh-Hans": "设置", "zh-Hant": "設定"}.get(language, "Settings"))
        stack = "SF Pro Display, " + ("Shelf UI JP, " if language == "ja" else "") + f"Shelf UI {region}"
        font = sample.property("font")
        row = sample.property("rowFont")
        for face in (font, row):
            if face.family() != stack:
                raise ValueError(f"{language}: unexpected QML font stack: {face.family()}")
        text = [row[column] if column >= 0 else key for key, row in messages.items()]
        text.extend(row[column + 1] for row in genres.values())
        text.extend(row[column + 2] for row in countries.values())
        for field in setup[language].values():
            text.extend(field if isinstance(field, list) else [field])
        alphabet = "".join(sorted(set("".join(text)))).strip()
        family = "Shelf UI JP" if language == "ja" else f"Shelf UI {region}"
        for qt_weight, weight in WEIGHTS.items():
            font.setWeight(qt_weight)
            layout = QTextLayout(alphabet, font)
            layout.beginLayout()
            layout.createLine()
            layout.endLayout()
            for run in layout.glyphRuns():
                raw = run.rawFont()
                actual = int.from_bytes(bytes(raw.fontTable("OS/2"))[4:6], "big")
                if (raw.familyName() not in ("SF Pro Display", family)
                        or actual != weight or 0 in run.glyphIndexes()):
                    raise ValueError(f"{language} {weight}: unexpected glyph run {raw.familyName()} {actual}")
        print(f"{language}: {len(alphabet)} UI characters checked at four weights")
        if language != "ja" and not language.startswith("zh-"):
            continue
        if language != "ja":
            text.append(language_labels)
        required = set(CJK.findall("".join(text)))
        # Previously mixed Shelf UI and desktop PingFang in one word. Include a
        # supplementary Han character absent from UI strings and a Latin/digit run.
        localized = {"ja": "設定一般プロフィールカメラ", "zh-Hans": "条形音响睡眠勿扰𠀋", "zh-Hant": "條形音響睡眠勿擾𠀋"}
        segments = [("Sony 4K ", "SF Pro Display"), (localized[language], family), (" 12:30", "SF Pro Display")]
        for qt_weight, weight in WEIGHTS.items():
            font.setWeight(qt_weight)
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
                raise ValueError(f"{family} {weight}: missing {''.join(missing)}")
        print(f"{family}: {len(required)} UI characters covered, mixed glyph runs verified at four weights")

    for locale, family in (("zh-Hant", "TC"), ("zh-Hans", "SC"), ("ja", "JP")):
        sample.setProperty("language", locale)
        stack = sample.property("font").family()
        if not sample.property("fontsReady") or not stack.startswith(f"SF Pro Display, Shelf UI {family}"):
            raise ValueError(f"{locale}: stale font after language change")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fonts", type=Path, default=ROOT / "assets/fonts")
    args = parser.parse_args()
    app = QGuiApplication([])
    check(args.fonts)
