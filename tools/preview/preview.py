# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["PyQt5==5.15.11", "pygame-ce==2.5.8", "wasmtime==38.0.0", "numpy==2.3.2", "av==19.0.2", "cryptography==51.0.1", "zeroconf==0.154.1"]
# ///
"""Open the working tree's QML against the latest private LG snapshot."""
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys

# Match the TV's GLES text rendering even on Windows, where Qt can use RGB subpixels.
os.environ.setdefault("QSG_DISTANCEFIELD_ANTIALIASING", "gray")

from PyQt5.QtCore import QObject, QProcess, QThread, QTimer, Qt, QUrl, pyqtSignal, pyqtSlot
from PyQt5.QtGui import QGuiApplication, QIcon
from PyQt5.QtQml import QQmlApplicationEngine, qmlRegisterType
from preview_audio import NavigationSounds
from preview_paths import CACHE, ROOT, REOPEN_PROFILE, temporary_workspace

sys.path.insert(0, str(ROOT / "app" / "screensaver"))


class PreviewDoorbell(QObject):
    """Read a local event at button press, so fixtures can change while preview is open."""
    def __init__(self, snapshot, parent=None):
        super().__init__(parent)
        self.snapshot = snapshot

    @pyqtSlot(result="QVariant")
    def readEvent(self):
        fixture = CACHE / "doorbell-event.json"
        if not fixture.is_file():
            return {"name": "", "thumbnail": self.snapshot["doorbellImage"],
                    "stream": self.snapshot["cameraStream"]}
        try:
            if fixture.stat().st_size > 512 * 1024:
                raise ValueError("oversize fixture")
            event = json.loads(fixture.read_text("utf-8-sig"))
            if not isinstance(event, dict) or not all(isinstance(event.get(key, ""), str)
                                                      for key in ("id", "name", "thumbnail")):
                raise ValueError("invalid event")
            stream = event.get("stream", "")
            if not isinstance(stream, str) and not (
                isinstance(stream, dict) and isinstance(stream.get("url"), str)
                and all(isinstance(stream.get(key, ""), str) for key in ("transport", "subscribe"))
            ):
                raise ValueError("invalid event")
            return event
        except (OSError, ValueError):
            print("Cannot read .preview/doorbell-event.json", file=sys.stderr)
            return None


def load_snapshot():
    name = (CACHE / "current.txt").read_text("ascii").strip()
    if not re.fullmatch(r"[0-9a-f]{32}", name):
        raise ValueError("Invalid preview snapshot ID")
    data = CACHE / "snapshots" / name
    model = json.loads((data / "snapshot.json").read_text("utf-8"))
    for group in model["state"].get("tmdb", {}).get("items", {}).values():
        for item in group:
            for field in ("backdrop", "card", "logo"):
                value = item.get(field, "")
                if value.startswith("media/"):
                    media_path = PurePosixPath(value)
                    if ".." in media_path.parts:
                        raise ValueError("Invalid relative media path")
                    # Image.source is a Qt URL; use the same spelling for cache-ready checks.
                    item[field] = QUrl.fromLocalFile(str(CACHE / media_path)).toString()
    feed_path = data / "shelf-content.json"
    if "--shelf-feed" in sys.argv:
        feed_path = Path(sys.argv[sys.argv.index("--shelf-feed") + 1]).resolve(strict=True)
    feeds = {}
    if feed_path.is_file():
        doc = json.loads(feed_path.read_text("utf-8"))
        if doc.get("version") != 1 or not isinstance(doc.get("apps"), dict):
            raise ValueError("Expected a version 1 Top Shelf feed")
        feeds = doc["apps"]
    shelves = CACHE / "custom/shelves/index.json"
    if shelves.is_file():
        model["shelfOverrides"] = {app: feed for app, feed in json.loads(shelves.read_text("utf-8")).items()
                                   if app not in feeds}
        for feed in model["shelfOverrides"].values():
            if feed.get("kind") == "sectioned":
                films = [item for section in feed.get("sections", []) for item in section.get("items", [])]
            else:
                films = feed.get("items", [])
            for film in films:
                for field in ("backdrop", "card", "logo"):
                    if film.get(field) and not film[field].startswith(("https://", "http://", "file:")):
                        asset = (shelves.parent / film[field]).resolve(strict=True)
                        film[field] = QUrl.fromLocalFile(str(asset)).toString()
    # Optional private reference stills for rehearsing the external app handoff.
    model["appFrames"] = {}
    for image in (CACHE / "app-surfaces").glob("*/*.jpg"):
        if image.stem in ("launch", "active"):
            model["appFrames"].setdefault(image.parent.name, {})[image.stem] = image.resolve().as_uri()
    model["shelfFeedFile"] = QUrl.fromLocalFile(str(feed_path)).toString() if feed_path.is_file() else ""
    model.update(id=name, mediaRoot=QUrl.fromLocalFile(str(CACHE / "media")).toString(),
                 dataPath=data.as_uri().removeprefix("file://"), **icon_resources(data))
    return model


def icon_resources(data):
    apps = json.loads((data / "apps.json").read_text("utf-8"))["apps"]
    return {"installed": {app["id"]: app for app in apps}}


class Host(QObject):
    def __init__(self, snapshot_id):
        super().__init__()
        self.snapshot_dir = CACHE / "snapshots" / snapshot_id
        for directory in ('icons', 'profiles'):
            (CACHE / 'custom' / directory).mkdir(parents=True, exist_ok=True)
        for name in ('aerials', 'photos', 'thumbnails'):
            (CACHE / 'screensaver' / name).mkdir(parents=True, exist_ok=True)

    finishing = pyqtSignal()
    analyticsReply = pyqtSignal("QVariantMap")
    passcodeReply = pyqtSignal("QVariantMap")

    @pyqtSlot("QVariantMap")
    def passcode(self, request):
        from concurrent.futures import ThreadPoolExecutor
        from maintenance import user_data

        if not hasattr(self, "_worker"):
            self._worker = ThreadPoolExecutor(max_workers=1)
        db = Path(self.engine.offlineStoragePath()) / "Databases" / user_data.DB.name

        def run():
            try:
                reply = user_data.passcode(request, db)
            except Exception:
                reply = {"error": "failed"}
            self.passcodeReply.emit(reply)

        self._worker.submit(run)


    @pyqtSlot(str)
    def diagnostics(self, packet):
        if sys.is_finalizing():
            return
        if not hasattr(self, "_journal"):
            from concurrent.futures import ThreadPoolExecutor
            from hashlib import md5
            if str(ROOT) not in sys.path:
                sys.path.append(str(ROOT))
            from diagnostics import Journal
            from tools.analytics.metrics import process
            filename = md5(b"tvos-suite").hexdigest() + ".sqlite"
            self._journal = Journal(Path(self.engine.offlineStoragePath()) / "Databases" / filename,
                                    preview_metrics=process)
            if not hasattr(self, "_worker"):
                self._worker = ThreadPoolExecutor(max_workers=1)
        request = json.loads(packet)
        if "action" in request:
            self._worker.submit(lambda: self.analyticsReply.emit(self._journal.manage(request) or {}))
        else:
            self._worker.submit(self._journal.receive, request)

    @pyqtSlot(str, str)
    def downloadAerial(self, asset_id, request):
        folder = ROOT / 'app' / 'screensaver' / 'aerials'
        QProcess.startDetached(sys.executable, [str(folder / 'download.py'), asset_id, request,
                               str(folder / 'catalog.json'), str(CACHE / 'screensaver' / 'aerials')])

    @pyqtSlot(result="QVariantMap")
    def readIcons(self):
        try:
            return icon_resources(self.snapshot_dir)
        except (OSError, ValueError, KeyError, TypeError):
            return {}

    @pyqtSlot(str, result=bool)
    @pyqtSlot(str, bool, result=bool)
    def reload(self, focus, maintenance=False):
        if os.environ.get("TVOS_SUITE_RESET_DEMO"):
            QGuiApplication.exit(REOPEN_PROFILE)
            return True
        args = [arg for arg in sys.argv[1:] if arg != "--restart-launcher"]
        if maintenance:
            args = [arg for arg in args if arg not in ("--oobe", "--settings", "--control-center")]
            args.append("--restart-launcher")
        return self.restart(args, focus, wait_for_window=maintenance)

    @pyqtSlot(result=bool)
    def previewReset(self):
        return self.restart(["--reset-demo"], "", wait_for_window=True)

    def restart(self, args, focus, wait_for_window=False):
        window = QGuiApplication.focusWindow()
        if window:
            rect = window.geometry()
            os.environ["TVOS_SUITE_PREVIEW_GEOMETRY"] = json.dumps(
                [rect.x(), rect.y(), rect.width(), rect.height(), int(window.windowState())])
        os.environ["TVOS_SUITE_PREVIEW_FOCUS"] = focus
        if QProcess.startDetached(sys.executable, [str(Path(__file__).resolve()), *args]):
            if wait_for_window and window and window.isActive():
                # Keep the spinner visible until the new black window takes focus.
                window.activeChanged.connect(QGuiApplication.quit)
                QTimer.singleShot(5000, QGuiApplication.quit)
            else:
                QGuiApplication.quit()
            return True
        return False


def preview_snapshot():
    snapshot = load_snapshot()
    snapshot["version"] = json.loads((ROOT / "app/appinfo.json").read_text(encoding="utf-8"))["version"]
    import subprocess
    try:
        snapshot["build"] = subprocess.check_output(["git","rev-parse","--short","HEAD"],cwd=ROOT,text=True).strip()
    except (OSError,subprocess.CalledProcessError):
        snapshot["build"] = "—"
    door_image = Path(os.environ.get("TVOS_SUITE_PREVIEW_DOORBELL") or (CACHE / "doorbell.jpg"))
    snapshot["cameraStream"] = os.environ.get("TVOS_SUITE_PREVIEW_CAMERA_STREAM", "")
    snapshot["doorbellImage"] = door_image.resolve().as_uri() if door_image.is_file() else ""
    snapshot["restarted"] = "--restart-launcher" in sys.argv
    snapshot["focus"] = os.environ.pop("TVOS_SUITE_PREVIEW_FOCUS", "")
    return snapshot


class SetupResources(QThread):
    snapshot = None

    def run(self):
        try:
            # Warm the native dependencies without constructing GUI objects.
            from importlib import import_module
            for module in ("av", "numpy", "wasmtime"):
                import_module(module)
            self.snapshot = preview_snapshot()
        except Exception:
            import traceback
            traceback.print_exc()


def prepare(app, engine, setup, snapshot):
    from preview_snoopy_library import SnoopyPreview
    from preview_probe import PreviewFeed
    qmlRegisterType(PreviewFeed, 'TvosSuite.Preview', 1, 0, 'PreviewFeed')
    from preview_snoopy_player import SceneVideo
    from preview_aerial import AerialVideo
    qmlRegisterType(SceneVideo, 'TvosSuite.Preview', 1, 0, 'SceneVideo')
    qmlRegisterType(AerialVideo, 'TvosSuite.Preview', 1, 0, 'AerialVideo')
    if shelf_video_enabled():
        sys.path.append(str(ROOT / "app"))
        from preview_shelf_video import ShelfCache, ShelfVideo
        qmlRegisterType(ShelfVideo, "TvosSuite.Preview", 1, 0, "ShelfVideo")
        app.shelfCache = ShelfCache(app, snapshot)
        engine.rootContext().setContextProperty("previewShelfCache", app.shelfCache)
    if setup:
        from preview_setup_video import SetupVideo

        qmlRegisterType(SetupVideo, "TvosSuite.Preview", 1, 0, "SetupVideo")
    sys.path.insert(0, str(ROOT / "app/platform/webos"))
    companion_address = ""
    restored = "--restored-setup" in sys.argv
    if setup or restored:
        from preview_setup_service import PreviewSetupService
        directory = Path(os.environ.get("TVOS_SUITE_RESET_DEMO", CACHE / "setup"))
        snapshot["freshSetup"] = directory != CACHE / "setup"
        bridge = PreviewSetupService(directory, app, backups=CACHE / "setup" / "Backups")
        engine.rootContext().setContextProperty("setupService", bridge)
        engine.rootContext().setContextProperty("setupBackupPath", bridge.backups.as_posix())
        if restored:
            snapshot["setupChoices"] = {
                "privacy": (bridge.DATA / "privacy/enabled").is_file(),
                "automatic": (bridge.DATA / "automatic-updates").is_file(),
            }
            companion_address = bridge.resume()
    else:
        from launcher_service import LauncherService, UI_PORT
        # The settings switch needs a loopback API even before pairing. Keep
        # ordinary previews separate from the dedicated HA and setup profiles.
        dedicated = "--home-assistant" in sys.argv
        directory = CACHE / "ha-companion" if dedicated else CACHE / "local-state" / snapshot["id"] / "companion"
        bridge = LauncherService(directory, "tvOS Suite Preview", ui_port=UI_PORT if dedicated else 0)
        app.aboutToQuit.connect(bridge.close)
        companion_address = f"http://127.0.0.1:{bridge.local_port}"
    engine.rootContext().setContextProperty("previewCompanionAddress", companion_address)
    doorbell = PreviewDoorbell(snapshot, engine)
    engine.rootContext().setContextProperty("previewDoorbell", doorbell)
    sounds = NavigationSounds(ROOT / "assets/sounds")
    app.aboutToQuit.connect(sounds.close)
    engine.rootContext().setContextProperty("previewNavigationSounds", sounds)
    if setup or restored:
        engine.setOfflineStoragePath(str(bridge.directory / "state"))
    else:
        engine.setOfflineStoragePath(str(CACHE / "local-state" / snapshot["id"]))
    snoopy = SnoopyPreview(CACHE / "screensaver")
    app.aboutToQuit.connect(snoopy.shutdown)
    engine.rootContext().setContextProperty("previewSnoopy", snoopy)
    host = Host(snapshot["id"])
    host.engine = engine
    app.aboutToQuit.connect(host.finishing)
    engine.rootContext().setContextProperty("tvSnapshot", snapshot)
    engine.rootContext().setContextProperty("previewHost", host)
    # Keep Python-owned context objects alive for the lifetime of the engine.
    engine.services = (doorbell, sounds, snoopy, host, bridge if setup or companion_address else None)


def shelf_video_enabled():
    return "--shelf-video" in sys.argv or (CACHE / "enable-shelf-video").is_file()


def main():
    os.environ["QML_XHR_ALLOW_FILE_READ"] = "1"
    setup = "--oobe" in sys.argv
    if setup or shelf_video_enabled():
        # Both loops keep Python scene graph callbacks on the GUI thread.
        # On Windows the native loop also clocks animations against presentation
        # instead of interleaving a 16 ms animation timer with video updates.
        os.environ["QSG_RENDER_LOOP"] = "windows" if sys.platform == "win32" else "basic"
    QGuiApplication.setAttribute(Qt.AA_EnableHighDpiScaling)
    QGuiApplication.setHighDpiScaleFactorRoundingPolicy(Qt.HighDpiScaleFactorRoundingPolicy.PassThrough)
    app = QGuiApplication(sys.argv)
    app.setWindowIcon(QIcon(str(ROOT / 'assets/ui/launcher/app-icon-large.png')))
    app.setOrganizationName("tvos-suite")
    app.setApplicationName("Desktop Preview")
    engine = QQmlApplicationEngine()
    if not setup:
        prepare(app, engine, False, preview_snapshot())
    engine.quit.connect(app.quit)
    engine.exit.connect(app.exit)
    engine.load(QUrl.fromLocalFile(str(ROOT / "tools/preview/preview.qml")))
    if not engine.rootObjects():
        return 1
    window = engine.rootObjects()[0]
    if setup:
        # Keep the first paint independent of the snapshot, decoder, audio
        # and Home imports. Defer them until the white mark is on screen.
        resources = SetupResources()

        def initialize():
            if resources.snapshot is None:
                app.exit(1)
                return
            try:
                prepare(app, engine, True, resources.snapshot)
                window.setProperty("prepared", True)
            except Exception:
                import traceback
                traceback.print_exc()
                app.exit(1)

        resources.finished.connect(initialize, Qt.QueuedConnection)
        window.prepareRequested.connect(resources.start)
        # A visible window can present its first frame during engine.load().
        if window.property("phase") == "loading":
            resources.start()
        app.aboutToQuit.connect(lambda: resources.wait())

    geometry = os.environ.pop("TVOS_SUITE_PREVIEW_GEOMETRY", "")
    if geometry:
        x, y, width, height, state = json.loads(geometry)
        if state == Qt.WindowNoState:
            window.showNormal()
            window.setGeometry(x, y, width, height)
        if state & Qt.WindowFullScreen:
            window.showFullScreen()
        elif state & Qt.WindowMaximized:
            window.showMaximized()
    if "--live-capture" in sys.argv:
        from preview_capture import serve
        server = serve(window)
    return app.exec_()


if __name__ == "__main__":
    if "--reset-demo" in sys.argv:
        # Qt keeps SQLite open until process exit. Own the disposable profile
        # outside the UI so a restore/reload can reopen it and Windows can clean it up.
        import subprocess
        with temporary_workspace("reset") as workspace:
            env = dict(os.environ, TVOS_SUITE_RESET_DEMO=workspace)
            cmd = [sys.executable, str(Path(__file__).resolve()), "--windowed"]
            status = subprocess.call([*cmd, "--oobe", "--after-reset"], env=env)
            while status == REOPEN_PROFILE:
                status = subprocess.call([*cmd, "--restored-setup"], env=env)
            sys.exit(status)
    if "--soak" in sys.argv:
        sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "tools/device")]
        from performance.soak import run
        sys.exit(run(sys.modules[__name__]))
    sys.exit(main())
