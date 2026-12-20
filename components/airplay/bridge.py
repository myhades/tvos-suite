"""Local LG capture and audio picker endpoint."""
from concurrent.futures import ThreadPoolExecutor
import audioop
import base64
import fcntl
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import selectors
import signal
import threading
import queue
import socket
import subprocess
import sys
import time

from bus import call, current
from video import VideoSync, owner
from timing import OutputSync, load_timing, local_steps, output_delay, pcm_only, mixer_node

DATA = Path(sys.argv[2]) if __name__ == "__main__" else Path("/var/lib/tvos-suite")
ADDRESS = DATA / "airplay.sock"


def capture_device(name):
    if name not in ("MixerCapture", "SoundEngineCapture"):
        raise ValueError("Invalid playback monitor")
    for line in Path("/proc/asound/pcm").read_text().splitlines():
        index, _, description = line.partition(":")
        if description.strip().startswith(name + " ") and "capture" in description:
            return "hw:%d,%d" % tuple(map(int, index.split("-")))
    raise RuntimeError("No matching playback monitor")


def mute(value):
    uri = "com.webos.audio/"
    call(uri + "setMuted", {"muted": value})
    return call(uri + "getVolume").get("muteStatus") is value


def send(**data):
    print(json.dumps(data), flush=True)


def pump_pcm(process, frames, notify):
    # Never block the ALSA reader on sender backpressure or a slow Luna reply.
    try:
        while True:
            data = process.stdout.read(3840)
            if not data:
                break
            if frames.full():
                try:
                    frames.get_nowait()
                except queue.Empty:
                    pass
            frames.put_nowait((time.monotonic_ns(), audioop.lin2lin(data, 4, 2)))
            try:
                notify.send(b".")
            except BlockingIOError:
                pass
    except OSError:
        pass
    finally:
        notify.close()


log = logging.getLogger("airplay")


class Recovery:
    """Write before changing a sink. Only persistent LG settings survive reboot."""

    def __init__(self, directory):
        self.path = directory / "airplay-restore.json"
        self.lock = threading.Lock()
        self.boot = Path("/proc/sys/kernel/random/boot_id").read_text().strip()
        self.entries = json.loads(self.path.read_bytes()) if self.path.is_file() else {}

    def set(self, key, **values):
        with self.lock:
            entries = self.entries.copy()
            if values:
                entries[key] = dict(values, boot=self.boot)
            else:
                entries.pop(key, None)
            if entries == self.entries:
                return
            if entries:
                temp = self.path.with_suffix(".tmp")
                with temp.open("w") as out:
                    json.dump(entries, out)
                    out.flush()
                    os.fsync(out.fileno())
                temp.replace(self.path)
            else:
                self.path.unlink(missing_ok=True)
            directory = os.open(self.path.parent, os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
            self.entries = entries

    def recover(self):
        if not self.entries:
            return
        delay, video = OutputSync(call, self), VideoSync(call, self)
        for controller in delay.controllers.values():
            record = self.entries.get(controller.key)
            if record:
                controller.source = record["source"]
                controller.original = record["original"]
                controller.applied = record["applied"]
        for key in ("mixer", "video", "mute"):
            if key in self.entries and self.entries[key]["boot"] != self.boot:
                self.set(key)
        mixer = self.entries.get("mixer")
        if mixer:
            node = mixer_node(mixer["route"])
            if node and node.parent.name == mixer["node"]:
                delay.mixer.node = node
                delay.mixer.original, delay.mixer.applied = mixer["original"], mixer["applied"]
            else:
                self.set("mixer")
        frame = self.entries.get("video")
        if frame:
            node, device, app = frame["identity"]
            if owner(app) == tuple(device):
                video.identity = (node, tuple(device), app)
                video.original, video.applied = frame["original"], frame["applied"]
            else:
                self.set("video")
        restore_sync(delay, video)
        if "mute" in self.entries:
            self.release_mute()
        if self.entries:
            raise RuntimeError("AirPlay restoration pending")

    def release_mute(self):
        route = current()
        if not route:
            return False
        if route != self.entries["mute"]["route"]:
            self.set("mute")
            return True
        status = call("com.webos.audio/getVolume").get("muteStatus")
        if status is False or (status is True and mute(False)):
            self.set("mute")
            return True
        return False


def restore_sync(delay, video):
    # The media service may be between pipelines when the last receiver
    # disconnects. Retry transient failures without blocking the PCM thread.
    for pause in (0, .15, .45):
        if pause:
            time.sleep(pause)
        video.apply(0)
        try:
            delay.apply("", 0)
        except OSError:
            log.warning("output unavailable during restore")
            continue
        if not delay.needs_restore() and video.identity is None:
            log.info("disconnected, sync restored")
            return
    log.warning("sync restoration incomplete")


def reconcile(delay, video, state, remote_only):
    # Serialized with delay restoration. Do not block the PCM pump on Luna calls.
    if not state["remote"]:
        restore_sync(delay, video)
        return
    route = current()
    if not route:
        log.warning("output temporarily unavailable")
        return
    estimate = local_steps(route, state, load_timing(DATA))
    pcm = pcm_only(call("com.webos.media/getActivePipelines"))
    if pcm is None and not remote_only:
        return
    if pcm:
        video.apply(0)
    delay.apply(route, 0 if remote_only else estimate, output_delay(route), pcm=pcm)
    measured = output_delay(route)
    if not pcm:
        delay.sync_video(video, route, estimate, remote_only)
    controller = delay.controllers.get("external_arc" if route == "external_earc" else route)
    log.info("route=%s pcm=%s remoteOnly=%s targetMs=%s dspMs=%s setting=%s repairs=%s blocked=%s videoMs=%s metrics=%s",
             route, pcm, remote_only, estimate*5, measured, controller and controller.applied,
             controller and controller.repairs, controller and controller.blocked, video.extra_ms, list(state.get("metrics", {}).values()))


class VolumeReports:
    """Follow confirmed local changes. External CEC levels come from EIM, never master gain."""
    def __init__(self):
        self.route = ""
        self.level = None
        self.arc_level = None
        self.arc = False
        self.muted = False
        self.observers = {}

    def observe(self, poll, enable):
        if enable and not self.observers:
            for name, uri in (("master", "com.webos.service.audio/master/getVolume"),
                              ("arc", "com.webos.service.eim/getArcVolume")):
                proc = subprocess.Popen(["luna-send", "-i", "luna://" + uri, '{"subscribe":true}'],
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
                self.observers[proc.stdout] = (name, proc)
                poll.register(proc.stdout, selectors.EVENT_READ)
        elif not enable and self.observers:
            for stream in list(self.observers):
                self.close(poll, stream)
            self.level = self.arc_level = None
            self.route = ""

    def close(self, poll, stream):
        poll.unregister(stream)
        _, proc = self.observers.pop(stream)
        proc.terminate()
        proc.wait(timeout=2)
        proc.stdin.close()
        proc.stdout.close()

    def change(self, name, data):
        if name == "master":
            status = data.get("volumeStatus") or {}
            route = status.get("soundOutput")
            if not route:
                return 0
            arc = route in ("external_arc", "external_earc") and status.get("externalDeviceControl") and not status.get("volumeSyncable")
            muted = bool(status.get("muteStatus"))
            if route != self.route or arc != self.arc or self.muted != muted:
                self.level = self.arc_level if not self.route and arc else None
            self.route, self.arc, self.muted = route, arc, muted
            if arc:
                return 0
            level = status.get("volume")
        else:
            level = data.get("Volume")
            if type(level) is int and 0 <= level <= 100:
                self.arc_level = level
            if not self.arc:
                return 0
        if type(level) is not int or not 0 <= level <= 100:
            return 0
        previous, self.level = self.level, level
        if self.muted or previous is None or abs(previous - level) > 10:
            return 0
        return level - previous


def run(name):
    os.umask(0o077)
    lock = open(DATA / "airplay.lock", "a")
    fcntl.flock(lock, fcntl.LOCK_EX if name == "--recover" else fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        log.setLevel(logging.INFO)
        folder = Path("/tmp/tvos-suite-app-frames")
        folder.mkdir(exist_ok=True, mode=0o700)
        handler = RotatingFileHandler(folder / "airplay.log", maxBytes=131072, backupCount=1)
        handler.setFormatter(logging.Formatter("%(asctime)s %(message)s"))
        log.addHandler(handler)
    except OSError:
        pass
    recovery = Recovery(DATA)
    recovery.recover()
    if name == "--recover":
        return
    ADDRESS.unlink(missing_ok=True)
    listener = socket.socket(socket.AF_UNIX)
    listener.bind(str(ADDRESS))
    listener.listen(4)
    poll = selectors.DefaultSelector()
    poll.register(listener, selectors.EVENT_READ)
    poll.register(sys.stdin, selectors.EVENT_READ)
    state = {"devices": {}, "remote": []}
    reports = VolumeReports()
    video = VideoSync(call, recovery)
    sync_job = None
    syncing = False
    muted_here = False
    recorder = pending = None
    delay = OutputSync(call, recovery)
    # Luna calls can outlast an entire PCM buffer. Keep them off the audio loop.
    control = ThreadPoolExecutor(max_workers=1)
    buffer = b""
    stopping = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stopping.set())
    heartbeat = time.monotonic()
    try:
        while not stopping.is_set() and time.monotonic() - heartbeat < 8:
            if sync_job and sync_job.done():
                if sync_job.exception():
                    log.error("sync failed: %s", type(sync_job.exception()).__name__)
                sync_job = None
            for key, _ in poll.select(1):
                if key.fileobj is listener:
                    peer, _ = listener.accept()
                    peer.settimeout(1)
                    action = peer.recv(128).decode().strip()
                    error = False
                    if action.startswith(("up_airplay_", "down_airplay_")):
                        direction, target = action.split("_", 1)
                        if target in state["remote"] and len(state["remote"]) + int(not muted_here) >= 2:
                            send(volume=[target], delta=2 if direction == "up" else -2)
                        else:
                            error = True
                    elif action == "local" and state["remote"]:
                        if muted_here:
                            muted_here = not recovery.release_mute()
                            error = muted_here
                        elif call("com.webos.audio/getVolume").get("muteStatus") is False:
                            route = current()
                            if route:
                                recovery.set("mute", route=route)
                                muted_here = mute(True)
                                if not muted_here:
                                    recovery.release_mute()
                            error = not muted_here
                        else:
                            error = True
                    elif not pending and (action in state["devices"] or
                                          action.startswith("leave_airplay_") or
                                          (action.startswith("join_airplay_") and action[5:] in state["devices"])):
                        pending = peer
                        send(toggle=action)
                        continue
                    elif action != "read":
                        error = True
                    reply(peer, state, muted_here, error)
                elif key.fileobj in reports.observers:
                    stream = key.fileobj
                    line = stream.readline()
                    if not line:
                        reports.close(poll, stream)
                        continue
                    try:
                        delta = reports.change(reports.observers[stream][0], json.loads(line))
                    except (ValueError, AttributeError):
                        continue
                    if delta and not muted_here and state["remote"]:
                        send(volume=state["remote"], delta=delta)
                elif key.fileobj is sys.stdin:
                    data = os.read(0, 65536)
                    if not data:
                        return
                    buffer += data
                    while b"\n" in buffer:
                        line, buffer = buffer.split(b"\n", 1)
                        state = json.loads(line)
                        heartbeat = time.monotonic()
                        reports.observe(poll, bool(state["remote"]))
                        if state["remote"] and not sync_job:
                            sync_job = control.submit(reconcile, delay, video, state, muted_here)
                            syncing = True
                        elif not state["remote"] and syncing:
                            sync_job = control.submit(reconcile, delay, video, state, False)
                            syncing = False
                        state["videoDelayMs"] = video.extra_ms
                        if state.get("error"):
                            log.warning("receiver connection failed")
                        if not state["remote"] and muted_here:
                            muted_here = not recovery.release_mute()
                        if state["capture"] and not recorder:
                            if call("com.webos.service.tvpower/power/getPowerState").get("state") not in ("Active", "Screen Saver"):
                                return
                            log.info("capture start %s", name)
                            send(sync=call("com.webos.service.audio/tv/getArcAvSyncTime"))
                            recorder = subprocess.Popen(["arecord", "-q", "-D", capture_device(name),
                                "--buffer-time=120000", "-t", "raw", "-f", "S32_LE", "-c2", "-r48000"], stdout=subprocess.PIPE)
                            frames = queue.Queue(maxsize=8)
                            reader, notify = socket.socketpair()
                            notify.setblocking(False)
                            poll.register(reader, selectors.EVENT_READ)
                            threading.Thread(target=pump_pcm, args=(recorder, frames, notify), daemon=True).start()
                        elif not state["capture"] and recorder:
                            log.info("capture stop")
                            poll.unregister(reader)
                            reader.close()
                            recorder.terminate()
                            recorder.wait(timeout=2)
                            recorder = None
                        if pending and state.get("ack"):
                            reply(pending, state, muted_here, state.get("error", False))
                            pending = None
                elif recorder and key.fileobj is reader:
                    if not reader.recv(4096):
                        return
                    for _ in range(frames.qsize()):
                        try:
                            stamp, chunk = frames.get_nowait()
                        except queue.Empty:
                            break
                        send(pcm=base64.b64encode(chunk).decode(), stamp=stamp)
    finally:
        if recorder:
            log.info("sender exiting while capturing")
        reports.observe(poll, False)
        control.shutdown(wait=True)
        restore_sync(delay, video)
        if muted_here:
            recovery.release_mute()
        if recorder:
            recorder.terminate()
        ADDRESS.unlink(missing_ok=True)


def reply(peer, state, muted, error):
    with peer:
        try:
            peer.sendall(json.dumps(dict(state, local=not muted, error=error)).encode() + b"\n")
        except OSError:
            pass


if __name__ == "__main__":
    run(sys.argv[1])
