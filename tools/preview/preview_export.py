"""Read the launcher's visual assets and saved state on webOS, streaming an archive to stdout."""
import hashlib
import io
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tarfile

ROOT = Path("/var/lib/tvos-suite")
APP_ID = "io.github.myhades.tvossuite"


def settings(service, payload):
    with subprocess.Popen(["luna-send", "-w", "4000", "-n", "1", "luna://" + service, json.dumps(payload)],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        proc.wait(timeout=6)
        result = json.load(proc.stdout)
        if not result.get("returnValue"):
            raise RuntimeError("Cannot read TV settings from " + service)
        return result


def device_snapshot():
    data = {}
    for key, method in (("networkStatus", "getStatus"), ("networkInfo", "getinfo")):
        try:
            data[key] = settings("com.webos.service.connectionmanager/" + method, {})
        except (RuntimeError, ValueError, OSError, subprocess.TimeoutExpired):
            pass
    data["routes"] = {key: path.read_text() for key, path in
                      (("ipv4", Path("/proc/net/route")), ("ipv6", Path("/proc/net/ipv6_route"))) if path.is_file()}
    try:
        desc = settings("com.webos.settingsservice/getSystemSettingDesc", {"category": "time", "keys": ["sleepTimer"]})
        data["sleepDurations"] = [int(v["value"]) for v in desc["results"][0]["values"]["arrayExt"]
                                  if str(v["value"]).isdigit() and v.get("active", True) and v.get("visible", True)]
    except (RuntimeError, ValueError, KeyError, IndexError, OSError, subprocess.TimeoutExpired):
        pass
    return data


def write_json(archive, name, value):
    data = json.dumps(value, ensure_ascii=False).encode()
    entry = tarfile.TarInfo(name)
    entry.size = len(data)
    archive.addfile(entry, io.BytesIO(data))


def preview_shelves(path):
    return strip_actions(json.loads(path.read_text())["apps"])


def strip_actions(feeds):
    # The desktop only simulates launching. Keep the available buttons, omit private launch arguments.
    for feed in feeds.values():
        groups = feed.get("sections", []) if feed.get("kind") == "sectioned" else [feed]
        for group in groups:
            for item in group.get("items", []):
                for action in ("displayAction", "playAction"):
                    if isinstance(item.get(action), dict):
                        item[action] = {"preview": True}
    return {"version": 1, "apps": feeds}


def export():
    db_name = hashlib.md5(b"tvos-suite").hexdigest() + ".sqlite"
    db_file = Path.home() / ".local/share" / APP_ID / "QML/OfflineStorage/Databases" / db_name
    with sqlite3.connect(db_file.as_uri() + "?mode=ro", uri=True) as db:
        state = {k: json.loads(v) for k, v in db.execute("SELECT k,v FROM kv WHERE k IN "
                 "('order','hidden','seen','prefs','inputInventory','tmdb')")}
    method = "com.webos.settingsservice/getSystemSettings"
    options = settings(method, {"category": "option", "keys": ["smartServiceCountryCode2", "country"]})["settings"]
    language = settings(method, {"keys": ["localeInfo"]})["settings"]["localeInfo"]["locales"]["UI"]
    clock = settings("com.webos.service.systemservice/getPreferences", {"keys": ["timeFormat"]})
    model = {"state": state, "region": options.get("smartServiceCountryCode2") or options.get("country"),
             "language": language, "timeFormat": clock.get("timeFormat", "HH24")}
    model.update(device_snapshot())
    try:
        model["recentApps"] = json.loads(Path("/tmp/tvos-suite-app-frames/tasks.json").read_text())["apps"]
    except (OSError, ValueError, KeyError):
        model["recentApps"] = []
    files = [ROOT / "apps.json"]
    if (ROOT / "profile.json").is_file():
        files.append(ROOT / "profile.json")
    for name in ("appicons", "storeicons"):
        files.extend(p for p in (ROOT / name).rglob("*") if p.is_file() and
                     p.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp", ".svg", ".json"})
    with tarfile.open(fileobj=sys.stdout.buffer, mode="w|gz", compresslevel=2, dereference=True) as out:
        for path in files:
            path.resolve().relative_to(ROOT)
            out.add(path, arcname=path.relative_to(ROOT), recursive=False)
        for icon in Path("/usr/palm/plugins/inputapps/assets/small/light").glob("*.png"):
            if icon.is_file() and not icon.is_symlink():
                out.add(icon, arcname="lg-inputs/light/" + icon.name, recursive=False)
        feed = ROOT / "shelf-content.json"
        if feed.is_file():
            write_json(out, feed.name, preview_shelves(feed))
        write_json(out, "snapshot.json", model)


if __name__ == "__main__":
    export()
