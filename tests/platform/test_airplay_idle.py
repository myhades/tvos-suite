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
    def test_crash_recovery(self):
        from unittest.mock import patch
        root = Path(__file__).resolve().parents[2]
        sys.path[:0] = [str(root/"app/platform/webos/audio"), str(root/"components/airplay")]
        import bridge as sender
        from timing import OutputSync
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=4, avSyncSpeaker=2)
            def call(uri, params=None):
                values.update(params.get("settings", {}))
                return dict(settings=values.copy(), returnValue=True, dimension=dict(audioInput="media"))

            with patch.object(sender, "call", call):
                journal = sender.Recovery(directory)
                sync = OutputSync(call, journal)
                sync.apply("external_arc", 14)
                self.assertEqual(values["avSyncSpdif"], 18)
                # Reconstruct from disk only, with an intervening cold boot.
                journal.set("mute", route="external_arc")
                fresh = sender.Recovery(directory)
                fresh.boot = "another-boot"
                fresh.recover()
                self.assertEqual(values["avSyncSpdif"], 4)
                self.assertFalse(journal.path.exists())
                sync = OutputSync(call, sender.Recovery(directory))
                sync.apply("tv_speaker", 42)
                values["avSyncSpeaker"] = 7
                sender.Recovery(directory).recover()
                self.assertEqual(values["avSyncSpeaker"], 7)
                self.assertFalse(journal.path.exists())

                journal = sender.Recovery(directory)
                journal.set("mute", route="external_arc")
                journal.set("video", identity=["0", [1,2], "netflix"], original=0, applied=70)
                with patch.object(sender, "current", return_value="external_arc"), patch.object(
                    sender, "call", return_value={"muteStatus": True}
                ), patch.object(sender,"mute",return_value=True) as mute, patch.object(
                    sender, "owner", return_value=None
                ):
                    sender.Recovery(directory).recover()
                    mute.assert_called_once_with(False)
                self.assertFalse(journal.path.exists())

    def test_confirmed_volume(self):
        from unittest.mock import patch
        root = Path(__file__).resolve().parents[2]
        with patch.object(sys, "argv", ["test", "MixerCapture", str(root / "app/platform/webos/audio")]):
            sys.path.insert(0, str(root / "app/platform/webos/audio"))
            sys.path.insert(0, str(root / "components/airplay"))
            from bridge import VolumeReports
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
            (data / "bus.py").write_text(
                "from pathlib import Path\nDATA = Path(__file__).parent\n"
                "def call(*args): return dict(state='Active')\n"
                "def current(): return 'tv_speaker'\n")
            helper = Path(__file__).resolve().parents[2] / "components/airplay/bridge.py"
            for module in ("bridge.py", "timing.py", "video.py"):
                shutil.copyfile(helper.with_name(module),data/module)
            helper=data/"bridge.py"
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
