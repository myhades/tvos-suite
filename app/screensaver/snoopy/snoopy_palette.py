"""Authored scene colors and their exact calendar, time and weather conditions."""
from dataclasses import dataclass
import json
from pathlib import Path
from random import Random

PALETTES = json.loads(Path(__file__).with_name("snoopy-palettes.json").read_text(encoding="utf-8"))["palettes"]


@dataclass(frozen=True)
class Palette:
    background: tuple
    overlay: tuple | None = None


# The upstream renderer uses this when no palette matches its current context.
DEFAULT = Palette((250, 184, 94, 1.0))


def choose_palette(scene, context, seed, *, weather=None, excluded=()):
    conditions = {"timeOfDay": {context.period}, "calendar": context.events,
                  "weather": context.weather if weather is None else set(weather)}
    # Linked palettes take precedence. Weather palettes have no scene ID.
    pool = [entry for entry in PALETTES if scene in entry["scenes"]]
    if not pool:
        pool = [entry for entry in PALETTES if not entry["scenes"]]
    matches = [entry for entry in pool if entry["id"] not in excluded and all(
        conditions[kind].intersection(values) for kind, values in entry["when"].items()
    )]
    if not matches:
        return DEFAULT
    matches = [entry for entry in matches if "weather" in entry["when"]] or matches

    # Preserve the chosen color through the idle/film handoff. A different
    # session can pick another authored variant from the same eligible set.
    signature = ":".join([str(seed), scene, *(entry["id"] for entry in matches)])
    entry = Random(signature).choice(matches)
    return Palette(tuple(entry["background"]), tuple(entry["overlay"]) if entry["overlay"] else None)
