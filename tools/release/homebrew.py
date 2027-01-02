"""Generate Homebrew downloads, the single-app catalog and the apps-repo submission."""

import hashlib
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]


NON_FREE_ASSETS = (
    "Includes proprietary fonts, SF Symbols, app artwork, navigation sounds and an Apple aerial video."
)


TRACKING = (
    "If you opt in, tvOS Suite sends diagnostic reports. Full Analytics may include app names and usage times."
)
FEATURES = {"NonFreeAssets": NON_FREE_ASSETS, "Tracking": TRACKING}
COMPATIBILITY = (
    "Requires a rooted TV running webOS TV 25 or later, Homebrew Channel and the system QML runner. "
    "If Home Chooser is installed, select tvOS Suite in Home Chooser. Remote shortcuts, Control Center "
    "and the App Switcher are unavailable while Home Chooser is installed."
)


def icon_url(repo, ref):
    return f"https://raw.githubusercontent.com/{repo}/{ref}/assets/ui/launcher/app-icon-large.png"


def submission(dist, repo, app_id, title, description):
    # This file goes in apps-repo/packages, separate from the download manifest.
    latest = f"https://github.com/{repo}/releases/latest/download"
    features = "\n".join(f"  {key}: {json.dumps(value)}" for key, value in FEATURES.items())
    packages = dist / "packages"
    packages.mkdir(exist_ok=True)
    (packages / f"{app_id}.yml").write_text(f"""title: {json.dumps(title)}
iconUri: {icon_url(repo, "main")}
manifestUrl: {latest}/{app_id}.manifest.json
category: launcher
pool: main
antiFeatures:
{features}
description: |
  {description}

  {COMPATIBILITY}

  Open tvOS Suite to finish setup. Use Software Updates in tvOS Suite to install updates.
  Backups remain on the TV after you remove the app.
""", encoding="utf-8")


def build(ipk, repo):
    info = json.loads((ROOT / "app/appinfo.json").read_bytes())
    app_id, version = info["id"], info["version"]
    if ipk.name != f"{app_id}_{version}_all.ipk":
        raise ValueError("IPK does not match appinfo.json")
    dist = ipk.parent
    suffix = os.environ.get("TVOS_SUITE_PRERELEASE")
    tag = f"v{version}" + ("-" + suffix if suffix else "")
    url = f"https://github.com/{repo}/releases/download/{tag}"
    desc = "A customizable Home Screen for webOS TV with profiles, screen savers and quick access to your apps."
    with ipk.open("rb") as package:
        sha256 = hashlib.file_digest(package, "sha256").hexdigest()
    manifest = {
        "id": app_id, "version": version, "type": info["type"], "title": info["title"],
        "appDescription": desc, "iconUri": icon_url(repo, tag),
        "sourceUrl": f"https://github.com/{repo}", "rootRequired": True,
        "ipkUrl": f"{url}/{ipk.name}", "ipkHash": {"sha256": sha256}, "ipkSize": ipk.stat().st_size,
    }
    catalog = {
        "paging": {"page": 1, "count": 1, "maxPage": 1, "itemsTotal": 1},
        "packages": [{
            "id": app_id, "title": info["title"], "shortDescription": desc,
            "category": "launcher", "antiFeatures": FEATURES,
            "fullDescriptionUrl": f"{url}/description.html", "iconUri": manifest["iconUri"], "manifest": manifest,
        }],
    }
    for name, data in [("repo.json", catalog), (f"{app_id}.manifest.json", manifest)]:
        (dist / name).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    submission(dist, repo, app_id, "tvOS Suite", desc)
    (dist / "description.html").write_text(f"""<h1>tvos-suite {version}</h1>
<p>{desc}</p>
<p>{COMPATIBILITY}</p>
<p>Open tvOS Suite to finish setup. Use Software Updates in tvOS Suite to install updates.
Backups remain on the TV after you remove the app.</p>
<p>{TRACKING}</p>
<p>{NON_FREE_ASSETS}</p>
<p>This product uses the TMDB API but is not endorsed or certified by TMDB. Not affiliated with LG or Apple.</p>
""", encoding="utf-8")


if __name__ == "__main__":
    build(Path(sys.argv[1]), os.environ.get("REPO", "myhades/tvos-suite"))
