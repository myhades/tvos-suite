"""Declarative feeds. Shared rules read assets relative to the calling application."""
from urllib.parse import urlsplit

import adapters


def resolve(library, app_id, source):
    name = source["converter"]
    if name == "static":
        return {"request": {"file": source["file"]}}
    if name == "json":
        return {"request": {"url": source["url"]}}
    path = (library / "apps" / app_id / "converter.json" if name == "local"
            else library / "converters" / (name[5:] + ".json"))
    definition = adapters.read(path)
    adapters.validate_converter(definition)
    return definition


def lookup(record, path):
    for key in path.split(".") if path else ():
        if not isinstance(record, dict):
            return None
        record = record.get(key)
    return record


def map_items(raw, fields):
    rows = lookup(raw, fields.get("items"))
    if not isinstance(rows, list):
        raise ValueError("Missing items")
    result = []
    for row in rows[:128]:
        item = {key: lookup(row, path) for key, path in fields.items() if key not in ("items", "artwork")}
        item["artwork"] = {key: lookup(row, path) for key, path in fields.get("artwork", {}).items()}
        if item.get("id") is not None:
            result.append(item)
    return {"items": result}


def normalize(raw, root, local):
    if not isinstance(raw, dict) or not isinstance(raw.get("id"), (str, int)):
        raise ValueError("Missing item ID")
    item = {k: raw[k] for k in ("name", "overview", "genre", "year", "runtime", "formats", "shape",
                                "imdbId", "season", "seriesTitle", "workType", "groupId", "groupTitle") if k in raw}
    item["id"] = str(raw["id"])
    for key, field in (("title", "name"), ("description", "overview"), ("group_id", "groupId"), ("group_title", "groupTitle")):
        if isinstance(raw.get(key), (str, int)):
            item[field] = str(raw[key])
    adapters.set_release_date(item, raw.get("release_date") or raw.get("releaseDate"))
    for field, role in (("content_target", "displayAction"), ("display_target", "displayAction"),
                        ("play_target", "playAction")):
        target = raw.get(field)
        if type(target) in (str, int) and str(target).strip():
            item[role] = {"contentTarget": str(target)}
    for key in ("playAction", "displayAction"):
        value = raw.get(key)
        if isinstance(value, dict) and (isinstance(value.get("contentTarget"), str) or value.get("preview") is True):
            item[key] = {k: v for k, v in value.items() if k in ("contentTarget", "preview")}
    if "display_target" in raw or "play_target" in raw:
        item["explicitActions"] = True
    art = raw.get("artwork") or {}
    for key in adapters.ART:
        name = art.get(key) or raw.get(key)
        if key == "card":
            name = name or art.get("poster")
            if art.get("poster"):
                item.setdefault("shape", "poster")
        if key == "largeCard":
            name = name or art.get("large_card")
        if not isinstance(name, str) or not name.strip():
            continue
        try:
            if urlsplit(name).scheme == "https":
                adapters.endpoint(name)
                item[key] = name
            elif local and not any(c in name for c in "/\\:\x00"):
                path = root / name
                if (path.parent == root and path.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp")
                        and path.is_file() and path.resolve() == path):
                    item[key] = path.as_uri() + "?v=" + str(path.stat().st_mtime_ns)
        except (ValueError, OSError):
            continue  # An optional image can be missing while the rest of the row is usable.
    return item


def feed(root, definition, fetch):
    request = definition["request"]
    local = "file" in request
    raw = adapters.read(root / request["file"]) if local else fetch(request["url"])
    doc = map_items(raw, definition["mapping"]) if "mapping" in definition else raw
    if isinstance(doc, list):
        doc = {"items": doc}
    if not isinstance(doc, dict):
        raise ValueError("Invalid shelf")

    def items(rows):
        if not isinstance(rows, list):
            raise ValueError("Expected an array of items")
        for row in rows:
            try:
                item = normalize(row, root, local)
            except (ValueError, AttributeError, TypeError):
                continue
            if item["id"].strip():
                yield item

    result = {k: doc[k] for k in ("kind", "mediaType", "style") if k in doc}
    result["source"] = "custom"
    if "sections" in doc:
        result["sections"] = [{**{k: group[k] for k in ("id", "title") if k in group},
                               "items": list(items(group["items"][:32]))}
                              for group in doc["sections"][:32]]
    else:
        result["items"] = list(items(doc["items"][:128]))
    return result
