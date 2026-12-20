"""Run with uv run --python 3.12 --with pyatv==0.18.0 --with 'srptools<2'."""
import asyncio
from pathlib import Path
import sys
import unittest
from unittest.mock import patch, AsyncMock
from types import SimpleNamespace
import json

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "components/airplay"))
from video import VideoSync, is_vo, KODI, KODI_VO
from sender import Receiver, LivePCM, TimedContext, bridge, update_devices
from timing import ArcDelay, PRESETS, checked, local_steps, OutputSync, output_delay, MixerDelay, pcm_only


class Connection(unittest.IsolatedAsyncioTestCase):
    async def test_volume_reads_before_adjusting(self):
        sink = Receiver.__new__(Receiver)
        sink.ready = asyncio.Event()
        sink.ready.set()
        sink.task = asyncio.current_task()
        sink.level = None
        sink.volume_lock = asyncio.Lock()
        sink.last_query = -10
        sink.client = SimpleNamespace(set_volume=AsyncMock())
        sink.session = SimpleNamespace(exchange=AsyncMock(return_value=SimpleNamespace(code=501, body="")))
        await sink.volume(1)
        sink.client.set_volume.assert_not_called()
        sink.last_query = -10
        sink.session.exchange.return_value = SimpleNamespace(code=200, body=b"volume: -24.0")
        await sink.volume(1)
        self.assertEqual(sink.level,21)
        await asyncio.gather(sink.volume(1),sink.volume(1))
        self.assertEqual(sink.level,23)
        await sink.volume(-2)
        self.assertEqual(sink.level,21)

    async def test_cancel_and_rejoin(self):
        requests = asyncio.StreamReader()
        responses = asyncio.Queue()
        process = SimpleNamespace(stdout=requests, wait=AsyncMock(), stdin=SimpleNamespace(
            write=lambda data: responses.put_nowait(json.loads(data)), drain=AsyncMock(), close=lambda: None))
        receivers = []

        def start(config, timing):
            sink = SimpleNamespace(config=config, reader=None, ready=asyncio.Event(),
                                   task=asyncio.create_task(asyncio.sleep(60)))
            receivers.append(sink)
            return sink

        async def command(action):
            requests.feed_data(json.dumps({"toggle": action}).encode() + b"\n")
            while True:
                result = await asyncio.wait_for(responses.get(), 1)
                if result["ack"]:
                    return result

        with patch("asyncio.create_subprocess_exec", return_value=process), patch(
                "sender.Receiver", start), patch("sender.output_glyph", return_value="speaker"):
            runner = asyncio.create_task(bridge(SimpleNamespace(data=".", capture="MixerCapture"),
                                                {"airplay_test": SimpleNamespace(name="Test")}))
            try:
                first = await command("join_airplay_test")
                self.assertEqual(first["connecting"], ["airplay_test"])
                self.assertFalse(first["remote"])
                self.assertFalse((await command("leave_airplay_test"))["capture"])
                self.assertTrue(receivers[0].task.cancelled())
                self.assertFalse((await command("leave_airplay_test"))["capture"])
                self.assertEqual(len(receivers), 1)
                await command("join_airplay_test")
                receivers[0].ready.set()
                receivers[1].ready.set()
                done = await command("join_airplay_test")
                self.assertEqual(done["remote"], ["airplay_test"])
                self.assertFalse(done["connecting"])
                self.assertEqual(len(receivers), 2)
            finally:
                requests.feed_eof()
                await runner


class Calibration(unittest.TestCase):
    def test_discovery_cache(self):
        devices, seen = {}, {}
        update_devices(devices, seen, {"a": 1, "b": 2}, {}, 10)
        update_devices(devices, seen, {"b": 3}, {}, 30)
        self.assertEqual(devices, {"a": 1, "b": 3})
        update_devices(devices, seen, {}, {"a": SimpleNamespace(config=1)}, 80)
        self.assertEqual(devices, {"a": 1})
        update_devices(devices, seen, {}, {}, 81)
        self.assertEqual(devices, {})

    def test_live_output_graph(self):
        graph = """
 outctrlbin_032f001a_props [label=" delay=(int)105"]
 outctrlbin_032f0001_props [label=" delay=(int)0"]
 outctrlbin_032f001a_0x604481a8_out0 -> output_arc_0324000d_0x6044b638_in0
 outctrlbin_032f0001_0x6040b118_out0 -> output_speaker_03260001_0x6040b3b8_in0
 """
        self.assertEqual(output_delay("external_arc", graph), 105)
        self.assertEqual(output_delay("tv_speaker", graph), 0)
        self.assertIsNone(output_delay("external_arc", graph + graph))
        self.assertIsNone(output_delay("tv_speaker", graph.replace("speaker", "hp")))

    def test_player_reset_then_arc_and_manual_override(self):
        values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=0, avSyncSpeaker=0)
        writes = []
        def call(uri, params):
            if "settings" in params:
                writes.append(params["settings"])
                values.update(params["settings"])
            return dict(settings=values.copy(), returnValue=True, dimension=dict(audioInput="media"))
        sync = OutputSync(call)
        sync.apply("tv_speaker", 49, 0)
        sync.apply("tv_speaker", 49, 245)
        self.assertEqual(len(writes), 1)
        sync.apply("tv_speaker", 49, 0)
        sync.apply("tv_speaker", 49, 0)
        self.assertEqual([x["avSyncSpeaker"] for x in writes], [49, 49])
        sync.apply("tv_speaker", 49, 245)
        sync.apply("external_earc", 21, 0)
        self.assertEqual(values["avSyncSpeaker"], 0)
        self.assertEqual(values["avSyncSpdif"], 21)
        for _ in range(10):
            sync.apply("external_arc", 21, 0)
        self.assertEqual(len([w for w in writes if "avSyncSpdif" in w]), 1)
        values["avSyncSpdif"] = 4
        sync.apply("external_arc", 23, 20)
        sync.apply("external_arc", 23, 20)
        sync.apply("", 0)
        self.assertEqual(values["avSyncSpdif"], 4)

    def test_mixer_path(self):
        media = dict(is_foreground=True, resource=[{"resource": "PCMMC"}])
        self.assertTrue(pcm_only([media]))
        self.assertFalse(pcm_only([media, dict(is_foreground=True, resource=[{"resource":"VDEC"}])]))
        self.assertIsNone(pcm_only({}))
        self.assertIsNone(pcm_only([]))
        values = {"tv_speaker": 0, "external_arc": 5}
        with patch("timing.mixer_node", side_effect=lambda r:r), patch.object(
                MixerDelay, "read", side_effect=values.get), patch.object(
                MixerDelay, "write", side_effect=values.__setitem__):
            sync = OutputSync(lambda *a: self.fail("unexpected settings call"))
            sync.apply("tv_speaker", 42, pcm=True)
            self.assertEqual(values["tv_speaker"], 210)
            values["tv_speaker"] = 0
            sync.apply("tv_speaker", 42, pcm=True)
            self.assertEqual(values["tv_speaker"], 210)
            sync.apply("external_arc", 14, pcm=True)
            self.assertEqual(values, {"tv_speaker":0, "external_arc":75})
            sync.apply("", 0)
            self.assertEqual(values["external_arc"], 5)
            sync.apply("external_arc", 14, pcm=True)
            values["external_arc"] = 20
            sync.apply("", 0)
            self.assertEqual(values["external_arc"], 20)

    def test_slow_capture_clock(self):
        async def run():
            pcm = LivePCM(44100, 40)
            sent = 0
            for tick in range(3000):
                pcm.feed(bytes(475 * 4))
                while sent + 352 <= (tick + 1) * 441:
                    await pcm.readframes(352)
                    sent += 352
            self.assertEqual((pcm.underflows, pcm.dropped), (0, 0))
            self.assertLess(abs(pcm.input_rate - 47500), 100)
        asyncio.run(run())

    def test_clock_and_buffer(self):
        for latency, buffer in PRESETS.values():
            ctx = TimedContext(latency)
            ctx.reset()
            self.assertEqual(ctx.rtptime, round(ctx.sample_rate * latency / 1000))
            asyncio.run(self.stream(buffer))

    async def stream(self, buffer):
        # 10 s of 48 kHz stereo in 10 ms chunks, 352-frame packets at 44.1 kHz.
        pcm = LivePCM(44100, buffer)
        written = 0
        for tick in range(1000):
            pcm.feed(b"\x01\x00\x02\x00" * 480)
            while written + 352 <= (tick + 1) * 441:
                packet = await pcm.readframes(352)
                if pcm.ready.is_set():
                    self.assertEqual(packet[:4], b"\x00\x01\x00\x02")
                written += 352
        self.assertTrue(pcm.ready.is_set())
        self.assertEqual((pcm.underflows, pcm.dropped), (0, 0))
        self.assertLessEqual(len(pcm.data), (buffer + 10) * 177)
        for _ in range(40):
            await pcm.readframes(352)
        self.assertEqual(pcm.underflows, 1)
        pcm.feed(bytes(192000))
        self.assertGreater(pcm.dropped, 0)

    def test_dimension_omits_bypass(self):
        values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=0)

        def call(uri, params):
            values.update(params.get("settings", {}))
            response = values.copy()
            if "dimension" in params:
                response.pop("avSyncBypass")
            return dict(settings=response, returnValue=True, dimension=dict(audioInput="media"))

        sync = OutputSync(call)
        for steps in (21, 22, 18, 0):
            sync.apply("external_arc", steps)
            self.assertEqual(values["avSyncSpdif"], steps)

    def test_video_tracks_actual_local_delay_or_remote_only(self):
        values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=50)

        def call(uri, params):
            values.update(params.get("settings", {}))
            return dict(settings=values, returnValue=True, dimension=dict(audioInput="media"))

        sync = OutputSync(call)
        observed = []
        video = SimpleNamespace(apply=observed.append)
        sync.apply("external_arc", 22)
        sync.sync_video(video, "external_arc", 22, False)
        sync.apply("", 0)
        sync.sync_video(video, "external_arc", 22, True)
        sync.sync_video(video, "", 0, False)
        self.assertEqual(observed, [50, 110, 0])

    def test_kodi_output_identity(self):
        vo = SimpleNamespace(st_mode=0o020660, st_rdev=123)
        other = SimpleNamespace(st_mode=0o020660, st_rdev=124)
        with patch("video.os.readlink", return_value=KODI_VO), patch(
                "video.os.stat", return_value=vo) as stat_call:
            self.assertTrue(is_vo("fd", KODI))
            self.assertFalse(is_vo("fd", "com.webos.app.browser"))
            stat_call.side_effect = [other, vo]
            self.assertFalse(is_vo("fd", KODI))

    def test_netflix_output_identity(self):
        vo = SimpleNamespace(st_mode=0o020660, st_rdev=123)
        with patch("video.os.readlink", return_value="/var/palm/jail/netflix/dev/vo"), patch(
                "video.os.stat", return_value=vo):
            self.assertTrue(is_vo("fd", "netflix"))
            self.assertFalse(is_vo("fd", KODI))
            self.assertFalse(is_vo("fd", "com.webos.app.browser"))

    def test_video_offset(self):
        sink = dict(connected=True, sink="MAIN", connectedSource="VDEC", width=640, height=360)
        video = VideoSync(lambda _: {"video": [sink]})
        info = dict(display_offset=400, speed=65536, frames_matched=6,
                    container_width=640, container_height=360)

        def write(identity, old, target):
            self.assertEqual(info["display_offset"], old)
            info["display_offset"] = target
            return True

        with patch("video.read_output", return_value=("one", info)), patch(
                "video.owner", return_value=(1, 2)), patch("video.write_offset", write):
            video.apply(110)
            self.assertEqual(info["display_offset"], 510)
            info["display_offset"] = 400
            video.apply(120)
            self.assertEqual(info["display_offset"], 520)
            video.apply(0)
            self.assertEqual(info["display_offset"], 400)
            sink["connectedSource"] = "HDMI"
            video.apply(250)
            self.assertEqual(info["display_offset"], 400)
            sink["connectedSource"] = "VDEC"
            video.apply(250)
            self.assertEqual(info["display_offset"], 650)
            info["display_offset"] = 460
            video.apply(200)
            video.apply(0)
            self.assertEqual(info["display_offset"], 460)

    def test_queue(self):
        reader = LivePCM(44100, 40)
        self.assertIsNone(reader.measure_queue())
        for depth, expected in [(60, 60), (66, 60), (70, 70)]:
            reader.depths.extend([depth] * reader.depths.maxlen)
            self.assertEqual(reader.measure_queue(), expected)

    def test_pending_restore_after_settings_timeout(self):
        values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=3)
        def call(uri, params):
            values.update(params.get("settings", {}))
            return dict(settings=values.copy(), returnValue=True, dimension=dict(audioInput="media"))
        sync = OutputSync(call)
        sync.apply("external_arc", 14)
        self.assertEqual(values["avSyncSpdif"], 17)
        with patch.object(sync.controllers["external_arc"], "write", return_value=False):
            sync.apply("", 0)
            self.assertTrue(sync.needs_restore())
        sync.apply("", 0)
        self.assertEqual(values["avSyncSpdif"], 3)
        self.assertFalse(sync.needs_restore())

    def test_delay_restore(self):
        values = dict(avSync="on", avSyncBypass="off", avSyncSpdif=4)

        def call(uri, params):
            if uri.endswith("/setSystemSettings"):
                self.assertEqual(params["dimension"]["audioInput"], "media")
                values.update(params["settings"])
            return dict(settings=values, returnValue=True, dimension=dict(audioInput="media"))

        delay = ArcDelay(call)
        for n, expected in [(10,14), (20,24), (60,60), (0,4)]:
            delay.update(n)
            self.assertEqual(values["avSyncSpdif"], expected)
        delay.update(20)
        values["avSyncSpdif"] = 6
        delay.update(0)
        self.assertEqual(values["avSyncSpdif"], 6)
        values["avSyncBypass"] = "on"
        delay.update(30)
        self.assertEqual(values["avSyncSpdif"], 6)

    def test_live(self):
        conf = checked({})
        sink = dict(latency_ms=110, buffer_ms=40, render_ms=87)
        state = dict(remote=["a"], metrics={"a": sink})
        for depth in (None, 55, 36, 45, 28, 35, 40):
            sink["steady_ms"] = depth
            self.assertEqual(local_steps("external_arc", state, conf), 14)
            self.assertEqual(local_steps("tv_speaker", state, conf), 42)
        trims = checked(dict(arc_trim_ms=-10, speaker_trim_ms=15))
        self.assertEqual(local_steps("external_arc", state, trims), 12)
        self.assertEqual(local_steps("tv_speaker", state, trims), 45)
        state["metrics"]["slow"] = dict(sink, render_ms=500)
        state["remote"].append("slow")
        self.assertEqual(local_steps("external_arc", state, conf), 60)
        state["remote"].pop()
        sink["render_ms"] = 107
        self.assertEqual(local_steps("external_earc", state, conf), 18)
        sink["render_ms"] = None
        self.assertEqual(local_steps("tv_speaker", state, conf), 0)
        values = dict(avSync="on", avSyncBypass="off", avSyncSpeaker="0", avSyncSpdif=0)

        def call(uri, params):
            values.update(params.get("settings", {}))
            return dict(settings=values, returnValue=True, dimension=dict(audioInput="media"))

        sync = OutputSync(call)
        sync.apply("tv_speaker", 49)
        self.assertEqual(values["avSyncSpeaker"], 49)
        sync.apply("external_arc", 21)
        self.assertEqual(values["avSyncSpeaker"], 0)
        self.assertEqual(values["avSyncSpdif"], 21)
        sync.apply("", 0)
        self.assertEqual(values["avSyncSpdif"], 0)

    def test_limits(self):
        for settings in (dict(latency_ms=1), dict(buffer_ms=0), dict(arc_steps=61)):
            with self.assertRaises(ValueError):
                checked(settings)


if __name__ == "__main__":
    unittest.main()
