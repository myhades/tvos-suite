"""Exercise the actual desktop QML, using isolated preferences and no HA listener."""

import argparse
import hashlib
import itertools
import json
import math
import os
import random
import re
import time
import traceback
from collections import Counter, defaultdict, deque

from analytics.metrics import Recorder, process
from PyQt5.QtCore import QObject, Qt, QTimer, QtMsgType, QUrl, qInstallMessageHandler
from PyQt5.QtQml import QQmlApplicationEngine, QQmlExpression

HOME = "session.relaunch({activateType:'home',t:Date.now()})"
READY = "!session.away && !recentTasks.visible && !controlCenter.opened && !session.settingsOpenNow()"
BELL = """session.ringDoorbell({id:String(Date.now()),cameraId:'preview.camera.1',
    name:'Doorbell',duration:30,thumbnail:win.sampleCameras(1)[0].snapshot.url},true)"""
# Each operation has its own postcondition. A rejected action isn't a fast frame.
STEPS = [
    ("center", "session.toggleControlCenter()", 720, "controlCenter.opened"),
    (
        "family",
        "controlCenter.item.chooseTab(controlCenter.item.tabs.indexOf('home'))",
        700,
        "controlCenter.item.page==='home'",
    ),
    ("full", "controlCenter.item.openCamera()", 900, "session.centerCameraExpanded"),
    ("accessories", "cameraView.selectAction(0)", 630, "cameraView.mode==='accessories'"),
    ("back", "cameraView.navigate(Qt.Key_Escape,true,false,false)", 560, "cameraView.mode==='full'"),
    ("grid", "cameraView.selectAction(1)", 720, "cameraView.mode==='grid'"),
    ("pick", "cameraView.choose(1)", 930, "cameraView.mode==='full'"),
    ("collapse", "session.collapseCenterCamera()", 800, "!session.centerCameraExpanded"),
    ("close", "session.toggleControlCenter()", 700, READY),
    ("bell", BELL, 780, "passive.canExpand"),
    ("watch", "passive.toggleCamera()", 910, "session.doorbellExpanded"),
    ("shrink", "passive.toggleCamera()", 910, "!session.doorbellExpanded && passive.canExpand"),
    ("dismiss", "passive.dismissNotice()", 620, "!passive.noticeActive"),
    ("settings", "session.openSettings()", 1050, "session.settingsOpenNow()"),
    ("return", HOME, 1030, READY),
    ("tasks", "session.relaunch({activateType:'recents',t:Date.now()})", 820, "recentTasks.visible"),
    ("exit", HOME, 920, READY),
    ("dock", "session.openAt(0)", 620, "session.selected===0"),
    ("launch", "win.previewLaunch()", 1200, "session.away"),
    ("resume", HOME, 1080, READY),
]


def summary(intervals):
    if not intervals:
        return {}
    values = sorted(intervals)
    result = {f"p{p}_ms": round(values[math.ceil(p * len(values) / 100) - 1], 2) for p in (50, 95, 99)}
    return dict(result, max_ms=round(values[-1], 2), slow=sum(v > 1000 / 60 for v in values))


def actions_for_cycle(rng):
    if not rng:
        return STEPS
    # Shuffle complete round trips only. Preserve the steps inside a flow.
    groups = [[]]
    for action in STEPS:
        groups[-1].append(action)
        if action[-1] == READY or action[0] == "dismiss":
            groups.append([])
    rng.shuffle(groups)
    return [step for group in groups for step in group]


def build_info(root):
    # Use the exact install manifest, including local and untracked payload
    # changes. Identify the desktop adapters separately from the TV bundle.
    from device import payload

    manifest, _ = payload.runtime()
    desktop = hashlib.sha256()
    for folder in ("preview", "analytics", "performance"):
        for path in sorted((root / "tools" / folder).rglob("*")):
            if path.suffix not in (".py", ".qml", ".js", ".json"):
                continue
            desktop.update(path.relative_to(root).as_posix().encode() + b"\0")
            desktop.update(hashlib.sha256(payload.source_bytes(path)).digest())
    return {"build": manifest["build"], "preview": desktop.hexdigest()[:16]}


def run(preview):
    parser = argparse.ArgumentParser()
    parser.add_argument("--soak", action="store_true")
    parser.add_argument("--cycles", type=int, default=5)
    parser.add_argument("--idle", type=float, default=3, help="real idle seconds after each round")
    parser.add_argument("--detail", action="store_true", help="local per-operation diagnostics")
    parser.add_argument("--mixed", action="store_true", help="shuffle flows and vary dwell times")
    args = parser.parse_args()
    if not 1 <= args.cycles <= 10000 or not 0 <= args.idle <= 86400:
        parser.error("Use 1..10000 cycles and 0..86400 seconds idle")
    from performance.timeline import run as exercise_services
    from preview_paths import SCRATCH

    rng = random.Random(42) if args.mixed else None
    identity = build_info(preview.ROOT)
    virtual = exercise_services()
    lab = SCRATCH / "performance" / time.strftime("%Y%m%d-%H%M%S")
    lab.mkdir(parents=True, mode=0o700)
    log = Recorder(lab / "samples.jsonl", args.detail)
    print(lab, virtual, flush=True)
    os.environ.update(QML_XHR_ALLOW_FILE_READ="1", SDL_AUDIODRIVER="dummy")
    app = preview.QGuiApplication(["soak", "--windowed"])
    app.setApplicationName("Suite performance test")
    engine = QQmlApplicationEngine()
    snap = preview.preview_snapshot()
    snap.update(focus="", cameraStream="")
    preview.prepare(app, engine, False, snap)
    engine.setOfflineStoragePath(str(lab / "state"))
    warnings = deque(maxlen=6)
    errors = 0

    def message(level, context, text):
        nonlocal errors
        if "Implicitly defined onFoo" in text or "libpng warning: iCCP" in text:
            return
        if level in (QtMsgType.QtWarningMsg, QtMsgType.QtCriticalMsg, QtMsgType.QtFatalMsg):
            errors += 1
            if args.detail:
                warnings.append(text[:240])

    qInstallMessageHandler(message)
    engine.load(QUrl.fromLocalFile(str(preview.ROOT / "tools/preview/preview.qml")))
    if not engine.rootObjects():
        print(list(warnings))
        return 1
    window = engine.rootObjects()[0]
    window.setFlags(window.flags() | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus)
    window.resize(1920, 1080)
    home = window.property("home")

    def expression_for(source):
        # Resolve ids in the live component, without shipping hooks in the UI.
        owner = home
        file = "LauncherSession.qml"
        if source.startswith("cameraView."):
            owner = evaluate("controlCenter.item")
            file = "ControlCenter.qml"
        context = next(
            ctx
            for item in owner.children()
            if (ctx := engine.contextForObject(item)) and ctx.baseUrl().fileName() == file
        )
        return QQmlExpression(context, owner, source)

    def evaluate(source):
        return execute(expression_for(source))

    def execute(expression):
        value, _ = expression.evaluate()
        if expression.hasError():
            raise RuntimeError(expression.error().description())
        return value

    started = time.perf_counter()
    swaps = deque(maxlen=2048)
    frame_count = 0

    def frame():
        nonlocal frame_count
        frame_count += 1
        swaps.append(time.perf_counter())

    window.frameSwapped.connect(frame, Qt.DirectConnection)
    history = deque(maxlen=3)
    baseline = []
    actions = defaultdict(list)
    cycles = 0
    operation = "startup"

    def snapshot():
        counts = Counter(
            re.sub(r"(_QML(TYPE)?_?\\d+|_\\d+)$", "", o.metaObject().className())
            for o in window.findChildren(QObject)
        )
        row = dict(
            process(os.getpid()),
            seconds=round(time.perf_counter() - started, 2),
            objects=sum(counts.values()),
            cycles=cycles,
            errors=errors,
        )
        history.append(row)
        if len(baseline) < 2:
            baseline.append(row)
        log.write(row, classes=counts, warnings=list(warnings))
        print(row, flush=True)

    def sequence():
        nonlocal cycles, operation
        yield 2400
        evaluate("win.manyCameras=true")
        yield 450
        snapshot()
        for cycles in range(1, args.cycles + 1):
            for operation, code, duration, check in actions_for_cycle(rng):
                command = expression_for(code)
                swaps.clear()
                begin = time.perf_counter()
                execute(command)
                del command
                yield duration
                times = [t for t in swaps.copy() if t >= begin]
                if not evaluate(check) or not times:
                    raise RuntimeError(f"Missing state or presentation: {operation}, frames={len(times)}")
                gaps = [(b - a) * 1000 for a, b in itertools.pairwise(times)]
                stats = dict(
                    summary(gaps),
                    frames=len(times),
                    first_ms=round((times[0] - begin) * 1000, 2),
                    cycles=cycles,
                    seconds=round(begin - started, 2),
                )
                log.write(stats, operation=operation)
                if cycles in (1, args.cycles):
                    actions[cycles].append((operation, stats) if args.detail else stats)
                if rng and check == READY:
                    yield rng.randint(150, 1350)
            operation = "idle"
            remaining = round(args.idle * 1000)
            while remaining:
                ms = min(remaining, 30000)
                page = home.property("page")
                cpu = time.process_time()
                before = frame_count
                yield ms
                log.write(
                    dict(
                        process(os.getpid()), frames=frame_count - before, idle_s=ms / 1000, cycles=cycles
                    ),
                    page_changed=page != home.property("page"),
                    idle_cpu_ms=round((time.process_time() - cpu) * 1000),
                )
                remaining -= ms
            if not evaluate(READY):
                raise RuntimeError("Did not return to Home")
            snapshot()

    steps = sequence()
    timer = QTimer()
    timer.setSingleShot(True)
    timer.setTimerType(Qt.PreciseTimer)

    def advance():
        try:
            timer.start(next(steps))
            return
        except StopIteration:
            status = 0
        except Exception:  # noqa: BLE001 - prevent exceptions escaping Qt timer callbacks
            traceback.print_exc()
            status = 1
        report = {
            **identity,
            "complete": not status,
            "virtual": virtual,
            "initial": baseline,
            "latest": list(history),
            "actions": actions,
            "errors": errors,
            "wall_s": round(time.perf_counter() - started, 2),
        }
        if args.detail:
            report.update(warnings=list(warnings), stage=operation)
        (lab / "summary.json").write_text(json.dumps(report, indent=2))
        app.exit(status)

    timer.timeout.connect(advance)
    timer.start(0)
    result = app.exec_()
    qInstallMessageHandler(None)
    return result
