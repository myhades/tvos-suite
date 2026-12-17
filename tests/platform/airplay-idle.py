"""Run with the system Python on Linux, without speakers or pyatv."""
from pathlib import Path
import json
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest


@unittest.skipUnless(sys.platform == "linux", "The TV helper needs Unix sockets and pipe polling")
class IdleBridge(unittest.TestCase):
    def test_confirmed_volume(self):
        from unittest.mock import patch
        root = Path(__file__).resolve().parents[2]
        with patch.object(sys, "argv", ["test", "MixerCapture", str(root / "app/platform/webos")]):
            sys.path.insert(0, str(root / "app/platform/webos"))
            sys.path.insert(0, str(root / "components/airplay"))
            from airplay_tv import VolumeReports
        reports = VolumeReports()
        def master(route, value):
            return reports.change("master", dict(volumeStatus=dict(
                volume=value, soundOutput=route, externalDeviceControl=route=="external_arc",
                volumeSyncable=False)))
        def arc(value):
            return reports.change("arc", {"Volume":value})
        self.assertEqual(arc(8),0)
        self.assertEqual(master("external_arc",92),0)
        self.assertEqual(arc(9),1)
        self.assertEqual(master("external_arc",92),0)
        self.assertEqual(arc(9),0)
        self.assertEqual(arc(7),-2)
        self.assertEqual(master("tv_speaker",4),0)
        self.assertEqual(arc(20),0)
        self.assertEqual(master("tv_speaker",5),1)
        self.assertEqual(master("tv_speaker",92),0)

    def test_idle_heartbeat_and_catalog(self):
        with tempfile.TemporaryDirectory() as root:
            data = Path(root)
            (data / "audio_bus.py").write_text(
                "from pathlib import Path\nDATA = Path(__file__).parent\n"
                "def call(*args): return dict(state='Active')\n"
                "def current(): return 'tv_speaker'\n")
            helper = Path(__file__).resolve().parents[2] / "components/airplay/airplay_tv.py"
            for module in ("airplay_tv.py", "airplay_timing.py", "airplay_video.py"):
                shutil.copyfile(helper.with_name(module),data/module)
            helper=data/"airplay_tv.py"
            with subprocess.Popen([sys.executable, "-B", str(helper), "MixerCapture", root],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
                try:
                    state = dict(devices={"test":"Dining"}, remote=[], capture=False)
                    payload = (json.dumps(state) + "\n").encode()
                    proc.stdin.write(payload[:9])
                    proc.stdin.flush()
                    proc.stdin.write(payload[9:] + payload)
                    proc.stdin.flush()
                    deadline = time.monotonic() + 4
                    while time.monotonic() < deadline and proc.poll() is None:
                        with socket.socket(socket.AF_UNIX) as peer:
                            peer.settimeout(1)
                            try:
                                peer.connect(str(data / "airplay.sock"))
                            except (FileNotFoundError, ConnectionRefusedError):
                                time.sleep(.025)
                                continue
                            peer.sendall(b"read\n")
                            result = json.loads(peer.recv(4096))
                            if result["devices"]:
                                break
                    else:
                        self.fail("idle catalog unavailable")
                    self.assertEqual(result["devices"], state["devices"])
                    self.assertFalse(result["capture"])
                    proc.stdin.close()
                    self.assertEqual(proc.wait(timeout=3), 0)
                finally:
                    if proc.poll() is None:
                        proc.terminate()


if __name__ == "__main__":
    unittest.main()
