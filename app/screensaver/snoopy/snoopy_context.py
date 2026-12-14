"""Scene conditions from the local clock and optional companion data."""
from dataclasses import dataclass
from datetime import datetime
from functools import lru_cache
import json
from pathlib import Path

LUNAR_NEW_YEAR = json.loads(Path(__file__).with_name("snoopy-lunar-new-year.json").read_text("ascii"))

# Fixed northern-hemisphere dates used by the upstream offline calendar.
SEASONS = ((320, "spring"), (621, "summer"), (922, "fall"), (1221, "winter"))
SOUTHERN = {"spring": "fall", "fall": "spring", "summer": "winter", "winter": "summer"}
WEATHER = {
    "sunny": "sunny", "clear-night": "clear", "cloudy": "cloudy", "partlycloudy": "cloudy",
    "fog": "foggy", "hail": "icy", "lightning": "stormy", "lightning-rainy": "stormy",
    "pouring": "rainy", "rainy": "rainy", "snowy": "snowy", "snowy-rainy": "snowy",
    "windy": "windy", "windy-variant": "windy",
}
HOLIDAYS = {
    101: "newYearsDay", 214: "valentinesDay", 401: "aprilFoolsDay",
    422: "earthDay", 704: "fourthOfJuly", 720: "peanutsMoonlanding",
    810: "peanutsSnoopysBirthday", 1002: "peanutsFirstComicStrip",
    1004: "peanutsSnoopyDebut", 1030: "peanutsCharlieBrownDay", 1031: "halloween",
    1216: "peanutsBeethovensBirthday", 1224: "christmasEve", 1225: "christmas",
    1231: "newYearsEve",
}
ROUTINES = {
    "morning": (5, 9), "lunch": (11, 13), "afternoon": (13, 17),
    "dinner": (17, 19.5), "bedtime": (19.5, 23),
}

# Centerpieces that share the default doghouse placement. The first matching
# event wins, so a holiday can override a seasonal backdrop.
CENTERPIECES = {
    "newYearsDay": "103_IS021", "newYearsEve": "103_IS021",
    "valentinesDay": "101_IS009", "halloweenSeason": "101_IS010",
    "thanksgivingSeason": "102_IS017", "christmasSeason": "101_IS003",
    "peanutsSnoopyDebut": "101_IS002", "peanutsFirstComicStrip": "101_IS002",
    "peanutsCharlieBrownDay": "101_IS002", "earthDay": "101_IS007",
    "startOfFall": "104_IS034", "spring": "102_IS039", "summer": "104_IS035",
    "fall": "102_IS015",
}

MOON_VISITORS = (None, "102_VI015", "102_VI016", "102_VI017", "101_VI004",
                 "102_VI017", "102_VI016", "102_VI015")


@lru_cache(maxsize=4)
def calendar(day, south=False):
    month_day = day.month * 100 + day.day
    season = next((name for start, name in reversed(SEASONS) if month_day >= start), "winter")
    if south:
        season = SOUTHERN[season]
    events = {"anyDay", season}
    if event := HOLIDAYS.get(month_day):
        events.add(event)
    if month_day in dict(SEASONS):
        events.add("startOf" + season.title())
    if day.month == 10:
        events.add("halloweenSeason")
    if day.month == 11 and day.day >= 15:
        events.add("thanksgivingSeason")
    if day.month == 11 and 22 <= day.day <= 28 and day.weekday() == 3:
        events.update(("thanksgiving", "peanutsCharlieBrownThanksgiving"))
    if day.month == 12 or month_day <= 106:
        events.add("christmasSeason")
    if day.weekday() == 6 and day.month == 5 and 8 <= day.day <= 14:
        events.add("mothersDay")
    if day.weekday() == 6 and day.month == 6 and 15 <= day.day <= 21:
        events.add("fathersDay")
    if LUNAR_NEW_YEAR.get(str(day.year)) == month_day:
        events.add("lunarNewYear")
    for name, start, end in (("baseballSeason", 320, 1105), ("tennisSeason", 101, 1125),
                             ("soccerSeason", 220, 1210), ("footballSeason", 901, 215)):
        in_season = start <= month_day <= end if start <= end else month_day >= start or month_day <= end
        if in_season:
            events.add(name)
    return season, frozenset(events)


@dataclass(frozen=True)
class SceneContext:
    now: datetime
    season: str
    period: str
    events: frozenset
    routines: frozenset
    hourly: frozenset
    moon_visitor: str | None
    weather: frozenset = frozenset()

    @classmethod
    def from_time(cls, now, environment=None):
        environment = environment if isinstance(environment, dict) else {}
        hour = now.hour + now.minute / 60
        daylight = environment.get("daylight")
        if not isinstance(daylight, bool):
            daylight = 7 <= hour < 19
        if daylight:
            period = "morning" if hour < 12 else "afternoon"
        else:
            period = "lateNight" if hour < 12 else "evening"
        condition = WEATHER.get(str(environment.get("weather", "")))
        weather = frozenset([condition]) if condition else frozenset()
        weekday = now.weekday() < 5
        routines = {name for name, (start, end) in ROUTINES.items() if start <= hour < end}
        if 8 <= hour < 11:
            routines.update(("goingToSchool", "goingToWork") if weekday else ("brunch",))
        if not weekday and 10 <= hour < 17:
            routines.add("weekend")
        if hour >= 23 or hour < 5:
            routines.add("lateNight")
        hourly = set()
        if now.minute <= 5 or now.minute >= 55:
            hourly.add("onTheHour")
        if now.minute < 15:
            hourly.update({0: ("midnight",), 12: ("midday",)}.get(now.hour, ()))
        season, events = calendar(now.date(), environment.get("south") is True)
        # Same mean lunation approximation as the upstream offline resolver.
        lunation = (now.timestamp() - 947182440) / 86400 / 29.53058867
        phase = int((lunation % 1) * 8 + .5) % 8
        moon = MOON_VISITORS[phase] if period in ("evening", "lateNight") else None
        return cls(now, season, period, events, frozenset(routines), frozenset(hourly), moon, weather)

    @property
    def centerpiece(self):
        return next((name for event, name in CENTERPIECES.items() if event in self.events), "101_IS004")

    @property
    def ambient_name(self):
        day = "Day" if self.period in ("morning", "afternoon") else "Night"
        season = {"spring": "SpringSummer", "summer": "SpringSummer", "fall": "Fall",
                  "winter": "Winter"}[self.season]
        return f"AMB_BC_{season}{day}_01_MX.m4a"

    @property
    def night_visitor(self):
        if self.period in ("evening", "lateNight"):
            if self.events & {"lunarNewYear", "fourthOfJuly", "newYearsDay", "newYearsEve"}:
                return "101_VI002"
            return self.moon_visitor
