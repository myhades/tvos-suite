"""Run on Linux with python3 tests/platform/test_center_frame_pairing.py."""
import ctypes
from pathlib import Path
import socket
import struct
import sys
from time import monotonic, monotonic_ns, sleep
import tempfile
from threading import Event, Thread

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "app/platform/webos/shell"))
import center_frames


class Graphics:
    def __init__(self):
        self.captured = Event()
        self.calls = []

    def center_initial_sample_full(self, columns, patch):
        return 0

    def center_capture(self, phase, score):
        self.phase = phase
        self.captured.set()
        return 1

    def center_decode_full(self, columns, plan, patch):
        self.calls.append((self.phase, plan[0]))
        patch[0] = plan[0]
        return 2


def check(columns):
    graphics = Graphics()
    count = columns * (columns * 45 // 28)
    stop = Event()
    with tempfile.TemporaryDirectory() as tmp:
        center_frames.CACHE = Path(tmp)
        client, worker = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with client, worker:
            client.settimeout(2)
            thread = Thread(target=center_frames.CenterFrames.frames,
                            args=(worker, graphics, ctypes.create_string_buffer(3*count), columns, stop))
            thread.start()
            try:
                assert client.recv(1) == b"D"
                def request(kind, seq, payload=b""):
                    client.sendall(struct.pack("<cI", kind, seq) + payload)

                # The first graphics read must complete while its GPU readback is still outstanding.
                request(b"C", 1, struct.pack("<Q", monotonic_ns()))
                assert graphics.captured.wait(1)
                request(b"P", 1, bytes([11]) * (4*count))
                assert client.recv(3*count+5)[:6] == struct.pack("<cIB",b"F",1,11)

                request(b"P", 2, bytes([22]) * (4*count))
                request(b"C", 2, struct.pack("<Q", monotonic_ns()))
                assert client.recv(3*count+5)[:6] == struct.pack("<cIB",b"F",2,22)

                request(b"C", 3)
                request(b"P", 3)
                assert client.recv(5) == struct.pack("<cI",b"M",3)

                # Both halves of the next presentation can already be waiting
                # in the socket while the worker is still decoding the first.
                for tag in (4, 5):
                    request(b"C", tag)
                    request(b"P", tag, bytes([tag]) * (4*count))
                for tag in (4, 5):
                    assert client.recv(3*count+5)[:6] == struct.pack("<cIB",b"F",tag,tag)

                request(b"P", 6, bytes([44]) * (4*count))
                request(b"C", 7)
                thread.join(1)
                assert not thread.is_alive()
                assert graphics.calls == [(1,11),(2,22),(4,4),(5,5)]
            finally:
                stop.set()
                thread.join(2)


for width in (56,112,168):
    check(width)



def check_overlay_ownership():
    with tempfile.TemporaryDirectory() as tmp:
        center_frames.CACHE = Path(tmp)
        (Path(tmp) / "commands").mkdir()
        server = center_frames.CenterFrames()
        owners = []

        def deny(owner):
            owners.append(owner)
            return False

        server.authorized = deny
        try:
            def open_denied(owner, center, floating):
                server.observe(owner, center, floating)
                marker = server.marker
                path = Path(tmp) / (marker.stem + ".sock")
                deadline = monotonic() + 3
                while not path.exists() and monotonic() < deadline:
                    sleep(.01)
                with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as client:
                    client.settimeout(2)
                    client.connect(str(path))
                    assert client.recv(1) == b"U"
                return marker

            hud = open_denied("first", False, True)
            assert hud.suffix == ".hud"
            assert open_denied("first", False, True) == hud
            panel = open_denied("first", True, True)
            assert panel.suffix == ".panel" and not hud.exists()
            other = open_denied("second", True, False)
            assert other != panel and not panel.exists()
            restored = open_denied("second", False, True)
            assert not other.exists()
            server.observe(None, False)
            assert not restored.exists() and server.session is None
            assert owners == ["first", "first", "first", "second", "second"]
        finally:
            server.close()


check_overlay_ownership()
