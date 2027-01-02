"""Desktop onboarding uses the same archives and TLS receiver as webOS, in a separate profile."""
import json
import os
import sqlite3
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path

from PyQt5.QtCore import QObject, QProcess, pyqtSignal, pyqtSlot

from launcher_service import LauncherService
from maintenance import backup_archive, user_data
from maintenance.sharing import SetupShare
from preview_paths import REOPEN_PROFILE


class PreviewSetupService(QObject):
    shared = pyqtSignal(bool, "QVariantMap", arguments=["enabled", "details"])
    listening = pyqtSignal(str, str, arguments=["address", "host"])
    verified = pyqtSignal(str, arguments=["result"])
    imported = pyqtSignal(bool, arguments=["ok"])

    def __init__(self, directory, app, backups=None):
        super().__init__(app)
        self.directory = directory
        self.DATA = directory / "data"
        self.LIBRARY = directory / "tvos_suite"
        self.backups = backups or self.LIBRARY / "backups"
        self.backups.mkdir(parents=True, exist_ok=True)
        self.worker = ThreadPoolExecutor(max_workers=1)
        self.stage = None
        self.document = None
        self.receiver = None
        self.setup_share = SetupShare()
        self.imported.connect(self._restart_on_success)
        app.aboutToQuit.connect(self.close)

    @pyqtSlot(bool, bool)
    def share(self, enabled, renew):
        self.shared.emit(enabled, self.setup_share.update("127.0.0.1", self.LIBRARY.resolve(), enabled, renew))

    def close(self):
        self.setup_share.close()
        self.worker.shutdown(wait=True)
        self.discard()
        self.stop_receiver()

    def stop_receiver(self):
        if self.receiver:
            self.receiver.close()
            self.receiver = None

    @pyqtSlot(result=bool)
    def is_paired(self):
        # The bridge commits the token only after HA sends its first catalog.
        # Don't start a listener or expose credentials just to choose a page.
        try:
            state = json.loads((self.DATA / "companion/device.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return False
        return isinstance(state, dict) and bool(state.get("token"))

    @pyqtSlot()
    def prepare_receiver(self):
        # The first TLS identity can take longer to generate than the page turn.
        self.worker.submit(self._start_receiver)

    def _start_receiver(self):
        try:
            address = self.listen()
            host = self.receiver.begin_pairing()
        except OSError:
            address = host = ""
        self.listening.emit(address, host)

    @pyqtSlot()
    def cancel_pairing(self):
        self.worker.submit(self.end_pairing)

    def end_pairing(self):
        if self.receiver:
            self.receiver.end_pairing()

    def _finish_receiver(self):
        address = self.listen()
        self.end_pairing()
        self.listening.emit(address, "")

    def resume(self):
        return self.listen()

    def listen(self):
        if not self.receiver:
            self.receiver = LauncherService(self.DATA / "companion", "tvOS Suite Preview", ui_port=0)
        self.receiver.library = self.LIBRARY.resolve()
        if hasattr(self, "library_changed"):
            self.receiver.library_changed = self.library_changed
        return f"http://127.0.0.1:{self.receiver.local_port}"

    @pyqtSlot(result="QStringList")
    def scan(self):
        files = backup_archive.backups(self.backups)
        local = self.LIBRARY / "backups"
        if local != self.backups and local.is_dir():
            files = sorted(set(files + backup_archive.backups(local)), reverse=True)
        return files

    @staticmethod
    def require(condition, error):
        if not condition:
            raise ValueError(error)

    @staticmethod
    def atomic(path, content):
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
            tmp = Path(out.name)
            try:
                out.write(content)
                out.close()
                tmp.replace(path)
            finally:
                tmp.unlink(missing_ok=True)

    @pyqtSlot(str, str)
    def verify(self, name, password):
        self.worker.submit(self._verify, name, password)

    def discard(self):
        self.document = None
        if self.stage:
            self.stage.cleanup()
            self.stage = None

    def _verify(self, name, password):
        self.discard()
        try:
            self.require(name in self.scan(), "Missing backup")
            path = self.LIBRARY / "backups" / name
            if not path.is_file():
                path = self.backups / name
            self.DATA.mkdir(parents=True, exist_ok=True)
            self.LIBRARY.mkdir(parents=True, exist_ok=True)
            self.stage = tempfile.TemporaryDirectory(dir=self.LIBRARY)
            with path.open("rb") as stream:
                doc = backup_archive.unpack(stream, password, Path(self.stage.name))
            user_data.validate(self, doc)
            self.document = doc
        except backup_archive.AuthenticationError:
            self.discard()
            self.verified.emit("password")
        except Exception:
            self.discard()
            self.verified.emit("invalid")
        else:
            self.verified.emit("ready")

    @pyqtSlot("QVariantMap", result=bool)
    def finish(self, choices):
        self.worker.submit(self._finish_receiver)
        database = self.directory / "state" / "Databases" / user_data.DB.name
        try:
            with closing(sqlite3.connect(database.as_uri() + "?mode=rw", uri=True)) as db, db:
                user_data.apply_setup(db, choices)
        except sqlite3.Error:
            return False
        return True

    @pyqtSlot()
    def apply(self):
        self.worker.submit(self._apply)

    def _apply(self):
        try:
            self.stop_receiver()
            db = self.directory / "state" / "Databases" / user_data.DB.name
            user_data.restore(self, self.document, db)
        except Exception:
            self.imported.emit(False)
        else:
            self.imported.emit(True)
        finally:
            self.discard()

    @pyqtSlot(bool)
    def _restart_on_success(self, ok):
        if not ok:
            return
        if os.environ.get("TVOS_SUITE_RESET_DEMO"):
            self.parent().exit(REOPEN_PROFILE)
            return
        args = [str(Path(__file__).with_name("preview.py")), "--restored-setup", "--windowed"]
        if QProcess.startDetached(sys.executable, args):
            self.parent().quit()
        else:
            self.imported.emit(False)
