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


def user_root():
    if "--restored-setup" in sys.argv or "--oobe" in sys.argv:
        return Path(os.environ.get("TVOS_SUITE_RESET_DEMO", CACHE / "setup")) / "tvos_suite"
    return CACHE / "tvos_suite"


sys.path.insert(0, str(ROOT / "app/shelf"))
sys.path.insert(0, str(ROOT / "app/platform/webos"))


def shelf_overrides(native, remote=False, snapshot=None, apple=None, previous=None, changed=None):
    """Use captured device replies in place of Luna, Kodi and Spotify on desktop."""
    import adapters
    import providers
    library = user_root()
    result = {}
    cache = CACHE / "shelf-uploads"
    for key, rule in adapters.load(library).items():
        if rule is adapters.DEFAULTS.get(key) and rule["source"]["converter"] not in ("apple_tv", "apple_music"):
            # Live snapshots take priority over the built-in discovery fallback.
            raw = native.get(key, {})
            if rule.get("fallback", {}).get("converter") == "tmdb" and not shelf_video_enabled():
                backup = {"source": "tmdb", "presentation": rule.get("presentation", {}), "items": []}
                if not any(g.get("items") for g in raw.get("sections", [raw])):
                    result[key] = backup
                elif raw.get("matchFilms"):
                    result[key] = dict(raw, fallback=backup)
            continue
        if previous and key in previous and not adapters.affected(key, rule, changed):
            result[key] = previous[key]
            continue
        choices = providers.prepare(library, key, rule)
        if not remote and any(s["converter"] in ("apple_tv", "apple_music") or "url" in s.get("definition", {}).get("request", {})
                              for s in choices):
            snapshot["remoteShelf"] = True

        def captured(spec):
            name = spec["converter"]
            if name in ("apple_tv", "apple_music"):
                import provider_apple
                if name == "apple_tv" and apple and provider_apple.APP in apple:
                    return apple[provider_apple.APP]
                if remote:
                    feed = provider_apple.music_feed if name == "apple_music" else provider_apple.artwork_feed
                    return feed(snapshot.get("region") or "US", snapshot.get("language") or "en")
                if native.get(key, {}).get("items"):
                    return native[key]
            raw = native.get(key, {})
            if raw.get("source") != ("custom" if name == "spotify" else name):
                raise ValueError("No matching snapshot")
            result = dict(raw)
            result.pop("matchFilms", None)
            return result

        try:
            result[key] = providers.render(library, key, choices, rule.get("presentation", {}),
                                           captured, providers.http_json if remote else None, cache if remote else None)
            if not remote and any(item[k].startswith("https://") for item, k in providers.artwork_fields(result[key])):
                snapshot["remoteShelf"] = True
        except providers.FEED_ERRORS:
            result[key] = adapters.EMPTY
        if "cache" in rule:
            result[key] = dict(result[key], retentionHours=rule["cache"]["retention_hours"])
    if remote:
        providers.prune_artwork(cache, result)
    return result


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
    if feed_path.is_file():
        doc = json.loads(feed_path.read_text("utf-8"))
        if doc.get("version") != 1 or not isinstance(doc.get("apps"), dict):
            raise ValueError("Expected a version 1 Top Shelf feed")
    model["shelfOverrides"] = shelf_overrides(doc["apps"] if feed_path.is_file() else {}, snapshot=model)
    # Optional private reference stills for rehearsing the external app handoff.
    model["appFrames"] = {}
    for image in (CACHE / "app-surfaces").glob("*/*.jpg"):
        if image.stem in ("launch", "active"):
            model["appFrames"].setdefault(image.parent.name, {})[image.stem] = image.resolve().as_uri()
    model["shelfFeedFile"] = QUrl.fromLocalFile(str(feed_path)).toString() if feed_path.is_file() else ""
    model.update(id=name, mediaRoot=QUrl.fromLocalFile(str(CACHE / "media")).toString(),
                 dataPath=data.as_uri().removeprefix("file://"), **icon_resources(data))
    return model


def icon_resources(data, download=False):
    apps = json.loads((data / "apps.json").read_text("utf-8"))["apps"]
    from inventory import store_icons
    overrides = store_icons.read_overrides(user_root() / "config/store_ids.json")
    folder = data / "shared-icons"
    for app in apps:
        key = app["id"]
        if key not in overrides or app.get("systemApp") or store_icons.SKIP.match(key):
            continue
        store_id = overrides[key]
        if store_id is None:
            app.pop("storeTile", None)
        elif re.fullmatch(r"[a-zA-Z0-9_.-]+", key):
            cached = next(folder.glob(str(store_id)+"-tile-*.png"), None)
            if download and not cached:
                folder.mkdir(exist_ok=True)
                try:
                    tile = store_icons.fetch(store_id, str(store_id), folder).get("tile")
                    if tile:
                        cached = folder / tile
                except (ValueError, OSError):
                    pass
            if cached:
                app["storeTile"] = cached.relative_to(data).as_posix()
    return {"installed": {app["id"]: app for app in apps}}


class Host(QObject):
    shared = pyqtSignal(str, "QVariantMap", arguments=["topic", "payload"])

    @pyqtSlot(result="QVariantMap")
    def currentShelves(self):
        # A cached refresh can finish before the launcher connects to shared.
        return self.overrides

    def refresh_shared(self, topic, changed=None):
        payload = {}
        if topic == "apps":
            native = {}
            if self.feed_path and self.feed_path.is_file():
                native = json.loads(self.feed_path.read_bytes())["apps"]
            payload = shelf_overrides(native, remote=True, apple=self.apple_feeds,
                                      previous=self.overrides, changed=changed, snapshot=self.locale)
            self.overrides = payload
        elif topic == "icons":
            payload = icon_resources(self.snapshot_dir, download=True)
        self.shared.emit(topic, payload)

    @pyqtSlot(result="QStringList")
    def backups(self):
        from maintenance.backup_archive import backups
        return backups(user_root() / "backups")

    def __init__(self, snapshot_id):
        super().__init__()
        self.snapshot_dir = CACHE / "snapshots" / snapshot_id
        root = user_root()
        self.feed_path = None
        self.apple_feeds = {}
        for directory in ("apps", "converters", "profiles", "photos", "config", "backups"):
            (root / directory).mkdir(parents=True, exist_ok=True)
        for name in ('aerials', 'thumbnails'):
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
    companion_address = ""
    restored = "--restored-setup" in sys.argv
    if setup or restored:
        from preview_setup_service import PreviewSetupService
        directory = Path(os.environ.get("TVOS_SUITE_RESET_DEMO", CACHE / "setup"))
        snapshot["freshSetup"] = directory != CACHE / "setup"
        bridge = PreviewSetupService(directory, app, backups=CACHE / "tvos_suite" / "backups")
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
        bridge.library = user_root().resolve()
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
    engine.rootContext().setContextProperty("previewCustomFolder", user_root().as_uri() + "/")
    host = Host(snapshot["id"])
    host.locale = {k: snapshot.get(k) for k in ("language", "region")}
    host.overrides = snapshot.get("shelfOverrides", {})
    host.engine = engine
    if snapshot.get("shelfFeedFile"):
        host.feed_path = Path(QUrl(snapshot["shelfFeedFile"]).toLocalFile())
    bridge.library_changed = host.refresh_shared
    if setup or restored:
        if bridge.receiver:
            bridge.receiver.library_changed = host.refresh_shared
    else:
        if (user_root() / "config/store_ids.json").is_file():
            bridge.queue_change("config/store_ids.json")
        if hasattr(app, "shelfCache"):
            def refresh_apple():
                host.apple_feeds = app.shelfCache.data
                bridge.queue_change("apple_tv")
            app.shelfCache.changed.connect(refresh_apple)
            refresh_apple()
        if snapshot.get("remoteShelf"):
            bridge.queue_change("apps")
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
