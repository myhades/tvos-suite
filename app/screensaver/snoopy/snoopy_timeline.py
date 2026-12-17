"""Original 24 fps scene cues, in source video frames."""
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path

from .media import backend

from .snoopy_palette import Palette, choose_palette

FPS = 24
BASE = "101_BP001"
LEAVE = "101_BP001_To_RPH"
RETURN = "101_RPH_To_BP001"


@lru_cache(maxsize=512)
def frames(path):
    count, _ = backend.clip_info(path)
    if count <= 0:
        raise ValueError(f"No frame count for {path.name}")
    return count


@dataclass(frozen=True)
class Cue:
    path: Path
    start: int
    end: int
    kind: str


@dataclass(frozen=True)
class Yard:
    centerpiece: str
    palette: Palette
    ambience: Path


@dataclass
class VisitorPlan:
    layers: tuple[Cue, ...] = ()
    sounds: tuple[Cue, ...] = ()


@dataclass
class Scene:
    name: str
    base: Path
    yard: Yard
    layers: list = field(default_factory=list)
    sounds: list = field(default_factory=list)
    duration: int = 0
    visitors: VisitorPlan | None = None
    incoming: Yard | None = None
    yard_change: int = 0
    yard_dissolve: bool = False
    last_in_yard: bool = False
    # Fade out from the first pair of frames and back in over the second pair.
    ambience_wipes: tuple[int, int, int, int] | None = None

    def video(self, path, start, kind, *, frame_limit=None):
        count = frames(path)
        end = start + (count if frame_limit is None else min(count, frame_limit))
        self.layers.append(Cue(path, start, end, kind))
        self.duration = max(self.duration, end)
        return end

    def sound(self, path, start, end):
        if path.is_file():
            self.sounds.append(Cue(path, start, end, "audio"))

    def poses(self, names, start=0):
        for name in names:
            end = self.video(self.base/(name+".mov"), start, "sprite")
            self.sound(self.base/(name+"_MX.m4a"), start, end)
            start = end
        return start


def make_yard(base, context, seed, centerpiece=None, excluded_palettes=()):
    house = centerpiece or context.centerpiece
    return Yard(house, choose_palette(house, context, seed, excluded=excluded_palettes), base/context.ambient_name)


def idle_scene(base, names, yard, visitors=None):
    scene = Scene("idle", base, yard, visitors=visitors)
    scene.poses(names)
    return scene


def yard_transition(base, pose, yard, incoming):
    scene = Scene("yard", base, yard, incoming=incoming, yard_dissolve=True)
    scene.poses([pose])
    return scene


def film_scene(base, folder, title, transition, yard, incoming, *, opening=False, effective_end=None):
    reveal, wipe_in, hide, wipe_out = transition
    scene = Scene(title, base, yard, incoming=incoming)
    if opening:
        at = opened = 0
    else:
        mask_length = frames(base/(wipe_in+"_Mask.mov"))
        lead = [BASE, LEAVE, reveal]
        while sum(frames(base/(name+".mov")) for name in lead) < mask_length:
            lead.insert(0, BASE)
        opened = scene.poses(lead)
        at = opened - mask_length
    scene.yard_change = opened
    last = frames(base/(wipe_out+"_Mask.mov"))
    movie = folder/(title+".mov")
    movie_frames = frames(movie)
    if effective_end is not None:
        # The final wipe overlaps the authored visual end, which can precede the container tail.
        movie_frames = min(movie_frames, max(last, round(effective_end * FPS)))
    end = at + movie_frames
    closing = end - last
    scene.poses([hide, RETURN], closing)
    scene.video(movie, at, "movie", frame_limit=movie_frames)
    scene.sound(folder/(title+"_MX.m4a"), at, end)
    wipes = [(wipe_out, closing)] if opening else [(wipe_in, at), (wipe_out, closing)]
    for wipe, start in wipes:
        scene.video(base/(wipe+"_Mask.mov"), start, "mask")
        finish = scene.video(base/(wipe+"_Outline.mov"), start, "sprite")
        scene.sound(base/(wipe+"_Outline_MX.m4a"), start, finish)
    scene.ambience_wipes = (at, opened, closing, end)
    return scene
