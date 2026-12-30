"""Disposable media and compiled UI files. Never walk manual downloads, photos, icons or optional components."""

import fcntl
import re
import sqlite3
from contextlib import ExitStack, closing

# Keep cache ownership separate from the provider configuration and credentials.
MEDIA_DIRS = (
    "cache/tiles",
    "shelf-tmdb",
    "shelf-covers",
    "spotify-covers",
    "kodi-posters",
    "shelf-videos",
)
INDEXES = ("shelf-images.json", "shelf-content.json")
PREDICATE = "k='tmdb' OR k GLOB 'tmdb:*' OR k GLOB 'nativeShelfMatch:*'"
MOVIE = re.compile(r"[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}")


def owned(root, path):
    return (
        not path.is_symlink()
        and path.resolve() == root.resolve() / path.relative_to(root)
    )


def inventory(tv):
    root = tv.DATA
    yield from tv.qml_cache_files()
    for name in INDEXES:
        path = root / name
        if owned(root, path) and path.is_file():
            yield path
    for name in MEDIA_DIRS:
        folder = root / name
        if owned(root, folder) and folder.is_dir() and not folder.is_mount():
            for path in folder.iterdir():
                if (
                    path.is_file()
                    and not path.is_symlink()
                    and not path.name.endswith(".part")
                ):
                    yield path
    aerial = root / "screensaver/aerials"
    if not owned(root, aerial):
        return
    auto = aerial / "auto"
    if owned(root, auto) and not auto.is_mount():
        for path in auto.glob("*.mov"):
            if MOVIE.fullmatch(path.stem) and not path.is_symlink() and path.is_file():
                yield path
    for path in aerial.glob(".rotation-*.part"):
        if (
            MOVIE.fullmatch(path.name[10:-5])
            and not path.is_symlink()
            and path.is_file()
        ):
            yield path


def size(tv, db_path):
    total = 0
    for path in inventory(tv):
        try:
            total += path.stat().st_size
        except FileNotFoundError:
            pass
    if db_path.is_file():
        with closing(sqlite3.connect(db_path.as_uri() + "?mode=ro", uri=True)) as db:
            total += db.execute(
                "SELECT coalesce(sum(length(cast(v as blob))),0) FROM kv WHERE "
                + PREDICATE
            ).fetchone()[0]
    return total


def clear(tv, db_path):
    root = tv.DATA
    aerial = root / "screensaver/aerials"
    with ExitStack() as stack:
        locks = [root / ".media.lock"]
        if aerial.is_dir():
            locks.append(aerial / ".library.lock")
        for path in locks:
            tv.require(owned(root, path), "Unexpected cache link")
            handle = stack.enter_context(path.open("ab"))
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if db_path.is_file():
            db = stack.enter_context(closing(sqlite3.connect(db_path)))
            with db:
                db.execute("DELETE FROM kv WHERE " + PREDICATE)
        if aerial.is_dir():
            tv.atomic(aerial / "rotation.json", b"{}", 0o644)
        for path in inventory(tv):
            path.unlink(missing_ok=True)
    return size(tv, db_path)
