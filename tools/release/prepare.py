"""Validate a tag and reproduce the same version commit in build and publish."""
import json
import os
from pathlib import Path
import re
import subprocess

from notes import git, version


def prepare(tag, pushed):
    match = re.fullmatch(r"v((?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2})(?:-((?:beta|rc)\.[1-9]\d{0,5}))?", tag)
    if not match:
        raise SystemExit("Expected vX.Y.Z, vX.Y.Z-beta.N or vX.Y.Z-rc.N")
    base, channel = match.groups()
    path = Path("app/appinfo.json")
    original = path.read_text(encoding="utf-8")
    current = json.loads(original)["version"]
    tags = git("tag", "--list", "v*")
    if pushed:
        if current != base or git("rev-parse", tag + "^{commit}") != git("rev-parse", "HEAD"):
            raise SystemExit("Pushed tag must match the checkout and appinfo.json")
    elif tag in tags:
        raise SystemExit("Tag already exists")
    latest = max((version(t) for t in tags if t != tag), default=())
    if version(tag) <= latest or version("v" + base) < version("v" + current):
        raise SystemExit("Release must advance existing tags and cannot lower the app version")
    if current != base:
        # webOS accepts only three fields. The channel lives in the update manifest.
        updated = original.replace(f'"version": "{current}"', f'"version": "{base}"')
        if json.loads(updated)["version"] != base:
            raise SystemExit("Cannot update appinfo.json")
        path.write_text(updated, encoding="utf-8", newline="\n")
        stamp = os.environ.get("VERSION_DATE") or git("show", "-s", "--format=%cI")[0]
        subprocess.run(["git", "-c", "user.name=github-actions[bot]", "-c",
                        "user.email=41898282+github-actions[bot]@users.noreply.github.com",
                        "commit", "-m", f"chore(release): prepare {tag}", "--", str(path)],
                       env=dict(os.environ, GIT_AUTHOR_DATE=stamp, GIT_COMMITTER_DATE=stamp), check=True)
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as out:
        print("TVOS_SUITE_PRERELEASE=" + (channel or ""), file=out)


if __name__ == "__main__":
    prepare(os.environ["RELEASE_TAG"], os.environ["GITHUB_EVENT_NAME"] == "push")
