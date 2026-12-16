# /// script
# requires-python = ">=3.12,<3.13"
# dependencies = ["pyatv==0.18.0", "srptools<2"]
# ///
"""Direct AirPlay sender for the LG playback monitor."""
import argparse
import asyncio
import audioop
import base64
import hashlib
import json
from math import gcd
import plistlib
import re
from collections import deque
from statistics import median
import time
from pathlib import Path
import sys

import pyatv
from pyatv.const import Protocol
from pyatv.protocols.airplay.auth import extract_credentials
from pyatv.protocols.airplay.utils import AirPlayMajorVersion, get_protocol_version, dbfs_to_pct, pct_to_dbfs
from pyatv.protocols.raop.protocols import StreamContext, airplayv1, airplayv2
from pyatv.protocols.raop.stream_client import StreamClient
from pyatv.settings import Settings
from pyatv.support.http import http_connect
from pyatv.support.rtsp import RtspSession
from airplay_timing import load_timing


async def discover():
    configs = await pyatv.scan(asyncio.get_running_loop(), timeout=3, protocol=Protocol.RAOP)
    result = {}
    for cfg in configs:
        service = cfg.get_service(Protocol.RAOP)
        if service and service.identifier:
            key = "airplay_" + hashlib.sha256(service.identifier.encode()).hexdigest()[:16]
            result[key] = cfg
    return dict(sorted(result.items()))


class AudioSession(RtspSession):
    """Observe the negotiated render delay on this receiver only."""

    render_ms = None

    async def setup(self, *args, **kwargs):
        body = kwargs.get("body")
        for stream in body.get("streams", []) if isinstance(body, dict) else ():
            if stream.get("sr") == 44100 and stream.get("type") == 0x60:
                stream["latencyMin"] = 4410  # 100 ms for live PCM
        reply = await super().setup(*args, **kwargs)
        if reply.body and isinstance(reply.body, bytes):
            try:
                payload = plistlib.loads(reply.body)
            except (ValueError, plistlib.InvalidFileException):
                return reply
            for stream in payload.get("streams", []) if isinstance(payload, dict) else []:
                delay = stream.get("arrivalToRenderLatencyMs")
                if type(delay) in (float, int) and 0 <= delay <= 2000:
                    self.render_ms = round(delay)
        return reply


class TimedContext(StreamContext):
    def __init__(self, latency_ms):
        self.latency_ms = latency_ms
        super().__init__()

    def reset(self):
        super().reset()
        self.latency = round(self.sample_rate * self.latency_ms / 1000)


class LivePCM:
    """Continuous network-order stereo PCM, bounded independently for each sink."""
    duration = 0

    def __init__(self, rate, buffer_ms):
        self.rate = rate
        self.buffer_ms = buffer_ms
        self.data = bytearray()
        self.converter = None
        self.input_rate = 48000
        self.clock_bias = 0.0
        self.window = []
        self.primed = False
        self.depths = deque(maxlen=240)
        self.steady_ms = None
        self.underflows = self.dropped = 0
        self.last_input = time.monotonic()
        self.ready = asyncio.Event()

    def feed(self, pcm):
        self.last_input = time.monotonic()
        pcm, self.converter = audioop.ratecv(pcm, 2, 2, self.input_rate, self.rate, self.converter)
        self.data.extend(audioop.byteswap(pcm, 2))
        target = self.rate * self.buffer_ms // 1000
        excess = len(self.data) // 4 - target
        if excess > self.rate * 80 // 1000:
            del self.data[:4 * excess]
            self.dropped += excess

    def track_clock(self, depth):
        # C5 MixerCapture can deliver ~47.5 kframes/s even at nominal 48 kHz.
        # Estimate clock error from consumed packets, not individual arrival times.
        self.window.append(depth)
        if len(self.window) < 60:
            return
        error = median(self.window) - self.buffer_ms
        self.window.clear()
        if abs(error) < 2:
            error = 0
        self.clock_bias = max(-800, min(800, self.clock_bias + 3 * error))
        desired = 48000 + round(self.clock_bias + 22 * error)
        rate = max(47040, min(48960, desired))
        if self.converter is not None and rate != self.input_rate:
            # ratecv stores fractional phase in units reduced by gcd.
            phase, history = self.converter
            phase = round(phase * gcd(self.input_rate, self.rate) / gcd(rate, self.rate))
            self.converter = (min(-1, phase), history)
        self.input_rate = rate

    async def readframes(self, frames):
        size = frames * 4
        if time.monotonic() - self.last_input > 3:
            raise TimeoutError("LG capture stalled")
        if not self.primed:
            if len(self.data) < max(size, 4 * (self.rate * self.buffer_ms // 1000)):
                return bytes(size)
            self.primed = True
        if len(self.data) < size:
            self.primed = False
            self.underflows += 1
            return bytes(size)
        self.depths.append(len(self.data) * 250 / self.rate)
        self.track_clock(self.depths[-1])
        block = bytes(self.data[:size])
        del self.data[:size]
        self.ready.set()
        return block


    def measure_queue(self):
        # Ignore packet jitter and short scheduling stalls.
        if len(self.depths) == self.depths.maxlen:
            depth = round(median(self.depths))
            if self.steady_ms is None or abs(depth - self.steady_ms) >= 8:
                self.steady_ms = depth
        return self.steady_ms


class Receiver:
    def __init__(self, config, timing):
        self.config = config
        self.timing = timing
        self.reader = None
        self.level = None
        self.volume_lock = asyncio.Lock()
        self.last_query = -10.0
        self.ready = asyncio.Event()
        self.task = asyncio.create_task(self.play())

    async def play(self):
        service = self.config.get_service(Protocol.RAOP)
        settings = Settings()
        context = TimedContext(self.timing["latency_ms"])
        context.credentials = extract_credentials(service)
        context.password = service.password
        version = get_protocol_version(service, settings.protocols.raop.protocol_version)
        impl = airplayv1.AirPlayV1 if version == AirPlayMajorVersion.AirPlayV1 else airplayv2.AirPlayV2
        connection = await http_connect(str(self.config.address), service.port)
        try:
            rtsp = AudioSession(connection)
            self.session = rtsp
            client = StreamClient(rtsp, context, impl(context, rtsp), settings)
            try:
                await client.initialize(service.properties)
                if (context.channels, context.bytes_per_channel) != (2, 2):
                    raise ValueError("Receiver does not support stereo S16")
                self.client = client
                initial = client.info.get("initialVolume")
                if isinstance(initial, (int, float)) and -144 <= initial <= 0:
                    self.level = round(dbfs_to_pct(initial))
                self.reader = LivePCM(context.sample_rate, self.timing["buffer_ms"])
                self.reader.ready = self.ready
                await client.send_audio(self.reader)
            finally:
                client.close()
        finally:
            connection.close()

    async def volume(self, delta=0):
        async with self.volume_lock:
            if self.task.done() or not self.ready.is_set():
                return
            if time.monotonic() - self.last_query > 1:
                self.last_query = time.monotonic()
                await self.read_level()
            if not delta or self.level is None or self.task.done():
                return
            value = max(0, min(100, self.level + delta))
            if value != self.level:
                await asyncio.wait_for(self.client.set_volume(pct_to_dbfs(value)), 2)
                self.level = value

    async def read_level(self):
        try:
            reply = await asyncio.wait_for(self.session.exchange(
                "GET_PARAMETER", content_type="text/parameters", body="volume\r\n",
                allow_error=True), 1.2)
            body = reply.body
            if isinstance(body, bytes):
                body = body.decode("ascii", "ignore")
            match = re.search(r"volume:\s*(-?[0-9.]+)", body or "")
            if reply.code == 200 and match and -144 <= float(match[1]) <= 0:
                self.level = round(dbfs_to_pct(float(match[1])))
        except (OSError, ValueError, asyncio.TimeoutError):
            pass

    def feed(self, pcm):
        if self.reader:
            self.reader.feed(pcm)


def output_glyph(config):
    service = config.get_service(Protocol.RAOP)
    model = service.properties.get("am") or ""
    if model.startswith("MacBook") or (model.startswith("Mac") and "MacBook" in config.name):
        return "laptop"
    if model.startswith("AudioAccessory5,"):
        return "homepodMini"
    if model.startswith("AudioAccessory"):
        return "homepod"
    return "speaker"


def update_devices(devices, seen, updated, sinks, now):
    # Keep one missed discovery round, but never evict a connected sink.
    for key in list(devices):
        if key not in sinks and now - seen.get(key, 0) >= 45:
            devices.pop(key)
            seen.pop(key, None)
    for key, config in updated.items():
        seen[key] = now
        devices[key] = config
    for key, sink in sinks.items():
        devices.setdefault(key, sink.config)


async def bridge(args, devices):
    proc = await asyncio.create_subprocess_exec(
        "python3", "-u", str(Path(__file__).with_name("airplay_tv.py")), args.capture, args.data,
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
    sinks = {}

    def publish(ack=False, error=False):
        for key, sink in list(sinks.items()):
            if sink.task.done():
                if not sink.task.cancelled():
                    error = error or sink.task.exception() is not None
                del sinks[key]
        state = dict(devices={k: v.name for k, v in devices.items()},
                     glyphs={k: output_glyph(v) for k, v in devices.items()},
                     remote=[k for k, v in sinks.items() if v.ready.is_set()],
                     connecting=[k for k, v in sinks.items() if not v.ready.is_set()],
                     capture=bool(sinks), ack=ack, error=error)
        state["volumes"] = {k: v.level for k,v in sinks.items()
                            if v.ready.is_set() and getattr(v, "level", None) is not None}
        state["metrics"] = {k: dict(v.timing, render_ms=v.session.render_ms, steady_ms=v.reader.measure_queue(), queued_ms=round(len(v.reader.data)*250/v.reader.rate),
                                    input_hz=v.reader.input_rate, underflows=v.reader.underflows, dropped_frames=v.reader.dropped)
                            for k, v in sinks.items() if v.reader}
        proc.stdin.write(json.dumps(state).encode() + b"\n")

    async def adjust(key, delta):
        sink = sinks.get(key)
        if not sink or not sink.ready.is_set():
            return
        try:
            await sink.volume(delta)
        except Exception:
            if not sink.task.done():
                publish(error=True)
            return
        if sinks.get(key) is sink:
            publish()

    def schedule(coro):
        task = asyncio.create_task(coro)
        tasks.add(task)
        task.add_done_callback(tasks.discard)

    async def toggle(action):
        command, _, target = action.partition("_")
        asynchronous = command in ("join", "leave")
        key = target if asynchronous else action
        if key in sinks or command == "leave":
            if command != "join" and key in sinks:
                sinks.pop(key).task.cancel()
            publish(True)
            return
        if key not in devices:
            publish(True, True)
            return
        sink = sinks[key] = Receiver(devices[key], load_timing(args.data))
        # Release the command socket now so a second press can abort the handshake.
        publish(asynchronous)
        ready = asyncio.create_task(sink.ready.wait())
        try:
            await asyncio.wait([ready, sink.task], timeout=6, return_when=asyncio.FIRST_COMPLETED)
        finally:
            ready.cancel()
        if asynchronous and sinks.get(key) is not sink:
            return
        failed = not sink.ready.is_set() or sink.task.done()
        if failed:
            sink.task.cancel()
            sinks.pop(key, None)
        publish(not asynchronous, failed)
        if not failed and hasattr(sink, "volume"):
            schedule(adjust(key, 0))

    async def heartbeat():
        while True:
            publish()
            await proc.stdin.drain()
            await asyncio.sleep(1)

    async def refresh():
        if devices:
            await asyncio.sleep(15)
        seen = {key: time.monotonic() for key in devices}
        while True:
            try:
                updated = await asyncio.wait_for(discover(), timeout=7)
            except (OSError, asyncio.TimeoutError):
                updated = {}
            update_devices(devices, seen, updated, sinks, time.monotonic())
            publish()
            await asyncio.sleep(15)

    tasks = {asyncio.create_task(heartbeat()), asyncio.create_task(refresh())}
    try:
        while line := await proc.stdout.readline():
            if not line.endswith(b"\n"):
                break  # Transport closed mid-frame.
            msg = json.loads(line)
            if "pcm" in msg:
                pcm = base64.b64decode(msg["pcm"])
                for sink in sinks.values():
                    sink.feed(pcm)
            elif "volume" in msg:
                for key in msg["volume"]:
                    schedule(adjust(key, msg["delta"]))
            elif "toggle" in msg:
                schedule(toggle(msg["toggle"]))
            elif "sync" in msg:
                print("ARC timing", msg["sync"], file=sys.stderr)
    finally:
        pending = list(tasks) + [sink.task for sink in sinks.values()]
        for task in pending:
            task.cancel()
        proc.stdin.close()
        await asyncio.gather(*pending, return_exceptions=True)
        await proc.wait()


async def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--data", default="/var/lib/tvos-suite")
    parser.add_argument("--capture", choices=["MixerCapture", "SoundEngineCapture"], default="MixerCapture")
    args = parser.parse_args()
    if args.list:
        devices = await discover()
        print({key: cfg.name for key, cfg in devices.items()}, flush=True)
    else:
        await bridge(args, {})


if __name__ == "__main__":
    asyncio.run(main())
