"""Check the installed preview UI fonts against the launcher's current Chinese text."""
from pathlib import Path
import argparse
import re

from PyQt5.QtGui import QGuiApplication, QRawFont
from PyQt5.QtQml import QJSEngine

ROOT = Path(__file__).resolve().parents[2]
CJK = re.compile(r"[\u3000-\u303f\u3400-\u9fff\uf900-\ufaff\uff00-\uffef]")
WEIGHTS = {"Regular": 400, "Medium": 500, "Semibold": 600, "Bold": 700}


def read_table(filename, expression):
    source = (ROOT / "app" / filename).read_text(encoding="utf-8")
    engine = QJSEngine()
    result = engine.evaluate(source.replace(".pragma library", "") + "\n" + expression)
    if result.isError():
        raise ValueError(f"{filename}: {result.toString()}")
    return result.toVariant()


def check(directory):
    messages, genres, taiwan = read_table("data/Messages.js", "[entries, filmGenres, taiwan]")
    countries = read_table("data/Regions.js", "countries")
    language_labels = (ROOT / "app/ui/Ui.qml").read_text(encoding="utf-8")
    for region, column in (("SC", 1), ("TC", 2)):
        text = [language_labels]
        text.extend(row[column] for row in messages.values())
        text.extend(row[column + 1] for row in genres.values())
        text.extend(row[column + 2] for row in countries.values())
        if region == "TC":
            text.extend(taiwan.values())
        required = set(CJK.findall("".join(text)))
        for style, weight in WEIGHTS.items():
            path = directory / f"ShelfUI{region}-{style}.ttf"
            if not path.is_file():
                raise FileNotFoundError(path)
            font = QRawFont(str(path), 38)
            if not font.isValid() or font.familyName() != f"Shelf UI {region}":
                raise ValueError(f"{path.name}: unexpected font family")
            actual = int.from_bytes(bytes(font.fontTable("OS/2"))[4:6], "big")
            if actual != weight:
                raise ValueError(f"{path.name}: weight {actual}, expected {weight}")
            missing = sorted(char for char in required if not font.supportsCharacter(ord(char)))
            if missing:
                raise ValueError(f"{path.name}: missing {''.join(missing)}")
        print(f"{region}: {len(required)} UI characters covered at all four weights")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fonts", type=Path, default=ROOT / "assets/fonts")
    args = parser.parse_args()
    app = QGuiApplication([])
    check(args.fonts)
