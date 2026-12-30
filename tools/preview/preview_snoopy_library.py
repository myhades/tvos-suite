"""Qt facade for the shared Snoopy asset library."""
from contextlib import contextmanager
import logging
from pathlib import Path
import threading

from PyQt5.QtCore import QObject, QLockFile, QStandardPaths, pyqtProperty, pyqtSignal, pyqtSlot
from snoopy.library import (GROUPS, PACKAGE_KEYS, assets, discard_render_cache, install, install_error,
                            package_state, playable_movies, ready, remove)
from snoopy.schedule import SelectionHistory, SnoopySchedule


@contextmanager
def writer(cache,stop,name="writer"):
    lock = QLockFile(str(cache/f".{name}.lock"))
    lock.setStaleLockTime(0)
    while not lock.tryLock(0):
        if lock.error() != QLockFile.LockFailedError:
            raise OSError("Unable to lock the screen saver cache")
        if stop.wait(.1):
            raise InterruptedError
    try:
        if stop.is_set():
            raise InterruptedError
        yield
    finally:
        lock.unlock()


class SnoopyPreview(QObject):
    stillReady = pyqtSignal(str, str)
    progressChanged = pyqtSignal()
    libraryChanged = pyqtSignal()
    removalFinished = pyqtSignal(str,str)
    failed = pyqtSignal(str,str)
    update = pyqtSignal(str,object,int,str)

    def __init__(self,cache):
        super().__init__()
        self.cache = cache.resolve()/"snoopy-2.1-library"
        self.jobs = {}
        self.percents = {}
        self.removing = set()
        self.scene_history = SelectionHistory()
        self.planned = None
        self.still_id = ""
        for key in PACKAGE_KEYS:
            discard_render_cache(self.cache, key)
        self.removalFinished.connect(self._removal_finished)
        self.update.connect(self._updated)

    @pyqtProperty("QVariantMap", notify=progressChanged)
    def percentages(self):
        return dict(self.percents)

    @pyqtProperty(bool, notify=libraryChanged)
    def installed(self):
        return "base" not in self.removing and ready(self.cache,"base")

    @pyqtSlot(str, result="QVariantMap")
    def packageInfo(self, key):
        if key not in PACKAGE_KEYS:
            return {}
        return package_state(self.cache, key, key in self.jobs, key in self.removing or "base" in self.removing)

    @pyqtSlot(str, str, str)
    def requestStill(self, key, aerial, environment):
        self.still_id = key
        self.planned = None

        def prepare():
            from PyQt5.QtCore import QBuffer, QIODevice, QUrl
            from PyQt5.QtGui import QImage, QPainter
            from contextlib import closing
            from snoopy.renderer import YardPlayback, pictures
            import preview_snoopy_raster
            import av
            import json
            try:
                if aerial:
                    with av.open(QUrl(aerial).toLocalFile()) as video:
                        frame = next(video.decode(video=0)).reformat(320,180,format="rgb24")
                        data = frame.to_ndarray()
                        image = QImage(data.data,320,180,int(data.strides[0]),QImage.Format_RGB888)
                else:
                    plan = self.schedule()
                    plan.environment = json.loads(environment)
                    scene = plan.reserve()
                    if self.still_id != key:
                        return
                    self.planned = (key, plan)
                    yard = YardPlayback(scene.base,320,180,preview_snoopy_raster)
                    image = QImage(320,180,QImage.Format_RGB32)
                    with closing(pictures(scene,yard)) as frames:
                        first = next(frames)
                        painter = QPainter(image)
                        try:
                            first.paint(painter)
                        finally:
                            painter.end()
                buf = QBuffer()
                buf.open(QIODevice.WriteOnly)
                if image.save(buf,"JPEG",86) and self.still_id == key:
                    self.stillReady.emit(key,"data:image/jpeg;base64,"+bytes(buf.data().toBase64()).decode())
            except Exception:
                logging.exception("Could not prepare screen saver still")
        threading.Thread(target=prepare,daemon=True).start()

    def take_schedule(self, key):
        self.still_id = ""
        planned, self.planned = self.planned, None
        if planned and planned[0] == key:
            return planned[1]
        return self.schedule()

    def schedule(self, clock=None, rng=None):
        # Both renderer workers use the same decisions, including transitions.
        return SnoopySchedule(assets(self.cache,"base"), lambda: playable_movies(self.cache),
                              self.scene_history, clock, rng)

    def scenes(self, clock=None, rng=None):
        return self.schedule(clock, rng).scenes()

    def _start(self,key):
        job=threading.Event()
        self.jobs[key]=job
        self.percents[key]=0
        def run():
            previous=-1
            def progress(value):
                nonlocal previous
                if previous!=value:
                    previous=value
                    self.update.emit(key,job,value,"")
            try:
                archive = Path(QStandardPaths.writableLocation(QStandardPaths.DownloadLocation))/"Snoopy-AssetPack-2.1.zip"
                install(self.cache, key, job, progress, writer, archive)
                self.update.emit(key,job,100,"")
            except InterruptedError:
                pass
            except Exception as exc:
                logging.exception("Unable to install Snoopy package %s", key)
                self.update.emit(key, job, -1, install_error(exc))
        threading.Thread(target=run,daemon=True).start()
        self.libraryChanged.emit()
        self.progressChanged.emit()

    @pyqtSlot(str,object,int,str)
    def _updated(self,key,job,percent,error):
        if self.jobs.get(key) is not job:
            return
        self.percents[key]=percent
        if error or percent==100:
            del self.jobs[key]
            self.libraryChanged.emit()
            if error:
                self.failed.emit(key,error)
        self.progressChanged.emit()

    @pyqtSlot(str)
    def startPackage(self,key):
        if key not in PACKAGE_KEYS or key in self.jobs or key in self.removing or "base" in self.removing:
            return
        if (key == "base" or self.installed) and not self.packageInfo(key)["ready"]:
            self._start(key)

    @pyqtSlot(str)
    def cancelPackage(self,key):
        job = self.jobs.pop(key,None)
        if job:
            job.set()
            self.percents.pop(key,None)
            self.libraryChanged.emit()
            self.progressChanged.emit()

    @pyqtSlot(str)
    def deletePackage(self,key):
        self.still_id = ""
        self.planned = None
        if key not in PACKAGE_KEYS or key in self.removing or key in self.jobs or "base" in self.removing:
            return
        self.removing.add(key)
        if key == "base":
            for group in GROUPS:
                self.cancelPackage(group)
        self.libraryChanged.emit()
        def run():
            try:
                with writer(self.cache,threading.Event()):
                    remove(self.cache, key)
                self.removalFinished.emit(key,"")
            except OSError as error:
                logging.exception("Unable to delete Snoopy package %s", key)
                self.removalFinished.emit(key,str(error))
        threading.Thread(target=run,daemon=True).start()

    @pyqtSlot(str,str)
    def _removal_finished(self,key,error):
        self.removing.discard(key)
        self.libraryChanged.emit()

    @pyqtSlot()
    def shutdown(self):
        for job in self.jobs.values():
            job.set()

