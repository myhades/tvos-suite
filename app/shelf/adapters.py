"""Per-application presentation rules. A user file replaces one built-in rule in full."""
from datetime import date
import json
from pathlib import Path
import re
from urllib.parse import urlsplit

DEFAULTS = json.loads(Path(__file__).with_name("defaults.json").read_bytes())
NAME = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*")
LAYOUTS = ("carousel", "sectioned", "inset")
SHAPES = ("poster", "square", "hdtv")
ART = ("card", "largeCard", "backdrop", "logo")
EMPTY = {"kind": "sectioned", "sections": []}
OFF = dict(EMPTY, disabled=True)


def require(ok, field):
    if not ok:
        raise ValueError(f"Invalid {field}.")


def fields(obj, allowed, field):
    require(isinstance(obj, dict), field)
    for name in obj:
        require(name in allowed.split(), f"{field}.{name}")


def local_name(value, suffix=".json"):
    return isinstance(value, str) and value.endswith(suffix) and not re.search(r"[/\\:\x00-\x1f]", value)


def endpoint(url):
    require(isinstance(url, str) and urlsplit(url).scheme == "https" and urlsplit(url).hostname, "HTTPS URL")


def validate_converter(doc):
    fields(doc, "request mapping", "converter")
    request = doc.get("request")
    fields(request, "file url", "request")
    require(len(request) == 1, "request")
    if "url" in request:
        endpoint(request["url"])
    else:
        require(local_name(request["file"]), "request.file")
    if "mapping" in doc:
        mapping = doc["mapping"]
        fields(mapping, "items id title description year release_date artwork group_id group_title "
                        "content_target play_target display_target", "mapping")
        art = mapping.get("artwork", {})
        fields(art, "card poster large_card backdrop logo", "mapping.artwork")
        require(mapping.get("id") and all(isinstance(v, str) for k, v in mapping.items() if k != "artwork")
                and all(isinstance(v, str) for v in art.values()), "mapping fields")


def validate_source(source):
    fields(source, "converter enrichment file url", "source")
    name = source.get("converter")
    require(isinstance(name, str) and (name in ("webos", "spotify", "kodi", "tmdb", "apple_tv", "apple_music", "static", "json", "local")
            or (name.startswith("user:") and NAME.fullmatch(name[5:]))), "source.converter")
    if name == "static":
        require(local_name(source.get("file")), "source.file")
    if name == "json":
        endpoint(source.get("url"))
    require(("file" not in source or name == "static") and ("url" not in source or name == "json"), "source")
    if "enrichment" in source:
        require(source["enrichment"] == "tmdb" and name != "tmdb", "source.enrichment")


REQUIRED = {"title": "name", "poster": "card", "backdrop": "backdrop",
            "play": "playAction", "details": "displayAction"}


def validate_style(obj):
    if "sort" in obj:
        sort = obj["sort"]
        fields(sort, "by order", "sort")
        require(sort.get("by") in ("title", "year", "release_date"), "sort.by")
        require(sort.get("order", "asc") in ("asc", "desc"), "sort.order")
    if "filter" in obj:
        test = obj["filter"]
        fields(test, "require min_year max_year", "filter")
        names = test.get("require", [])
        require(isinstance(names, list) and all(isinstance(k, str) and k in REQUIRED for k in names), "filter.require")
        lo, hi = test.get("min_year", 1), test.get("max_year", 9999)
        require(type(lo) is int and type(hi) is int and 1 <= lo <= hi <= 9999, "filter years")
    if "limit" in obj:
        require(type(obj["limit"]) is int and 1 <= obj["limit"] <= 32, "limit")
    if "shape" in obj:
        require(obj["shape"] in SHAPES, "shape")


def validate_adapter(doc):
    fields(doc, "enabled source presentation fallback cache", "adapter")
    if "cache" in doc:
        cache = doc["cache"]
        fields(cache, "retention_hours", "cache")
        hours = cache.get("retention_hours")
        require(type(hours) is int and 1 <= hours <= 720, "cache.retention_hours")
    require(type(doc.get("enabled", True)) is bool, "enabled")
    if doc == {"enabled": False}:
        return
    validate_source(doc.get("source"))
    if "fallback" in doc:
        validate_source(doc["fallback"])
    view = doc.get("presentation", {})
    fields(view, "layout style shape limit sections video media_type sort filter", "presentation")
    validate_style(view)
    require(view.get("layout", "sectioned") in LAYOUTS, "presentation.layout")
    require(view.get("style", "details") in ("details", "actions"), "presentation.style")
    require(view.get("media_type", "video") in ("video", "music", "library"), "presentation.media_type")
    require(type(view.get("video", True)) is bool, "presentation.video")
    sections = view.get("sections", [])
    require(isinstance(sections, list), "presentation.sections")
    for group in sections:
        fields(group, "collection title shape limit sort filter", "section")
        require(isinstance(group.get("collection"), str) and group["collection"], "collection")
        require(isinstance(group.get("title", ""), str), "section.title")
        validate_style(group)


def validate_upload(name, doc):
    if name.endswith("/adapter.json") and name.startswith("apps/"):
        validate_adapter(doc)
    elif name.startswith("converters/") or name.endswith("/converter.json"):
        validate_converter(doc)


def read(path):
    if path.resolve() != path or not path.is_file() or path.stat().st_size > 2_000_000:
        raise ValueError("Invalid shelf file")
    return json.loads(path.read_bytes())


def load(library):
    rules = DEFAULTS.copy()
    folder = library / "apps"
    if folder.resolve() != folder:
        return rules
    for path in folder.glob("*/adapter.json"):
        key = path.parent.name
        if not NAME.fullmatch(key):
            continue
        try:
            doc = read(path)
            validate_adapter(doc)
            rules[key] = doc
        except (OSError, ValueError, RecursionError):
            rules[key] = {"enabled": False}
    return rules


def affected(key, rule, changes):
    if not changes or "apps" in changes:
        return True
    folder = "apps/" + key
    if any(path == folder or path.startswith(folder + "/") for path in changes):
        return True
    for field in ("source", "fallback"):
        name = rule.get(field, {}).get("converter", "")
        if name in ("apple_tv", "apple_music") and name in changes:
            return True
        if name.startswith("user:") and "converters/" + name[5:] + ".json" in changes:
            return True
    return False


def set_release_date(item, stamp):
    if isinstance(stamp, str):
        try:
            item["releaseDate"] = date.fromisoformat(stamp[:10]).isoformat()
            if not item.get("year"):
                item["year"] = item["releaseDate"][:4]
        except ValueError:
            pass


def year_of(item):
    value = str(item.get("year") or item.get("releaseDate") or "")[:4]
    return int(value) if re.fullmatch("[0-9]{4}", value) else None


def matches(item, test):
    if not test:
        return True
    if not all(item.get(REQUIRED[key]) for key in test.get("require", ())):
        return False
    if "min_year" in test or "max_year" in test:
        year = year_of(item)
        return year is not None and test.get("min_year", 1) <= year <= test.get("max_year", 9999)
    return True


def ordered(rows, sort):
    if not sort:
        return rows

    def key(item):
        if sort["by"] == "title":
            return str(item.get("name") or "").strip().casefold()
        if sort["by"] == "year":
            return year_of(item)
        return item.get("releaseDate") or str(year_of(item) or "")

    # Keep provider order for ties. Missing values always follow the dated/named entries.
    known, missing = [], []
    for row in rows:
        value = key(row)
        if value:
            known.append((value, row))
        else:
            missing.append(row)
    known.sort(key=lambda pair: pair[0], reverse=sort.get("order") == "desc")
    return [row for _, row in known] + missing


def project(doc, view):
    """Filter before quotas. Sort a wall per collection, a carousel across collections."""
    layout = view.get("layout", doc.get("kind", "sectioned" if "sections" in doc else "carousel"))
    require(layout in LAYOUTS, "layout")
    groups = doc.get("sections")
    if groups is None:
        groups = [{"items": doc["items"]}]
        if layout == "sectioned" or view.get("sections"):
            indexed = {}
            for item in doc["items"]:
                key = item.get("groupId", "")
                group = indexed.setdefault(key, {"items": []})
                if key:
                    group.update(id=key, title=item.get("groupTitle", ""))
                group["items"].append(item)
            groups = list(indexed.values())
    if view.get("sections"):
        indexed = {group.get("id"): group for group in groups}
        selected = [(indexed[s["collection"]], s) for s in view["sections"] if s["collection"] in indexed]
    else:
        selected = [(group, {}) for group in groups]

    result = {k: v for k, v in doc.items() if k not in ("items", "sections")}
    result["kind"] = layout
    if "style" in view:
        result["style"] = view["style"]
    if "media_type" in view:
        result["mediaType"] = view["media_type"]
    sections = []
    for group, spec in selected:
        section = dict(group)
        if "title" in spec:
            section.pop("titleKey", None)
            section["title"] = spec["title"]
        shape = spec.get("shape", view.get("shape"))
        rows = group["items"]
        if "filter" in view or "filter" in spec:
            rows = [r for r in rows if matches(r, view.get("filter")) and matches(r, spec.get("filter"))]
        if layout == "sectioned" or "sort" in spec or "limit" in spec:
            rows = ordered(rows, spec.get("sort", view.get("sort")))[:spec.get("limit")]
        if layout == "sectioned":
            rows = rows[:view.get("limit")]
        if shape or view.get("video") is False:
            rows = [dict(item) for item in rows]
            for item in rows:
                if shape:
                    item["shape"] = shape
                if view.get("video") is False:
                    item.pop("preview", None)
        if rows:
            section["items"] = rows
            sections.append(section)
    if layout == "sectioned":
        result["sections"] = sections
    else:
        rows = [item for section in sections for item in section["items"]]
        result["items"] = ordered(rows, view.get("sort"))[:view.get("limit")]
    return result
