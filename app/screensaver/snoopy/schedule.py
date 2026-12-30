
"""Snoopy's scene, character and visitor clocks share the 24 fps timeline."""

from collections import Counter
from datetime import datetime, timedelta
from itertools import chain, cycle
import json
from math import ceil, floor
from pathlib import Path
import random

from .context import SceneContext
from .timeline import BASE, FPS, LEAVE, RETURN, Cue, VisitorPlan, film_scene, frames, idle_scene, make_yard, yard_transition

CATALOG = json.loads(Path(__file__).with_name("scheduling.json").read_text(encoding="utf-8"))
ACTIONS = json.loads(Path(__file__).with_name("actions.json").read_text(encoding="utf-8"))

# Source defaults from IdleCharacterUI/Core in the upstream playback model.
FIRST_IDLE_SECONDS, IDLE_SECONDS = 240, 360
CHARACTER_MIX = {"base": .71, "poses": .20, "moments": .09}
BASE_HOLDS = ((12, 18, 22, 22, 26), (26, 26, 30, 30, 32))
POSE_HOLDS = ((12, 13), (14, 15, 16, 17))
MOMENT_HOLDS = ((13, 14, 15, 16), (17, 18, 20, 21))
VISITOR_HOLDS = ((18, 18, 22), (28, 28, 32, 32))
FIRST_VISITORS = (2, 2, 2, 3)
VISITORS = (3, 3, 3, 4, 4)
VISITOR_JITTER = (0, 0, 5, 5, 7, 7, 10)
TAIL_FRAMES = 20 * FPS
MINIMUM_REST = 12 * FPS
MAX_SAME_ROOM_FILMS = 3


def draws(rng, *pools):
    bags = [[] for _ in pools]
    for index in cycle(range(len(pools))):
        if not bags[index]:
            bag = list(pools[index])
            rng.shuffle(bag)
            bags[index] = bag
        yield bags[index].pop()


def conditions(context):
    return {"timeOfDay": {context.period}, "routine": context.routines, "weather": context.weather,
            "sceneLocation": {"backyard"}, "calendar": context.events, "hourlyEvent": context.hourly}


def matches(tags, active):
    for kind, values in tags.items():
        if kind == "specialCharacteristic":
            continue
        tokens = {token for value in values for token in (value if isinstance(value, dict) else (value,))}
        if not tokens.intersection(active.get(kind, ())):
            return False
    return True


def pose_transition(start, end):
    return start + "_To_" + end.split("_")[1]


def repeated_phase(base, clips, seconds, *, maximum=None):
    if len(clips) != 3 or not clips[1].endswith("_Loop"):
        return clips
    intro, loop, outro = clips
    head, step, tail = (frames(base/(clip+".mov")) for clip in clips)
    count = max(1, round((seconds*FPS-head-tail)/step))
    if maximum is not None:
        count = min(count, (maximum-head-tail)//step)
    return [intro] + [loop]*count + [outro] if count > 0 else []


def duration(base, clips):
    return sum(frames(base/(name+".mov")) for name in clips)


def visitor_slots(seconds, count, variance):
    start = 10 + variance
    span = seconds - 10 - start
    block = max(span/count - 10, 10)
    maximum = floor(min(block, 45))
    return [round((start + i*block + (block-maximum)/2)*FPS) for i in range(count)], maximum*FPS


class SelectionHistory:
    """Keep the film rotation across multiple screen saver activations."""
    def __init__(self):
        self.films = set()
        self.last_film = None
        self.last_wipe = None

    def select_film(self, candidates, rng):
        unseen = [entry for entry in candidates if entry[1] not in self.films]
        if not unseen:
            self.films.difference_update(entry[1] for entry in candidates)
            unseen = candidates
        choices = [entry for entry in unseen if entry[1] != self.last_film] or unseen
        entry = rng.choice(choices)
        self.last_film = entry[1]
        self.films.add(self.last_film)
        return entry


class CharacterPicker:
    def __init__(self, rng):
        self.rng = rng
        self.base_holds = draws(rng, *BASE_HOLDS)
        self.pose_holds = draws(rng, *POSE_HOLDS)
        self.moment_holds = draws(rng, *MOMENT_HOLDS)
        self.events = set()
        self.used = {"poses": set(), "moments": set()}
        self.last = None
        self.reset_mix()

    def reset_mix(self):
        self.played = Counter()
        self.last_kind = None

    def record(self, kind, length):
        self.played[kind] += length
        self.last_kind = kind

    def pick(self, context, yard, pose, sprites):
        if self.last_kind != "base":
            return "base", None, None
        active = conditions(context)
        excluded = CATALOG["rooms"].get(yard.centerpiece, {}).get("exclude", {})
        grouped = {"poses": [], "moments": []}
        for action in ACTIONS:
            kind = "poses" if "_AP" in action["id"] else "moments"
            if (action["requires"] or action["id"] in excluded.get(kind, ()) or
                    (action["parents"] and yard.centerpiece not in action["parents"]) or
                    not matches(action["tags"], active)):
                continue
            needed = [action["start"], action["end"], *action["sprites"]]
            if pose != action["start"]:
                needed.append(pose_transition(pose, action["start"]))
            if action["end"] != BASE:
                needed.append(pose_transition(action["end"], BASE))
            if sprites.issuperset(needed):
                grouped[kind].append(action)

        available = ["base", *(kind for kind, pool in grouped.items() if pool)]
        total = self.played.total()
        deficits = [max(0, CHARACTER_MIX[kind] - self.played[kind]/total) for kind in available]
        kind = self.rng.choices(available, weights=deficits if any(deficits) else
                                [CHARACTER_MIX[key] for key in available])[0]
        if kind == "base":
            return kind, None, None

        pool = grouped[kind]
        for action in pool:
            tags = action["tags"]
            event = (context.now.date(), action["id"])
            common = {"anyDay", context.season, "baseballSeason", "tennisSeason", "soccerSeason", "footballSeason"}
            timely = tags.get("hourlyEvent") or (context.events-common).intersection(tags.get("calendar", ()))
            if timely and event not in self.events:
                return kind, action, event

        used = self.used[kind]
        unseen = [action for action in pool if action["id"] not in used]
        if not unseen:
            used.difference_update(action["id"] for action in pool)
            unseen = pool
        choices = [action for action in unseen if action["id"] != self.last] or unseen
        return kind, self.rng.choice(choices), None


class SnoopySchedule:
    def __init__(self, base, movies, history, clock=None, rng=None, environment=None):
        self.environment = environment
        self.base = base
        self.sprites = {path.stem for path in base.glob("*.mov")}
        self.movies = movies
        self.history = history
        self.clock = clock or (lambda: datetime.now().astimezone())
        self.rng = rng or random.Random()
        self.characters = CharacterPicker(self.rng)
        self.first_visitor_count = self.rng.choice(FIRST_VISITORS)
        self.visitor_counts = draws(self.rng, VISITORS)
        self.visitor_jitter = draws(self.rng, VISITOR_JITTER)
        self.visitor_holds = draws(self.rng, *VISITOR_HOLDS)
        self.last_visitor = None
        self.opening = None
        self.same_room_films = 0

    def context(self, now):
        return SceneContext.from_time(now, self.environment)

    def pick_yard(self, context, previous=None):
        active = conditions(context)
        special_calendar = context.events - {"anyDay", context.season, "baseballSeason", "soccerSeason",
                                              "tennisSeason", "footballSeason"}
        candidates = []
        for key, room in CATALOG["rooms"].items():
            tags = room["tags"]
            if key not in self.sprites or not matches(tags, active):
                continue
            score = (bool(special_calendar.intersection(tags.get("calendar", ()))),
                     bool(tags.get("weather")), bool(tags.get("calendar")), bool(tags))
            candidates.append((score, key))
        best = max((score for score, _ in candidates), default=None)
        choices = [key for score, key in candidates if score == best]
        if (not previous or len(choices) <= 1) and context.centerpiece in choices:
            key = context.centerpiece
        else:
            other = [key for key in choices if not previous or key != previous.centerpiece]
            key = self.rng.choice(other or choices) if choices else "101_IS004"
        excluded = CATALOG["rooms"].get(key, {}).get("exclude", {}).get("palettes", ())
        return make_yard(self.base, context, self.rng.getrandbits(64), key, excluded)

    def visitor_plan(self, yard, start_time, seconds):
        count = self.first_visitor_count if seconds == FIRST_IDLE_SECONDS else next(self.visitor_counts)
        slots, cap = visitor_slots(seconds, count, next(self.visitor_jitter))
        excluded = CATALOG["rooms"].get(yard.centerpiece, {}).get("exclude", {}).get("visitors", ())
        used = set()
        layers, sounds = [], []
        for start in slots:
            context = self.context(start_time + timedelta(seconds=start/FPS))
            active = conditions(context)
            candidates = []
            for key, visitor in CATALOG["visitors"].items():
                clips = visitor["clips"]
                tags = visitor["tags"]
                if key in excluded or not self.sprites.issuperset(clips):
                    continue
                if tags.get("weather") and key != context.night_visitor:
                    continue
                if not matches({kind: values for kind, values in tags.items() if kind != "weather"}, active):
                    continue
                if len(clips) == 1 and duration(self.base, clips) > cap:
                    continue
                candidates.append((key, visitor))
            fresh = [entry for entry in candidates if entry[0] not in used]
            choices = [entry for entry in (fresh or candidates) if entry[0] != self.last_visitor] or fresh or candidates
            if not choices:
                continue
            key, visitor = next((entry for entry in choices if entry[0] == context.night_visitor), None) or self.rng.choice(choices)
            clips = repeated_phase(self.base, visitor["clips"], next(self.visitor_holds), maximum=cap)
            if not clips:
                continue
            self.last_visitor = key
            used.add(key)
            at = start
            for name in clips:
                video = self.base/(name+".mov")
                end = at + frames(video)
                layers.append(Cue(video, at, end, visitor["plane"]))
                audio = self.base/(name+"_MX.m4a")
                if audio.is_file():
                    sounds.append(Cue(audio, at, end, "audio"))
                at = end
        return VisitorPlan(tuple(layers), tuple(sounds))

    def transition_options(self, context, title, fallback):
        if not self.sprites.issuperset((LEAVE, RETURN)):
            return []
        active = conditions(context)
        metadata = CATALOG["films"].get(title, {})
        valid = []
        for option in metadata.get("transitions", ()):
            reveal, entry, hide, exit = option["clips"]
            paths = [reveal, hide, *(wipe+suffix for wipe in (entry, exit) for suffix in ("_Mask", "_Outline"))]
            if self.sprites.issuperset(paths):
                valid.append(option)
        relevant = [option for option in valid if all(matches(tags, active) for tags in option.get("when", ()))]
        if valid:
            return relevant
        return [{"clips": fallback, "keepRoom": fallback[1] not in ("101_TM001_Reveal", "104_TM007_Reveal")}]

    def movie(self, yard, *, opening=False):
        context = self.context(self.clock())
        active = conditions(context)
        available = []
        contextual = []
        for folder, title, film in self.movies():
            choices = self.transition_options(context, title, film["transition"])
            if not choices:
                continue
            entry = (folder, title, film, choices)
            available.append(entry)
            if matches(CATALOG["films"].get(title, {}).get("tags", {}), active):
                contextual.append(entry)
        pool = contextual or available
        if not pool:
            return None
        if self.same_room_films >= MAX_SAME_ROOM_FILMS:
            scene_changers = [(folder, title, film, [item for item in options if not item["keepRoom"]])
                              for folder, title, film, options in pool]
            pool = [entry for entry in scene_changers if entry[-1]] or pool
        folder, title, film, options = self.history.select_film(pool, self.rng)
        by_wipe = {}
        for option in options:
            by_wipe.setdefault(option["clips"][1], []).append(option)
        wipes = [wipe for wipe in by_wipe if wipe != self.history.last_wipe] or list(by_wipe)
        wipe = self.rng.choice(wipes)
        option = self.rng.choice(by_wipe[wipe])
        self.history.last_wipe = wipe

        incoming = yard
        end = film.get("effectiveEndSeconds") or frames(folder/(title+".mov"))/FPS
        arrival_context = self.context(context.now + timedelta(seconds=end))
        if opening or not option["keepRoom"]:
            incoming = self.pick_yard(arrival_context, None if opening else yard)
            self.same_room_films = 0
        else:
            self.same_room_films += 1
        scene = film_scene(self.base, folder, title, option["clips"], yard, incoming,
                           opening=opening, effective_end=film.get("effectiveEndSeconds"))
        return scene, incoming, arrival_context if (opening or not option["keepRoom"]) else None

    def rest_tail(self, yard, pose, remaining, visitors, returning):
        base = self.base
        pose_length = frames(base/(pose+".mov"))
        if not returning or pose == BASE:
            clips = [pose]*ceil(remaining/pose_length)
        else:
            change = pose_transition(pose, BASE)
            count, tail = divmod(remaining-frames(base/(change+".mov")), pose_length)
            clips = [pose]*count + [change] + [BASE]*ceil(tail/frames(base/(BASE+".mov")))
        scene = idle_scene(base, clips, yard, visitors)
        scene.last_in_yard = True
        if returning:
            scene.duration = remaining
        self.characters.record("base", scene.duration)
        return scene

    def residency(self, yard, pose, seconds, returning, reset_mix):
        characters = self.characters
        base = self.base
        if reset_mix:
            characters.reset_mix()
        remaining = seconds*FPS
        visitors = self.visitor_plan(yard, self.clock(), seconds)
        while remaining:
            if remaining <= TAIL_FRAMES:
                yield self.rest_tail(yard, pose, remaining, visitors, returning)
                break
            context = self.context(self.clock())
            kind, action, event = characters.pick(context, yard, pose, self.sprites)
            if action is None:
                length = frames(base/(pose+".mov"))
                clips = [pose]*ceil(next(characters.base_holds)*FPS/length)
                end = pose
            else:
                end = action["end"]
                clips = [pose_transition(pose, action["start"])] if pose != action["start"] else []
                sprites = action["sprites"]
                if len(sprites) == 3 and sprites[1].endswith("_Loop"):
                    hold = next(characters.pose_holds if kind == "poses" else characters.moment_holds)
                    sprites = repeated_phase(base, sprites, hold)
                clips.extend(sprites)
            scene = idle_scene(base, clips, yard, visitors)

            reserve = 0
            if action:
                length = frames(base/(end+".mov"))
                reserve = ceil(MINIMUM_REST/length)*length
            if returning and end != BASE:
                reserve += frames(base/(pose_transition(end, BASE)+".mov"))
            if scene.duration+reserve > remaining:
                yield self.rest_tail(yard, pose, remaining, visitors, returning)
                break
            if action:
                characters.last = action["id"]
                characters.used[kind].add(characters.last)
                if event:
                    characters.events.add(event)
            characters.record(kind, scene.duration)
            pose = end
            remaining -= scene.duration
            scene.last_in_yard = remaining == 0
            yield scene
        return BASE if returning else pose

    def reserve(self):
        # Keep the actual timeline, including the wipe and the incoming yard.
        # No decoder or audio device remains open between planning and playback.
        stream = self.scenes()
        first = next(stream)
        self.opening = chain((first,), stream)
        return first

    def scenes(self):
        if self.opening is not None:
            stream, self.opening = self.opening, None
            yield from stream
            return
        room_context = self.context(self.clock())
        yard = self.pick_yard(room_context)
        intro = self.movie(yard, opening=True)
        if intro:
            scene, yard, room_context = intro
            yield scene
        seconds = FIRST_IDLE_SECONDS
        pose = BASE
        reset_mix = True
        while True:
            # Only leave the resting pose when there is a movie to wipe to.
            context = self.context(self.clock())
            returning = any(self.transition_options(context, title, item["transition"])
                            for _, title, item in self.movies())
            pose = yield from self.residency(yard, pose, seconds, returning, reset_mix)
            seconds = IDLE_SECONDS
            if returning:
                movie = self.movie(yard)
                if movie:
                    scene, incoming, arrival = movie
                    yield scene
                    reset_mix = incoming != yard
                    yard = incoming
                    if arrival:
                        room_context = arrival
                    continue
            reset_mix = False
            context = self.context(self.clock())
            if (context.period, context.events, context.weather) != (room_context.period, room_context.events, room_context.weather):
                incoming = self.pick_yard(context)
                if incoming != yard:
                    yield yard_transition(self.base, pose, yard, incoming)
                    yard = incoming
                    reset_mix = True
                room_context = context

