"""Serve one live graphics patch to the visible sampled overlay over a private socket."""
import ctypes
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
from threading import Event
import time

from app_frames import CACHE, SURFACE, call

LIBRARY = Path('/media/developer/apps/usr/palm/applications/io.github.myhades.tvossuite/app/platform/webos/center/libcenterpixels.so')


class CenterFrames:
    def __init__(self, checks=None):
        self.pool = ThreadPoolExecutor(max_workers=1)
        # The graphics worker can be occupied by an existing HUD stream.
        # Reuse the shell's capture queue for the app-scoped decision so the
        # next overlay can connect while the compositor replies.
        self.checks = checks or self.pool
        self.stop = Event()
        self.session = None
        self.pending_grant = None
        self.marker = None
        for path in CACHE.glob('*.center*.sock'):
            path.unlink(missing_ok=True)

    @staticmethod
    def authorized(app):
        # Only the app-scoped capture decision is used. Avoid a full BMP write.
        with tempfile.TemporaryDirectory(dir=CACHE) as guard:
            result = call(SURFACE + 'captureCompositorOutput',
                          {'appId': app, 'format': 'JPG', 'output': guard + '/scope.jpg'})
        return bool(result.get('returnValue'))

    def prepare(self, app, token, sample=None):
        self.discard_grant()

        def check():
            # A key-down capture is queued before this check. Reuse an
            # in-flight one only if it succeeded for this exact gesture.
            if (sample and sample.done() and not sample.cancelled() and
                    sample.exception() is None and sample.result()):
                return True
            return self.authorized(app)

        self.pending_grant = (app, token, self.checks.submit(check))

    def discard_grant(self):
        if self.pending_grant:
            self.pending_grant[2].cancel()
            self.pending_grant = None

    def observe(self, app, overlay_visible, floating_visible=False):
        role = "panel" if overlay_visible else "hud" if floating_visible else None
        session = (app, role) if app and role else None
        if self.pending_grant and app != self.pending_grant[0]:
            self.discard_grant()
        if session == self.session:
            return
        self.stop.set()
        if self.marker:
            self.marker.unlink(missing_ok=True)
            self.marker = None
        self.session = session
        if not session:
            return
        token = f"{time.monotonic_ns()}.center"
        grant = None
        if role == "panel" and self.pending_grant and app == self.pending_grant[0]:
            _, token, grant = self.pending_grant
            self.pending_grant = None
        self.stop = Event()
        self.marker = CACHE / "commands" / (token + "." + role)
        self.pool.submit(self.stream, app, token, self.stop, grant, self.marker)

    def stream(self, app, token, stop, grant, marker):
        path = CACHE / (token + '.sock')
        pending = CACHE / (token + '.pending.sock')
        try:
            # Respect the system's app-scoped capture decision before opening
            # the graphics-only stream. Never request a video plane.
            if stop.is_set():
                return
            with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as listener:
                listener.bind(str(pending))
                listener.listen(1)
                # A bound socket can refuse connections until listen succeeds.
                pending.replace(path)
                if stop.is_set():
                    return
                marker.touch()
                listener.settimeout(.15)
                while not stop.is_set():
                    try:
                        client, _ = listener.accept()
                    except socket.timeout:
                        continue
                    with client:
                        try:
                            self.serve_client(client, app, token, stop, grant)
                        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
                            print('Overlay sample client stopped:', type(error).__name__, flush=True)
                        grant = None
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
            print('Control Center sampling stopped:', type(error).__name__, flush=True)
        finally:
            marker.unlink(missing_ok=True)
            pending.unlink(missing_ok=True)
            path.unlink(missing_ok=True)

    def serve_client(self, client, app, token, stop, grant):
        # Floating launch covers share the window type but never connect.
        # Authorize the actual foreground owner only when a HUD consumes glass.
        if stop.is_set():
            return
        allowed = grant.result() if grant is not None else self.authorized(app)
        seed = grant is not None and time.monotonic_ns() - int(token.split(".")[0]) < 700_000_000
        if stop.is_set():
            return
        if not allowed:
            client.send(b'U')
            return
        client.settimeout(1)
        hello = client.recv(3)
        if len(hello) != 2 or hello[:1] != b'H' or hello[1] not in (56, 112, 168):
            return
        columns = hello[1]
        client.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, columns * (columns * 45 // 28) * 3 + 1024)
        pixels = ctypes.CDLL(str(LIBRARY))
        patch = ctypes.create_string_buffer(columns * (columns * 45 // 28) * 3)
        if pixels.center_open():
            client.send(b'U')
            return
        try:
            self.frames(client, pixels, patch, columns, stop, seed=seed)
        finally:
            pixels.center_close()

    @staticmethod
    def frames(client, pixels, patch, columns, stop, seed=True):
        client.settimeout(.15)
        trace = (CACHE / 'trace-center').exists()
        stats = []
        previous = None
        misses = 0
        try:
            client.send(b'R' + patch.raw if seed and pixels.center_initial_sample_full(columns, patch) else b'D')
            plan_bytes = columns * (columns * 45 // 28) * 4
            ticket = plan = captured = None
            while not stop.is_set():
                try:
                    packet = client.recv(5 + plan_bytes + 1)
                except socket.timeout:
                    continue
                if len(packet) < 5:
                    break
                seq, = struct.unpack_from('<I', packet, 1)
                if ticket is None:
                    ticket = seq
                if seq != ticket:
                    break
                if packet[:1] == b'C' and len(packet) in (5, 13) and captured is None:
                    start = time.monotonic_ns()
                    phase = seq % 8
                    score = ctypes.c_int()
                    # The packet may have waited behind another decode. Aim at
                    # this submission's scanout rather than restarting the delay.
                    presented = struct.unpack_from('<Q', packet, 5)[0] if len(packet) == 13 else start
                    phase_delay = .014
                    remaining = max(0., phase_delay - max(0, start-presented) * 1e-9)
                    if stop.wait(remaining):
                        break
                    acquire = time.monotonic_ns()
                    captured = pixels.center_capture(phase, ctypes.byref(score))
                    first_end = time.monotonic_ns()
                    for _ in range(2):
                        if captured != 0 or time.monotonic_ns()-start > 31_000_000 or stop.wait(.0015):
                            break
                        captured = pixels.center_capture(phase, ctypes.byref(score))
                    if captured < 0:
                        break
                elif packet[:1] == b'P' and len(packet) in (5, 5 + plan_bytes) and plan is None:
                    plan = packet[5:]
                else:
                    break
                if captured is None or plan is None:
                    continue
                # One transaction owns the capture surface. Its foreground can
                # arrive before or after presentation, even after a tap retry.
                decode_start = time.monotonic_ns() if trace else 0
                rc = pixels.center_decode_full(columns, plan, patch) if captured and plan else 0
                end = time.monotonic_ns()
                ticket = plan = captured = None
                if rc < 0 or stop.is_set():
                    break
                data = patch.raw if rc == 2 else None
                kind = b'M' if rc == 0 else b'B' if rc == 1 else b'S' if previous == data else b'F'
                misses = misses + 1 if kind == b'M' else 0
                if kind == b'B' or misses >= 5:
                    previous = None
                elif kind == b'F':
                    previous = data
                client.send(kind + struct.pack('<I', seq) + (data if kind == b'F' else b''))
                if trace and len(stats) < 6000:
                    stats.append((seq, phase, kind.decode(), start, end, score.value, acquire, first_end, presented, decode_start))
        finally:
            if trace:
                (CACHE / 'center-samples.json').write_text(json.dumps(stats))

    def close(self):
        if self.marker:
            self.marker.unlink(missing_ok=True)
        self.discard_grant()
        self.stop.set()
        self.pool.shutdown(wait=True)
