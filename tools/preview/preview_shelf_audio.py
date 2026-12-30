"""Local Top Shelf sound. Keep the output alive through a card's fade-out."""
import logging
import time

from PyQt5.QtCore import QBuffer, QCoreApplication, QIODevice, QObject, QTimer, Qt, pyqtSlot
from PyQt5.QtMultimedia import QAudioDeviceInfo, QAudioFormat, QAudioOutput

from snoopy.audio_fade import AudioFade

RATE = 48000
FRAME = 4  # signed 16-bit stereo
RISE, FALL = .360, .344


def pcm(path, stop, origin=None):
    """Read an embedded local soundtrack or an accompanying local file."""
    import av
    try:
        with av.open(str(path), options={"protocol_whitelist": "file"}) as source:
            if not source.streams.audio:
                return None
            converter = av.AudioResampler(format="s16", layout="stereo", rate=RATE)
            result = bytearray()

            # Use the first displayed video PTS as zero. Companion files have
            # their own timeline. Preserve gaps, trim priming and overlaps.
            def append(chunk):
                nonlocal origin
                cursor = len(result) // FRAME
                target = cursor
                if chunk.pts is not None and chunk.time_base:
                    stamp = float(chunk.pts * chunk.time_base)
                    if origin is None:
                        origin = stamp
                    target = round((stamp - origin) * RATE)
                if target + chunk.samples > 90 * RATE:
                    raise ValueError("Soundtrack exceeds preview limit")
                if target > cursor:
                    result.extend(bytes((target - cursor) * FRAME))
                skip = max(0, cursor - target)
                if skip < chunk.samples:
                    result.extend(bytes(chunk.planes[0])[skip*FRAME:chunk.samples*FRAME])

            for frame in source.decode(audio=0):
                if stop.is_set():
                    return None
                for chunk in converter.resample(frame):
                    append(chunk)
            for chunk in converter.resample(None):
                append(chunk)
            return bytes(result) or None
    except Exception:
        logging.warning("No usable local preview soundtrack")
        return None


class Track(QObject):
    def __init__(self):
        super().__init__(QCoreApplication.instance())
        self.fade = AudioFade(1.0)
        self.wanted = self.retiring = False
        self.output = self.start = None
        self.buffer = QBuffer(self)
        self.tick = QTimer(self)
        self.tick.setTimerType(Qt.PreciseTimer)
        self.tick.setInterval(8)
        self.tick.timeout.connect(self.advance)

    def attach(self, data, duration):
        fmt = QAudioFormat()
        fmt.setCodec("audio/pcm")
        fmt.setSampleRate(RATE)
        fmt.setSampleSize(16)
        fmt.setSampleType(QAudioFormat.SignedInt)
        fmt.setByteOrder(QAudioFormat.LittleEndian)
        fmt.setChannelCount(2)
        device = QAudioDeviceInfo.defaultOutputDevice()
        if device.isNull() or not device.isFormatSupported(fmt):
            return
        self.buffer.setData(data)
        self.buffer.open(QIODevice.ReadOnly)
        self.output = QAudioOutput(device, fmt, self)
        self.output.setBufferSize(RATE*FRAME//20)
        self.output.setVolume(0.0)
        self.output.start(self.buffer)
        self.start = time.monotonic()
        self.end = self.start + min(duration, self.buffer.size()/(FRAME*RATE))
        if self.wanted:
            self.enable(True)
        return self.start

    def enable(self, wanted):
        if self.retiring:
            return
        self.wanted = wanted
        if not self.output:
            return
        now = time.monotonic()
        if wanted and now >= self.end-FALL:
            return
        self.fade.set_enabled(wanted, now)
        self.fade.duration = RISE if wanted else FALL
        self.tick.start()

    def advance(self):
        now = time.monotonic()
        # A suspended endpoint can report Active while consuming almost
        # nothing. Skip stale PCM on recovery, never hold video for audio.
        cursor = int((now - self.start) * RATE)
        if cursor - self.buffer.pos() // FRAME > RATE // 10:
            self.buffer.seek(min(cursor * FRAME, self.buffer.size()))
        if now >= self.end-FALL and self.fade.target:
            self.enable(False)
        gain = self.fade.gain(now)
        self.output.setVolume(gain)
        if gain == 0 and not self.fade.target:
            self.tick.stop()
            if self.retiring or now >= self.end:
                self.output.stop()
            if self.retiring:
                self.deleteLater()

    @pyqtSlot()
    def retire(self):
        if self.retiring:
            return
        self.enable(False)
        self.retiring = True
        if not self.output:
            self.deleteLater()
