"""Desktop playback uses a single PTS-driven 1080p texture for Home and glass."""
from itertools import chain
import json
import logging
import os
from pathlib import Path
import queue
import re
import subprocess
import sys
import threading
import time

from PyQt5.QtCore import QObject, QTimer, Qt, QUrl, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt5.QtGui import QImage
from PyQt5.QtQuick import QQuickFramebufferObject

from preview_paths import CACHE
from preview_shelf_audio import Track, pcm
from preview_shelf_gpu import ShelfRenderer
from shelf import provider_apple as provider

VIDEO = CACHE / "apple-previews"


def flatten(path):
    # The desktop libavformat build stalls on fragmented embedded caption tracks.
    # Stream-copy locally before publication. No network protocols or re-encoding.
    dest = path.with_name("video.mp4")
    try:
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-protocol_whitelist", "file",
                        "-f", "mov", "-i", str(path), "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy", str(dest)],
                       check=True, timeout=30, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except subprocess.SubprocessError as error:
        raise ValueError("Unable to prepare cached preview") from error
    return dest


class ShelfCache(QObject):
    changed = pyqtSignal()
    published = pyqtSignal(dict)

    def __init__(self, app, snapshot):
        super().__init__(app)
        self.data = {}
        self.stop = threading.Event()
        self.published.connect(self.accept, Qt.QueuedConnection)
        app.aboutToQuit.connect(self.stop.set)
        region = snapshot.get("region") or "US"
        language = snapshot.get("language") or "en"
        self.index = VIDEO / "feed.json"
        self.context = [region, language, 3]
        try:
            last = json.loads(self.index.read_text(encoding="utf-8"))
            if last["context"] == self.context and time.time()-self.index.stat().st_mtime < 7*86400:
                self.data = last["data"]
                if time.time()-self.index.stat().st_mtime < 21600 and all(
                        i.get("preview") and i.get("backdrop") and all(Path(QUrl(i[k]).toLocalFile()).is_file() for k in ("preview", "backdrop", "logo") if k in i)
                        for i in self.data["com.apple.appletv"]["items"]):
                    return
        except (OSError, ValueError, TypeError, KeyError):
            self.data = {}
        threading.Thread(target=self.refresh, daemon=True).start()

    def refresh(self):
        try:
            provider.refresh(VIDEO, *self.context[:2], lambda feed: self.published.emit({provider.APP: feed}), self.stop, flatten)
        except Exception:
            logging.exception("Top Shelf refresh failed")

    @pyqtSlot(dict)
    def accept(self, data):
        self.data = data
        self.changed.emit()
        try:
            tmp = self.index.with_suffix(".tmp")
            tmp.write_text(json.dumps(dict(context=self.context, data=data)))
            os.replace(tmp, self.index)
        except OSError:
            logging.warning("Could not save preview index")

    @pyqtProperty("QVariantMap", notify=changed)
    def feeds(self):
        return self.data


DIRECT = True

def open_video(path):
    import av
    options = dict(format="mov", options={"protocol_whitelist": "file"})
    if sys.platform == "win32":
        from av.codec.hwaccel import HWAccel
        for device in (("cuda", "d3d11va", "dxva2") if DIRECT else ("d3d11va", "dxva2")):
            try:
                stream = av.open(str(path), hwaccel=HWAccel(device, allow_software_fallback=False, is_hw_owned=device == "cuda"), **options)
                if stream.streams.video[0].codec_context.is_hwaccel:
                    return stream
                stream.close()
            except (ValueError, RuntimeError, av.error.FFmpegError):
                continue
        logging.warning("Top Shelf hardware decoding unavailable")
    return av.open(str(path), **options)


def decode(path, media_id, frames, stop):
    def push(item):
        while not stop.is_set():
            try:
                frames.put(item, timeout=.1)
                return True
            except queue.Full:
                pass
        return False

    try:
        with open_video(path) as container:
            video = container.streams.video[0]
            frames_in = container.decode(video=0)
            initial = next(frames_in, None)
            if initial is None or stop.is_set():
                return
            first = initial.time
            audio = None
            if container.streams.audio:
                audio = pcm(path, stop, first)
            elif re.fullmatch(r"umc[.]cmc[.][a-z0-9]+", media_id):
                for ext in (".m4a", ".wav", ".aac", ".mp4"):
                    companion = CACHE / "shelf-audio" / (media_id + ext)
                    if companion.is_file():
                        audio = pcm(companion, stop)
                        break
            if audio and not push(("audio", audio, float(video.duration*video.time_base)
                                   if video.duration else 90.0)):
                return
            for frame in chain((initial,), frames_in):
                if (frame.width, frame.height) != (1920, 1080) or stop.is_set():
                    break
                if frame.format.name == "cuda" and len(frame.planes) == 2:
                    image = frame
                else:
                    rgb = frame.reformat(format="bgra").planes[0]
                    image = QImage(rgb, 1920, 1080, rgb.line_size, QImage.Format_RGB32).copy()
                if not push((frame.time-first, image)):
                    break
    except Exception:
        logging.exception("Could not decode cached preview")
    finally:
        push(None)


class ShelfVideo(QQuickFramebufferObject):
    interopFailed = pyqtSignal()
    readyChanged = pyqtSignal()
    ended = pyqtSignal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.image = None
        self.interopFailed.connect(self.fail, Qt.QueuedConnection)
        self.timer = QTimer(self)
        self.timer.setTimerType(Qt.PreciseTimer)
        self.timer.timeout.connect(self.present)
        self.track = Track()
        self.destroyed.connect(self.track.retire)
        self.stop = threading.Event()
        self.destroyed.connect(self.stop.set)
        self.frames = queue.Queue(3)
        self.next = self.start = self.soundtrack = None

    @pyqtProperty(bool, notify=readyChanged)
    def ready(self):
        return self.image is not None

    @pyqtSlot(bool)
    def setSound(self, enabled):
        self.track.enable(enabled)

    @pyqtSlot(str, str)
    def play(self, url, media_id):
        path = Path(QUrl(url).toLocalFile()).resolve()
        if path.parent != VIDEO.resolve() or not re.fullmatch("[a-f0-9]{64}[.]mp4", path.name):
            self.ended.emit()
            return
        threading.Thread(target=decode, args=(path, media_id, self.frames, self.stop), daemon=True).start()
        self.timer.start(5)

    def present(self):
        if self.next is None:
            try:
                self.next = self.frames.get_nowait()
            except queue.Empty:
                self.timer.start(5)
                return
            if self.next is not None and self.next[0] == "audio":
                self.soundtrack, self.next = self.next, None
                return
            if self.next is None:
                self.track.enable(False)
                self.timer.stop()
                self.ended.emit()
                return
        now = time.monotonic()
        if self.start is None:
            self.start = now
            if self.soundtrack:
                self.start = self.track.attach(self.soundtrack[1], self.soundtrack[2]) or now
                now = time.monotonic()
                self.soundtrack = None
        delay = self.start + self.next[0] - now
        if delay > .001:
            self.timer.start(max(1, round(delay*1000)))
            return
        first = self.image is None
        self.image = self.next[1]
        self.next = None
        self.update()
        if first:
            self.readyChanged.emit()
        self.timer.start(2)

    def createRenderer(self):
        return ShelfRenderer()

    @pyqtSlot()
    def fail(self):
        global DIRECT
        DIRECT = False
        self.stop.set()
        self.timer.stop()
        self.track.enable(False)
        self.ended.emit()
