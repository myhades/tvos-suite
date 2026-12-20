"""Loopback transport for the installed webOS Snoopy library and live player."""
from argparse import ArgumentParser
from collections import deque
from contextlib import contextmanager
import fcntl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import logging
from pathlib import Path
from secrets import token_urlsafe
import threading
import time
from urllib.parse import parse_qs, urlsplit

from . import library, webos_media, webos_plane
from .schedule import SelectionHistory, SnoopySchedule
from .webos_playback import Playback


DEFAULT_CACHE = Path("/media/internal/.tvos-suite/screensavers/snoopy-2.1-library")
PORT = 17463


@contextmanager
def writer(cache, stop):
    with (cache/".writer").open("a") as lock:
        while not stop.is_set():
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                stop.wait(.1)
        if stop.is_set():
            raise InterruptedError
        yield


class SaverService:
    def __init__(self, cache):
        self.cache = cache
        self.cache.mkdir(parents=True, exist_ok=True)
        self.lock = threading.RLock()
        self.jobs = {}
        self.percentages = {}
        self.removing = set()
        self.events = deque(maxlen=20)
        self.history = SelectionHistory()
        self.event_seq = 0
        self.revision = 0
        self.snapshot = None
        self.playback = None
        self.last_exit = None
        self.catalog_stamp = None

    def status(self, since):
        with self.lock:
            try:
                stamp = library.CATALOG.stat().st_mtime_ns
            except OSError:
                stamp = 0
            if stamp != self.catalog_stamp:
                self.catalog_stamp = stamp
                self.changed()
            if self.snapshot is None:
                index = library.current()
                self.snapshot = {key: library.package_state(self.cache, key, key in self.jobs,
                                 key in self.removing or "base" in self.removing, index) for key in library.PACKAGE_KEYS}
            return dict(packages=self.snapshot, percentages=dict(self.percentages),
                        revision=self.revision, event=self.event_seq, lastExit=self.last_exit,
                        events=[event for event in self.events if event["seq"] > since])

    def changed(self):
        self.snapshot = None
        self.revision += 1

    def event(self, kind, key, error=""):
        self.event_seq += 1
        self.events.append(dict(seq=self.event_seq, kind=kind, key=key, error=error))

    def command(self, action, key):
        if key not in library.PACKAGE_KEYS or action not in ("download", "cancel", "delete"):
            raise ValueError("Invalid download request")
        with self.lock:
            if action == "cancel":
                if key in self.jobs:
                    self.jobs[key].set()
                return
            if key in self.jobs or key in self.removing or "base" in self.removing:
                return
            if action == "download":
                if library.ready(self.cache, key):
                    return
                stop = threading.Event()
                self.jobs[key] = stop
                self.percentages[key] = 0
                self.changed()
                threading.Thread(target=self.download, args=(key, stop), daemon=True).start()
            else:
                self.removing.add(key)
                if key == "base":
                    for job in self.jobs.values():
                        job.set()
                    if self.playback:
                        self.playback.close()
                self.changed()
                threading.Thread(target=self.delete, args=(key,), daemon=True).start()

    def download(self, key, stop):
        def progress(value):
            with self.lock:
                if self.percentages[key] != value:
                    self.percentages[key] = value
                    self.changed()

        error = ""
        try:
            library.install(self.cache, key, stop, progress, writer)
        except InterruptedError:
            pass
        except Exception as exc:
            logging.exception("Snoopy download failed for %s", key)
            error = library.install_error(exc)
        finally:
            with self.lock:
                self.jobs.pop(key)
                self.percentages.pop(key)
                self.changed()
                if error and not stop.is_set():
                    self.event("failed", key, error)

    def delete(self, key):
        error = ""
        try:
            with writer(self.cache, threading.Event()):
                library.remove(self.cache, key)
        except OSError:
            logging.exception("Snoopy deletion failed for %s", key)
            error = "Try again later."
        finally:
            with self.lock:
                self.removing.discard(key)
                self.changed()
                self.event("removed", key, error)

    def start(self, volume, environment=None, hybrid=False):
        if volume not in (0, .25, 1):
            raise ValueError("Invalid sound level")
        with self.lock:
            if "base" in self.removing or not library.ready(self.cache, "base"):
                raise ValueError("Download the base scenes for “Snoopy” first.")
            webos_media.library()
            if self.playback:
                self.playback.close()
            scenes = SnoopySchedule(library.assets(self.cache, "base"),
                                    lambda: library.playable_movies(self.cache), self.history, environment=environment)
            self.playback = Playback(token_urlsafe(18), scenes.scenes(), volume, hybrid=hybrid)
            self.playback.schedule = scenes
            return self.playback.token

    def session(self, token):
        with self.lock:
            current = self.playback
            if not current or current.token != token or current.expired():
                return None
            return current


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def respond(self, payload, status=200, mime="application/json"):
        if mime == "application/json":
            payload = json.dumps(payload).encode()
        try:
            self.send_response(status)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", len(payload))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass

    def do_GET(self):
        request = urlsplit(self.path)
        query = parse_qs(request.query)
        state = self.server.state
        if request.path == "/status":
            cursor = query.get("after", ["0"])[0]
            self.respond(state.status(int(cursor) if cursor.isdecimal() and len(cursor) < 12 else 0))
        elif request.path in ("/play", "/frame", "/exit-frame"):
            session = state.session(query.get("id", [""])[0])
            if not session:
                self.respond({}, 404)
                return
            if request.path == "/play":
                session.last_read = time.monotonic()
                self.respond(dict(ready=bool(session.latest), ended=session.quit.is_set(), error=session.error,
                                  yard=session.yard_path, hold=session.hold_ready,
                                  live=session.yard_position is not None and not session.holding))
            elif request.path == "/exit-frame":
                frame = webos_plane.exit_frame(session)
                if frame:
                    self.respond(frame, mime="image/jpeg")
                else:
                    self.respond({}, 404)
            elif session.latest:
                session.last_read = time.monotonic()
                self.respond(session.latest, mime="image/jpeg")
            else:
                self.respond({}, 404)
        else:
            self.respond({}, 404)

    def do_POST(self):
        # The custom header prevents browser form and cross-origin requests.
        if self.headers.get("X-Suite-Saver") != "1":
            self.respond({}, 403)
            return
        state = self.server.state
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size < 2048:
                raise ValueError("Invalid request")
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict):
                raise ValueError("Invalid request")
            if self.path == "/start":
                self.respond(dict(id=state.start(data.get("volume"), data.get("environment"), data.get("hybrid") is True)))
                return
            if self.path == "/environment":
                session = state.session(data.get("id"))
                if session:
                    session.schedule.environment = data.get("environment")
            elif self.path == "/sound":
                session = state.session(data.get("id"))
                if session:
                    session.set_sound(data.get("enabled"), data.get("revision"))
            elif self.path == "/stop":
                with state.lock:
                    session = state.playback
                    if session and session.token == data.get("id"):
                        state.last_exit = dict(reason=str(data.get("reason", "closed"))[:40],
                                               frame=session.playhead, expired=session.expired(),
                                               error=session.error, time=int(time.time()))
                        session.close()
            elif self.path == "/package":
                state.command(data.get("action"), data.get("key"))
            else:
                self.respond({}, 404)
                return
            self.respond({})
        except (TypeError, ValueError) as error:
            self.respond(dict(error=str(error)), 400)
        except OSError:
            logging.exception("Snoopy service request failed")
            self.respond(dict(error="Snoopy is unavailable"), 503)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT_CACHE)
    parser.add_argument("--port", type=int, default=PORT)
    args = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    server.timeout = 1
    server.state = SaverService(args.cache)
    server.serve_forever()


if __name__ == "__main__":
    main()

