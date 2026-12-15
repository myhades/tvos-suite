"""Local LG capture and audio picker endpoint."""
from concurrent.futures import ThreadPoolExecutor
import audioop
import base64
import fcntl
import json
import os
from pathlib import Path
import selectors
import threading
import queue
import socket
import subprocess
import sys
import time

sys.path.insert(0, sys.argv[2])
from audio_routes import DATA, call, current
from airplay_video import VideoSync
from airplay_timing import OutputSync, load_timing, local_steps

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


def run(name):
    os.umask(0o077)
    lock = open(DATA / "audio_routes.py", "rb")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    ADDRESS.unlink(missing_ok=True)
    listener = socket.socket(socket.AF_UNIX)
    listener.bind(str(ADDRESS))
    listener.listen(4)
    poll = selectors.DefaultSelector()
    poll.register(listener, selectors.EVENT_READ)
    poll.register(sys.stdin, selectors.EVENT_READ)
    state = {"devices": {}, "remote": []}
    applied = ("", 0)
    video = VideoSync(call)
    video_job = None
    route = ""
    muted_here = False
    recorder = pending = None
    delay = OutputSync(call)
    # Luna calls can outlast an entire PCM buffer. Keep them off the audio loop.
    control = ThreadPoolExecutor(max_workers=1)
    heartbeat = power_check = last_use = time.monotonic()
    buffer = b""
    try:
        while time.monotonic() - heartbeat < 8:
            if not recorder and time.monotonic() - last_use > 60:
                break
            if recorder:
                last_use = time.monotonic()
            if recorder and time.monotonic() >= power_check:
                route = current()
                power_check = time.monotonic() + 3
                if call("com.webos.service.tvpower/power/getPowerState").get("state") != "Active":
                    break
            for key, _ in poll.select(1):
                if key.fileobj is listener:
                    peer, _ = listener.accept()
                    last_use = time.monotonic()
                    peer.settimeout(1)
                    action = peer.recv(128).decode().strip()
                    error = False
                    if action == "local" and state["remote"]:
                        if muted_here:
                            muted_here = not mute(False)
                            error = muted_here
                        elif call("com.webos.audio/getVolume").get("muteStatus") is False:
                            muted_here = mute(True)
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
                elif key.fileobj is sys.stdin:
                    data = os.read(0, 65536)
                    if not data:
                        return
                    buffer += data
                    while b"\n" in buffer:
                        line, buffer = buffer.split(b"\n", 1)
                        state = json.loads(line)
                        heartbeat = time.monotonic()
                        if state["remote"]:
                            if not route:
                                route = current()
                            estimate = local_steps(route, state, load_timing(DATA))
                            target = ("", 0) if muted_here else (route, estimate)
                        else:
                            target = ("", 0)
                            estimate = 0
                            route = ""
                        if target != applied:
                            control.submit(delay.apply, *target)
                            applied = target
                        if state["remote"] or video.identity or video_job:
                            if video_job is None or video_job.done() or not state["remote"]:
                                video_job = control.submit(delay.sync_video, video, route, estimate, muted_here)
                                if not state["remote"]:
                                    video_job = None
                            state["videoDelayMs"] = video.extra_ms
                        if not state["remote"] and muted_here:
                            muted_here = not mute(False)
                        if state["capture"] and not recorder:
                            if call("com.webos.service.tvpower/power/getPowerState").get("state") != "Active":
                                return
                            send(sync=call("com.webos.service.audio/tv/getArcAvSyncTime"))
                            power_check = time.monotonic() + 3
                            recorder = subprocess.Popen(["arecord", "-q", "-D", capture_device(name),
                                "--buffer-time=120000", "-t", "raw", "-f", "S32_LE", "-c2", "-r48000"], stdout=subprocess.PIPE)
                            frames = queue.Queue(maxsize=8)
                            reader, notify = socket.socketpair()
                            notify.setblocking(False)
                            poll.register(reader, selectors.EVENT_READ)
                            threading.Thread(target=pump_pcm, args=(recorder, frames, notify), daemon=True).start()
                        elif not state["capture"] and recorder:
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
        control.shutdown(wait=True)
        video.apply(0)
        delay.apply("", 0)
        if muted_here:
            mute(False)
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
