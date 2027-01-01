"""Regenerate the sign-in font subsets offline with fonttools and brotli."""
import json
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "app/platform/webos/maintenance"


def build(source, name, languages, face=0):
    text = "".join(messages[key][languages_list.index(lang)] for key in ("heading", "instruction", "password", "401", "locked") for lang in languages)
    font = TTFont(ROOT / "assets/fonts" / source, fontNumber=face, recalcTimestamp=False)
    missing = set(map(ord,text)) - font.getBestCmap().keys()
    if missing:
        raise ValueError((name, list(map(chr,missing))))
    options = subset.Options()
    options.layout_features = ["kern"]
    options.drop_tables.extend(["MERG", "meta", "trak"])
    selection = subset.Subsetter(options)
    selection.populate(text=text)
    selection.subset(font)
    font.flavor = "woff2"
    font.save(OUTPUT / name)


if __name__ == "__main__":
    html = (OUTPUT / "files.html").read_text("utf8")
    languages_list = json.JSONDecoder().raw_decode(html.split("const languages=", 1)[1])[0]
    messages = json.JSONDecoder().raw_decode(html.split("const messages=", 1)[1])[0]
    build("SF-Pro-Display-Medium.otf", "signin-en.woff2", ["en", "de", "es", "fr"])
    build("ShelfUI-Medium.ttc", "signin-zh.woff2", ["zh-Hans"])
    build("ShelfUI-Medium.ttc", "signin-tc.woff2", ["zh-Hant"], 1)
    build("ShelfUI-JP.ttc", "signin-ja.woff2", ["ja"], 1)
