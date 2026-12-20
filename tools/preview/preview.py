# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["PyQt5==5.15.11", "pygame-ce==2.5.8", "wasmtime==38.0.0", "numpy==2.3.2", "av==19.0.2"]
# ///
"""Open the working tree's QML against the latest private LG snapshot."""
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys

# Match the TV's GLES text rendering even on Windows, where Qt can use RGB subpixels.
os.environ.setdefault("QSG_DISTANCEFIELD_ANTIALIASING", "gray")

from PyQt5.QtCore import QObject, QProcess, Qt, QUrl, pyqtSlot
from PyQt5.QtGui import QGuiApplication, QIcon
from PyQt5.QtQml import QQmlApplicationEngine, qmlRegisterType
from preview_audio import NavigationSounds

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / ".preview"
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
        (CACHE / 'custom' / 'icons').mkdir(parents=True, exist_ok=True)
        for name in ('aerials', 'photos', 'thumbnails'):
            (CACHE / 'screensaver' / name).mkdir(parents=True, exist_ok=True)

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

    @pyqtSlot(str)
    def reload(self, focus):
        window = QGuiApplication.focusWindow()
        if window:
            rect = window.geometry()
            os.environ["TVOS_SUITE_PREVIEW_GEOMETRY"] = json.dumps(
                [rect.x(), rect.y(), rect.width(), rect.height(), int(window.windowState())])
        os.environ["TVOS_SUITE_PREVIEW_FOCUS"] = focus
        if QProcess.startDetached(sys.executable, [str(Path(__file__).resolve()), *sys.argv[1:]]):
            QGuiApplication.quit()


def main():
    from preview_snoopy_library import SnoopyPreview
    from preview_probe import PreviewFeed
    qmlRegisterType(PreviewFeed, 'TvosSuite.Preview', 1, 0, 'PreviewFeed')
    from preview_snoopy_player import SceneVideo
    from preview_aerial import AerialVideo
    qmlRegisterType(SceneVideo, 'TvosSuite.Preview', 1, 0, 'SceneVideo')
    qmlRegisterType(AerialVideo, 'TvosSuite.Preview', 1, 0, 'AerialVideo')
    snapshot = load_snapshot()
    snapshot["version"] = json.loads((ROOT / "app/appinfo.json").read_text(encoding="utf-8"))["version"]
    import subprocess
    try:
        snapshot["build"] = subprocess.check_output(["git","rev-parse","--short","HEAD"],cwd=ROOT,text=True).strip()
    except (OSError,subprocess.CalledProcessError):
        snapshot["build"] = "—"
    os.environ["QML_XHR_ALLOW_FILE_READ"] = "1"
    door_image = Path(os.environ.get("TVOS_SUITE_PREVIEW_DOORBELL") or (CACHE / "doorbell.jpg"))
    snapshot["cameraStream"] = os.environ.get("TVOS_SUITE_PREVIEW_CAMERA_STREAM", "")
    snapshot["doorbellImage"] = door_image.resolve().as_uri() if door_image.is_file() else ""
    snapshot["focus"] = os.environ.pop("TVOS_SUITE_PREVIEW_FOCUS", "")
    setup = "--oobe" in sys.argv
    if setup:
        # Keep PyQt video paint callbacks on the GUI thread while pages load.
        os.environ["QSG_RENDER_LOOP"] = "basic"
    QGuiApplication.setAttribute(Qt.AA_EnableHighDpiScaling)
    QGuiApplication.setHighDpiScaleFactorRoundingPolicy(Qt.HighDpiScaleFactorRoundingPolicy.PassThrough)
    app = QGuiApplication(sys.argv)
    app.setWindowIcon(QIcon(str(ROOT / 'assets/ui/launcher/app-icon-large.png')))
    app.setOrganizationName("tvos-suite")
    app.setApplicationName("Desktop Preview")
    if setup:
        from preview_setup_video import SetupVideo

        qmlRegisterType(SetupVideo, "TvosSuite.Preview", 1, 0, "SetupVideo")
        movie = next((CACHE / "setup").glob("SDR_ann0120_*.mov"), None)
    companion_address = ""
    if not setup and "--home-assistant" in sys.argv:
        sys.path.insert(0, str(ROOT / "app/platform/webos"))
        from launcher_service import LauncherService
        bridge = LauncherService(CACHE / "ha-companion", "tvOS Suite Preview")
        app.aboutToQuit.connect(bridge.close)
        companion_address = f"http://127.0.0.1:{bridge.local_port}"
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("previewCompanionAddress", companion_address)
    doorbell = PreviewDoorbell(snapshot, engine)
    engine.rootContext().setContextProperty("previewDoorbell", doorbell)
    sounds = NavigationSounds(ROOT / "assets/sounds")
    app.aboutToQuit.connect(sounds.close)
    engine.rootContext().setContextProperty("previewNavigationSounds", sounds)
    if setup:
        engine.rootContext().setContextProperty("setupMovie", movie.as_uri() if movie else "")
        engine.setOfflineStoragePath(str(CACHE / "setup" / "state"))
    else:
        engine.setOfflineStoragePath(str(CACHE / "local-state" / snapshot["id"]))
    snoopy = SnoopyPreview(CACHE / "screensaver")
    app.aboutToQuit.connect(snoopy.shutdown)
    engine.rootContext().setContextProperty("previewSnoopy", snoopy)
    host = Host(snapshot["id"])
    engine.rootContext().setContextProperty("tvSnapshot", snapshot)
    engine.rootContext().setContextProperty("previewHost", host)
    engine.quit.connect(app.quit)
    engine.exit.connect(app.exit)
    engine.load(QUrl.fromLocalFile(str(ROOT / "tools/preview/preview.qml")))
    if not engine.rootObjects():
        return 1
    geometry = os.environ.pop("TVOS_SUITE_PREVIEW_GEOMETRY", "")
    if geometry:
        x, y, width, height, state = json.loads(geometry)
        window = engine.rootObjects()[0]
        if state == Qt.WindowNoState:
            window.showNormal()
            window.setGeometry(x, y, width, height)
        if state & Qt.WindowFullScreen:
            window.showFullScreen()
        elif state & Qt.WindowMaximized:
            window.showMaximized()
    if "--live-capture" in sys.argv:
        from preview_capture import serve
        server = serve(engine.rootObjects()[0])
    return app.exec_()


if __name__ == "__main__":
    sys.exit(main())
