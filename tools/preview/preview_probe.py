"""Feed the TV's unmodified sparse decoder with the local simulated graphics plane."""
import ctypes
import json
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from math import ceil
from pathlib import Path
from time import monotonic

import wasmtime
from PyQt5.QtCore import QRectF, QSize, Qt, QTimer, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt5.QtGui import QImage, QPainter
from PyQt5.QtQuick import QQuickItem, QQuickPaintedItem


# The native sampler reconstructs off the UI thread. Keep Wasmtime memory
# operations serialized across closing and reopening a desktop overlay as well.
_decoder_thread = ThreadPoolExecutor(max_workers=1, thread_name_prefix="glass-decoder")


@dataclass
class Sample:
    ticket: int
    cols: int
    latency: float
    armed: float
    presentation_relative: bool
    due: float = 0
    presented: float = 0
    plan: object = None
    pixels: object = None
    decoding: bool = False
    result: object = None
    rgb: object = None


class PreviewFeed(QQuickPaintedItem):
    planRequested = pyqtSignal(int, int, arguments=["ticket", "grid"])
    sampleHzChanged = pyqtSignal()
    phaseChanged = pyqtSignal()
    imageChanged = pyqtSignal()
    initialFrameReady = pyqtSignal()
    _synchronized = pyqtSignal(int)
    _presented = pyqtSignal(int, float)
    _decoded = pyqtSignal(int, object, int, object)

    def __init__(self, parent=None):
        super().__init__(parent)
        store = self.store = wasmtime.Store()
        module = wasmtime.Module.from_file(store.engine, str(Path(__file__).with_name("probe.wasm")))
        exports = wasmtime.Instance(store, module, []).exports(store)
        self.initial, self.decode = (exports[k] for k in ("initial", "sample"))
        self.memory = exports["memory"]  # fixed-size, retained for the entire session
        base = ctypes.addressof(self.memory.data_ptr(store).contents)
        self.metadata = base + exports["plan"](store)
        self.src = base + exports["input"](store)
        self.dst = base + exports["output"](store)
        trace = json.loads(Path(__file__).with_name("c5-capture.json").read_text())
        self.profiles = trace["profiles"]
        self._sample_hz = 0
        self.sampleHz = 36
        self.timer = QTimer(self, timerType=Qt.PreciseTimer, singleShot=True)
        self.timer.timeout.connect(self.tick)
        self._synchronized.connect(self.clear_pulse, Qt.QueuedConnection)
        self._presented.connect(self.on_presented, Qt.QueuedConnection)
        self._decoded.connect(self.decoded, Qt.QueuedConnection)
        self.delivery_timer = QTimer(self, timerType=Qt.PreciseTimer, singleShot=True)
        self.delivery_timer.timeout.connect(self.deliver)
        self.frame = None
        self.outstanding = deque()
        self._submitted = 0
        self.image = QImage()
        self.plane = self.pending = None
        self.session = self.seq = self._armed = 0
        self._pulse = self._capture_phase = -1
        self.input_until = self.reserved = 0
        self.dark_since = None
        self.valid = 0
        self.previous = None

    @pyqtProperty(int, notify=sampleHzChanged)
    def sampleHz(self):
        return self._sample_hz

    @sampleHz.setter
    def sampleHz(self, hz):
        if hz == self._sample_hz or hz not in (20,24,30,36):
            return
        self._sample_hz = hz
        profile = self.profiles[str(hz)]
        self.from_presentation = profile.get("timingOrigin") == "presentation"
        self.trace = profile["captureLatencyMs"]
        self.missed_phases = set(profile["missedPhase"])
        self.trace_index = 0
        self.sampleHzChanged.emit()

    @pyqtProperty(int, notify=phaseChanged)
    def pulse(self):
        return self._pulse

    @pyqtProperty(int, notify=phaseChanged)
    def capturePhase(self):
        return self._capture_phase

    @pyqtProperty(bool, notify=imageChanged)
    def hasImage(self):
        return not self.image.isNull()

    def publish(self, data, cols=56):
        if data == self.previous:
            return
        changed = bool(data) != self.hasImage
        self.previous = data
        self.image = QImage(data, cols, cols*45//28, cols*3, QImage.Format_RGB888).copy() if data else QImage()
        self.update()
        if changed:
            self.imageChanged.emit()

    def paint(self, painter):
        if not self.image.isNull():
            painter.setRenderHint(QPainter.SmoothPixmapTransform)
            painter.drawImage(QRectF(0,0,self.width(),self.height()), self.image)

    @pyqtSlot(QQuickItem)
    def start(self, plane):
        self.stop()
        self.plane = plane
        self.window().afterSynchronizing.connect(self.synchronize, Qt.DirectConnection)
        self.window().frameSwapped.connect(self.swapped, Qt.DirectConnection)
        self.valid = self.next_due = self.worker_free = monotonic()
        self.trace_index = 0
        self.primed = False
        self.timer.start(1000)
        self.grab(None,int(self.width()))

    @pyqtSlot()
    def stop(self):
        self.timer.stop()
        self.delivery_timer.stop()
        if self.plane is not None and self.window():
            self.window().afterSynchronizing.disconnect(self.synchronize)
            self.window().frameSwapped.disconnect(self.swapped)
        self.session += 1
        self.plane = self.pending = None
        self.frame = None
        self.outstanding.clear()
        self._armed = self._submitted = 0
        self._capture_phase = self._pulse = -1
        self.dark_since = None
        self.reserved = self.input_until = 0
        self.phaseChanged.emit()
        self.publish(None)

    @pyqtSlot()
    def prioritizeInput(self):
        now = monotonic()
        if now >= self.input_until and now - self.reserved >= .110:
            rate = self.window().screen().refreshRate()
            self.reserved, self.input_until = now, now + 1/max(60,min(240,rate))

    def synchronize(self):
        self._submitted, self._armed = self._armed, 0
        if self._submitted:
            self._synchronized.emit(self._submitted)

    def swapped(self):
        if self._submitted:
            seq, self._submitted = self._submitted, 0
            self._presented.emit(seq, monotonic())

    def on_presented(self, seq, ts):
        if self.frame is not None and self.frame.ticket == seq:
            self.frame.presented = ts
            self.join(self.frame)

    def clear_pulse(self, seq):
        if seq == self.seq and self._pulse >= 0:
            self._pulse = -1
            self.phaseChanged.emit()

    def schedule(self, when):
        self.timer.start(max(0, ceil(1000*(when-monotonic()))))

    def schedule_capture(self):
        if self.plane is None or not self.primed:
            return
        if self.frame is None and len(self.outstanding) < 2:
            self.schedule(max(self.next_due,self.input_until))
        else:
            self.schedule(self.outstanding[0].armed + .350)

    def tick(self):
        if self.plane is None:
            return
        now = monotonic()
        if not self.primed or self.outstanding and now >= self.outstanding[0].armed + .350:
            first = not self.primed
            self.stop()
            if first:
                self.initialFrameReady.emit()
            return
        if self.frame is not None or len(self.outstanding) >= 2 or now < max(self.input_until,self.next_due):
            self.schedule_capture()
            return
        index = self.trace_index
        self.trace_index = (index+1) % len(self.trace)
        period = 1 / self.sampleHz
        # Do not replay the serial implementation's idle gaps or catch up in bursts.
        self.next_due = (self.next_due if now-self.next_due < period else now) + period
        self.seq += 1
        frame = self.frame = Sample(self.seq, int(self.width()), self.trace[index]/1000, now, self.from_presentation)
        self.outstanding.append(frame)
        self._armed = self.seq
        self._pulse = self.seq % 8
        self._capture_phase = -1 if index in self.missed_phases else self._pulse
        self.phaseChanged.emit()
        self.timer.start(350)
        self.planRequested.emit(frame.ticket, frame.cols)
        self.grab(frame,frame.cols)

    @pyqtSlot(int)
    def discardPlan(self, ticket):
        self.submitPlan(ticket,QImage())

    @pyqtSlot(int, QImage)
    def submitPlan(self, ticket, image):
        frame = self.frame
        if frame is None or frame.ticket != ticket:
            return
        frame.plan = image
        self.join(frame)

    def grab(self, frame, cols):
        generation = self.session
        self.plane.refreshBackground()
        grab = self.plane.grabToImage(QSize(448, 720))
        if not grab:
            self.stop()
            if frame is None:
                self.initialFrameReady.emit()
            return
        self.pending = grab

        def ready():
            grab.ready.disconnect(ready)
            if generation != self.session:
                return
            self.pending = None
            image = grab.image()
            if image.size() != QSize(448,720):
                self.stop()
                if frame is None:
                    self.initialFrameReady.emit()
                return
            if frame is not None:
                frame.pixels = image
                self.join(frame)
                return
            self.submit_decode(None,cols,image)

        grab.ready.connect(ready)

    def join(self, frame):
        if (self.frame is not frame or not frame.presented or
                frame.plan is None or frame.pixels is None):
            return
        if not frame.decoding:
            frame.decoding = True
            # Both inputs belong to this ticket. The next render may use the
            # probe again while the single capture worker finishes this one.
            if frame.presentation_relative:
                # These traces include time already spent in the C5 worker queue.
                frame.due = max(self.worker_free, frame.presented + frame.latency)
            else:
                frame.due = max(frame.presented, self.worker_free) + frame.latency
            self.worker_free = frame.due
            self.frame = None
            self.submit_decode(frame,frame.cols,frame.pixels)
            self.schedule_capture()

    def submit_decode(self, frame, cols, pixels):
        generation = self.session

        def reconstruct():
            image = pixels.convertToFormat(QImage.Format_RGB32)
            ctypes.memmove(self.src, int(image.constBits()), 448*720*4)
            rows = cols*45//28
            if frame is None:
                rc = 2 if self.initial(self.store,cols) == 1 else 1
            elif frame.plan.size() == QSize(cols,rows):
                plan = frame.plan.convertToFormat(QImage.Format_RGBA8888_Premultiplied)
                ctypes.memmove(self.metadata, int(plan.constBits()), cols*rows*4)
                rc = self.decode(self.store, frame.ticket%8, cols)
            else:
                rc = 0
            rgb = ctypes.string_at(self.dst,cols*rows*3) if rc == 2 else None
            return rc,rgb

        def finished(future):
            try:
                rc,rgb = future.result()
            except Exception:
                rc,rgb = -1,None
            try:
                self._decoded.emit(generation,(frame,cols),rc,rgb)
            except RuntimeError:
                pass  # The loader destroyed this overlay while the worker was finishing.

        _decoder_thread.submit(reconstruct).add_done_callback(finished)

    def decoded(self, generation, request, result, rgb):
        if generation != self.session:
            return
        frame,cols = request
        if result < 0:
            self.stop()
            if frame is None:
                self.initialFrameReady.emit()
            return
        if frame is None:
            if rgb is not None:
                self.publish(rgb,cols)
            self.primed = True
            self.initialFrameReady.emit()
            if generation == self.session:
                self.next_due = monotonic()+.016
                self.schedule(self.next_due)
        elif any(item is frame for item in self.outstanding):
            frame.result, frame.rgb = result,rgb
            self.deliver()

    def deliver(self):
        frame = self.outstanding[0] if self.outstanding else None
        if frame is None or frame.result is None:
            return
        # The worker latency recorded on the C5 already includes reconstruction.
        # The two readbacks and CPU work run inside this budget.
        now = monotonic()
        wait = frame.due-now
        if wait > 0:
            self.delivery_timer.start(max(1,round(wait*1000)))
            return
        self.outstanding.popleft()
        if frame.result == 2:
            self.valid, self.dark_since = now,None
            self.publish(frame.rgb,frame.cols)
        else:
            if frame.result == 1 and self.dark_since is None:
                self.dark_since = now
            if ((frame.result == 1 and now-self.dark_since >= .220) or
                    (frame.result == 0 and now-self.valid >= .750)):
                self.publish(None)
        self.schedule_capture()
        if self.outstanding:
            self.deliver()
