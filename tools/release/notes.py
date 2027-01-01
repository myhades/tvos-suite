"""Compose GitHub release notes from reachable version tags and commit subjects."""
import os
import re
import subprocess


def git(*args):
    return subprocess.check_output(["git", *args], encoding="utf-8").splitlines()


def previous_tag(tag, tags):
    def version(name):
        match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)(?:-(beta|rc)\.(\d+))?", name)
        if not match:
            return ()
        major, minor, patch, stage, number = match.groups()
        return int(major), int(minor), int(patch), ("beta", "rc", None).index(stage), int(number or 0)

    # Stable releases include changes since the last stable, even after an RC.
    return max((t for t in tags if ("-" in tag or "-" not in t)
                and () < version(t) < version(tag)), key=version, default="")


def render(tag, repo, notice="", override=""):
    if override.strip():
        return override.strip()
    previous = previous_tag(tag, git("tag", "--merged", "HEAD", "--list", "v*"))
    groups = {"New": [], "Fixes": [], "Maintenance": []}
    for subject in git("log", "--reverse", "--no-merges", "--format=%s",
                       previous + "..HEAD" if previous else "HEAD"):
        if subject.startswith(("chore(release)", "Update release package manifests")):
            continue
        kind = re.split(r"[(:!]", subject, maxsplit=1)[0]
        group = {"feat": "New", "fix": "Fixes"}.get(kind, "Maintenance")
        groups[group].append("- " + subject)
    parts = [notice.strip()] if notice.strip() else []
    for title, items in groups.items():
        if items:
            parts.append("## " + title + "\n\n" + "\n".join(items))
    if previous:
        parts.append(f"**Full Changelog**: https://github.com/{repo}/compare/{previous}...{tag}")
    return "\n\n".join(parts)


if __name__ == "__main__":
    print(render(os.environ["RELEASE_TAG"], os.environ["GITHUB_REPOSITORY"],
                 os.getenv("RELEASE_NOTICE", ""), os.getenv("RELEASE_NOTES", "")))
