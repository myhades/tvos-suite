"""Convert app-provided webOS content cards to the common shelf format."""
import json
import os
import re
import subprocess
from urllib.parse import parse_qs


def native_feed(app_id, cards, match_films=False):
    ordered = []
    for card in cards:
        if card.get("type") != "content":
            continue
        title = card.get("titleText")
        image = card.get("image") or {}
        if not title or (not match_films and not image.get("url")):
            continue
        group = card.get("category") or ""
        group_id = str(card.get("shelfId") or group)
        click = card.get("onClick") or {}
        catalog = card.get("catalog") or {}
        if isinstance(catalog, str):
            try:
                catalog = json.loads(catalog)
            except ValueError:
                catalog = {}
        if not isinstance(catalog, dict):
            catalog = {}
        item = {"id": str(card.get("contentId") or title), "name": title}
        if image.get("url"):
            item["card"] = image["url"]
            larger = card.get("image_4k")
            if isinstance(larger, dict) and larger.get("url"):
                item["largeCard"] = larger["url"]
        if click.get("targetAppId") == app_id and isinstance(click.get("contentId"), str) and click["contentId"]:
            target = click["contentId"]
            item["displayAction"] = {"contentTarget": target}
            params = parse_qs(target.partition("?")[2] if "?" in target and "=" not in target.split("?")[0] else target)
            if app_id == "netflix":
                ids = params.get("m", [])
                if len(ids) == 1 and re.fullmatch(r"[0-9]{5,12}", ids[0]):
                    item["netflixId"] = ids[0]
            if app_id == "amazon" and params.get("gti"):
                item["providerId"] = params["gti"][0]
            kind = (params.get("programType") or [None])[0]
            if kind in ("movie", "series"):
                item["workType"] = "tv" if kind == "series" else "movie"
        if catalog.get("season_number") and isinstance(catalog.get("title"), str):
            item["seriesTitle"] = catalog["title"]
        if re.fullmatch(r"tt[0-9]+", str(catalog.get("imdb_id", ""))):
            item["imdbId"] = catalog["imdb_id"]
        for key, field in [("release_year", "year"), ("season_number", "season")]:
            if catalog.get(key) is not None:
                item[field] = catalog[key]
        stamp = catalog.get("release_date") or catalog.get("first_air_date")
        if isinstance(stamp, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", stamp[:10]):
            item["releaseDate"] = stamp[:10]
            item.setdefault("year", stamp[:4])
        item["groupTitle"] = group
        item["groupId"] = group_id
        ordered.append(item)
    return {"source": "webos", "items": ordered}


def media_locale():
    def settings(query):
        try:
            output = subprocess.check_output(["luna-send", "-n", "1",
                "luna://com.webos.settingsservice/getSystemSettings", json.dumps(query)], stdin=subprocess.DEVNULL, timeout=2)
            return json.loads(output).get("settings") or {}
        except (ValueError, OSError, subprocess.SubprocessError):
            return {}

    options = settings({"category": "option", "keys": ["smartServiceCountryCode2", "country"]})
    info = settings({"keys": ["localeInfo"]}).get("localeInfo") or {}
    return (options.get("smartServiceCountryCode2") or options.get("country") or "US",
            info.get("locales", {}).get("UI") or "en")


def read_native(app_id, match_films=False):
    # luna-send exits without a reply on this firmware if a background helper inherits EOF on stdin.
    master, slave = os.openpty()
    try:
        process = subprocess.run(["luna-send", "-n", "1", "luna://com.webos.applicationManager/getContents",
                                  json.dumps({"launchPointId": app_id + "_default"})],
                                 stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5, check=True)
    finally:
        os.close(slave)
        os.close(master)
    result = json.loads(process.stdout)
    if result.get("returnValue") is not True or not isinstance(result.get("contents"), list):
        raise ValueError("No content reply")
    return native_feed(app_id, result["contents"], match_films)
