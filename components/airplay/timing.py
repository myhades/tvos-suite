"""On-TV calibration controls. Values are applied only to selected remote outputs."""
import argparse
import json
import re
from pathlib import Path

PRESETS = {"live": (110, 40), "fast": (250, 24), "normal": (350, 40), "stable": (500, 80), "original": (1500, 120)}
DEFAULT = dict(latency_ms=350, buffer_ms=40, arc_steps=0, arc_trim_ms=0, speaker_trim_ms=0)
LIMITS = {"latency_ms": (100, 2000), "buffer_ms": (20, 200), "arc_steps": (0, 60),
          "arc_trim_ms": (-50, 50), "speaker_trim_ms": (-50, 50)}


def checked(values):
    result = DEFAULT.copy()
    for key, (low, high) in LIMITS.items():
        val = values.get(key, result[key])
        if type(val) is not int or not low <= val <= high:
            raise ValueError(f"{key} must be {low}..{high}")
        result[key] = val
    return result


def load_timing(data):
    try:
        return checked(json.loads((Path(data) / "airplay-timing.json").read_text()))
    except (OSError, ValueError, AttributeError):
        return DEFAULT.copy()


def local_steps(route, state, config):
    """C5 acoustic calibration, enabled by the live preset only."""
    remote = state.get("remote", [])
    if not remote:
        return 0
    arc = route in ("external_arc", "external_earc")
    if arc and config["arc_steps"]:
        return config["arc_steps"]
    if not arc and route != "tv_speaker":
        return 0
    delays = []
    for key in remote:
        metric = state.get("metrics", {}).get(key, {})
        if (metric.get("latency_ms"), metric.get("buffer_ms")) != PRESETS["live"]:
            continue
        render = metric.get("render_ms")
        if type(render) is int and 0 <= render <= 2000:
            # One local hardware delay per output. Follow the slowest sink.
            # LivePCM disciplines its own clock to buffer_ms. Feeding queue
            # jitter back into the LG delay repeatedly reconfigures the sink.
            trim = config.get("arc_trim_ms" if arc else "speaker_trim_ms", 0)
            delays.append((105 if arc else 245) + render - 87 + metric["buffer_ms"] - 75 + trim)
    return min(60, max(0, (max(delays, default=0) + 2) // 5))


def output_delay(route, graph=None):
    """Match the live output link, never assume a particular DSP instance id."""
    sink = {"tv_speaker": "speaker", "external_arc": "arc", "external_earc": "arc"}.get(route)
    if not sink:
        return None
    if graph is None:
        try:
            graph = Path("/proc/aaudio/dsp1/dot_module_connection").read_text(errors="replace")
        except OSError:
            return None
    links = re.findall(r"\b(outctrlbin_[0-9a-f]+)_\w+_out0\s*->\s*output_" + sink + r"_", graph)
    if len(links) != 1:
        return None
    props = re.search(r"\b" + links[0] + r"_props\b[^\n]*?\bdelay=\(int\)(\d+)", graph)
    return int(props[1]) if props else None


def pcm_only(pipelines):
    if not isinstance(pipelines, list):
        return None
    resources = {r.get("resource") for p in pipelines if p.get("is_foreground")
                 for r in p.get("resource", []) if isinstance(r, dict)}
    return resources == {"PCMMC"} if resources else None


def mixer_node(route, graph=None, root=Path("/proc/aaudio/instances")):
    sink = {"tv_speaker": "speaker", "external_arc": "arc", "external_earc": "arc"}.get(route)
    if not sink:
        return None
    if graph is None:
        graph = Path("/proc/aaudio/dsp1/dot_module_connection").read_text(errors="replace")
    matches = re.findall(r"\boutctrlbin_([a-f0-9]{8})_\w+_out0\s*->\s*output_" + sink + "_", graph)
    if len(matches) != 1:
        return None
    node = root / matches[0]
    if "name=outctrlbin_" + matches[0] not in (node / "status").read_text().splitlines():
        return None
    return node / "prop"


class MixerDelay:
    """The C5 PCMMC path ignores the media settings while a stream is active."""

    def __init__(self, journal=None):
        self.journal = journal
        self.node = self.original = self.applied = None
        self.blocked = None

    @staticmethod
    def read(node):
        match = re.search(r"^delay=\(int\)(\d+)$", node.read_text(), re.M)
        return int(match[1]) if match else None

    @staticmethod
    def write(node, value):
        if not 0 <= value <= 300:
            raise ValueError("Invalid delay")
        with node.open("wb", buffering=0) as f:
            f.write(f"delay {value}\n".encode())

    def restore(self):
        if self.node is not None:
            try:
                if self.read(self.node) == self.applied:
                    self.write(self.node, self.original)
            except FileNotFoundError:
                pass  # The output was physically detached.
            if self.journal:
                self.journal.set('mixer')
            self.node = self.original = self.applied = None

    def apply(self, route, steps):
        node = mixer_node(route) if steps else None
        if self.node != node:
            self.restore()
        if not node:
            self.blocked = None
            return
        current = self.read(node)
        if current is None or current > 300 or self.blocked == node:
            return
        if self.node and current not in (self.applied, self.original):
            self.blocked = node
            self.restore()
            return
        original = self.original if self.node else current
        target = min(300, original + steps * 5)
        if current == target:
            return
        if self.node and current == self.applied and abs(target - current) < 15:
            return
        if self.journal:
            self.journal.set("mixer", route=route, node=node.parent.name, original=original, applied=target)
        self.write(node, target)
        self.node, self.original, self.applied = node, original, target


class ArcDelay:
    """Preserve manual changes and restore the original input on disconnect."""
    def __init__(self, call, key="avSyncSpdif", journal=None):
        self.journal = journal
        self.key = key
        self.call = call
        self.original = self.applied = self.source = None
        self.repairs = 0
        self.confirmed = False
        self.blocked = False

    def read(self, active=False):
        params = {"category": "sound", "keys": [self.key, "avSyncBypass", "avSync"]}
        if not active and self.source is not None:
            params["dimension"] = {"audioInput": self.source}
        reply = self.call("com.webos.settingsservice/getSystemSettings", params)
        values = reply.get("settings", {})
        # C5 omits the global bypass flag when an input dimension is supplied.
        if "avSyncBypass" not in values and self.source is not None:
            global_reply = self.call("com.webos.settingsservice/getSystemSettings",
                                     {"category": "sound", "keys": ["avSyncBypass"]})
            values["avSyncBypass"] = global_reply.get("settings", {}).get("avSyncBypass")
        return reply.get("dimension", {}).get("audioInput"), values

    def update(self, steps, hardware=None):
        if not steps:
            self.blocked = False
            self.repairs = 0
        if self.blocked or (not steps and self.original is None):
            return
        source, settings = self.read(active=bool(steps))
        current = settings.get(self.key)
        if isinstance(current, str) and current.isdecimal():
            current = int(current)
        if not source or type(current) is not int:
            return
        if self.original is not None and source != self.source:
            if steps:
                self.update(0)
            return
        if self.original is not None and current != self.applied:
            # Settings explicitly edited by the user. Only a hardware-only reset
            # (the stored setting still matches ours) can be repaired safely.
            if self.journal:
                self.journal.set(self.key)
            self.original = self.applied = self.source = None
            self.blocked = bool(steps)
            self.confirmed = False
            return
        if steps and (settings.get("avSyncBypass") != "off" or settings.get("avSync") != "on"):
            self.confirmed = False
            return
        original = self.original if self.original is not None else current
        target = min(60, original + steps)
        if not steps and current == target:
            if self.journal:
                self.journal.set(self.key)
            self.original = self.applied = self.source = None
            self.confirmed = False
            return
        was_confirmed = self.confirmed
        self.confirmed = hardware is None or hardware == current * 5
        if current == target:
            # Only repair a verified hardware reset. Repeated writes (especially
            # a temporary adjacent value) can interrupt ARC audio.
            if not (was_confirmed and self.applied is not None and hardware == 0
                    and current > 0 and not self.repairs):
                return
            self.repairs += 1
        if steps and self.journal:
            self.journal.set(self.key, source=source, original=original, applied=target)
        if self.write(source, target):
            if steps:
                self.original, self.applied, self.source = original, target, source
                self.confirmed = hardware is None or hardware == target * 5
            else:
                if self.journal:
                    self.journal.set(self.key)
                self.original = self.applied = self.source = None
                self.confirmed = False

    def write(self, source, value):
        return self.call("com.webos.settingsservice/setSystemSettings",
                         {"category": "sound", "dimension": {"audioInput": source},
                          "settings": {self.key: value}}).get("returnValue")


class OutputSync:
    def __init__(self, call, journal=None):
        self.mixer = MixerDelay(journal)
        self.controllers = {
            "tv_speaker": ArcDelay(call, "avSyncSpeaker", journal),
            "external_arc": ArcDelay(call, journal=journal),
        }

    def needs_restore(self):
        return self.mixer.node is not None or any(
            c.original is not None for c in self.controllers.values()
        )

    def sync_video(self, video, route, steps, remote_only):
        controller = self.controllers.get("external_arc" if route == "external_earc" else route)
        if not remote_only:
            steps = (controller.applied - controller.original
                     if steps and controller and controller.confirmed and controller.original is not None else 0)
        video.apply(5 * steps)

    def apply(self, route, steps, hardware=None, *, pcm=False):
        if not pcm or not steps:
            self.mixer.apply("", 0)
        if pcm and steps:
            for controller in self.controllers.values():
                controller.update(0)
            if not any(c.original is not None or c.blocked for c in self.controllers.values()):
                self.mixer.apply(route, steps)
            return
        if route == "external_earc":
            route = "external_arc"
        for name, controller in self.controllers.items():
            if name != route:
                controller.update(0)
        if route in self.controllers:
            self.controllers[route].update(steps, hardware)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="/var/lib/tvos-suite")
    parser.add_argument("--preset", choices=PRESETS)
    parser.add_argument("--reset", action="store_true")
    for key in LIMITS:
        parser.add_argument("--" + key.replace("_", "-"), type=int)
    args = parser.parse_args()
    root = Path(args.data)
    from bus import bridge, call
    values = DEFAULT.copy() if args.reset else load_timing(root)
    if args.preset:
        values["latency_ms"], values["buffer_ms"] = PRESETS[args.preset]
    values.update({k: v for k, v in vars(args).items() if k in LIMITS and v is not None})
    try:
        values = checked(values)
    except ValueError as exc:
        parser.error(str(exc))
    if args.reset or values != load_timing(root):
        path = root / "airplay-timing.json"
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(values))
        tmp.replace(path)
    print("Next stream", values)
    running = bridge("read", root)
    print("Running", running.get("metrics", {}), "Video compensation (ms)", running.get("videoDelayMs", 0))
    print("Audio", ArcDelay(call).read())
    print("ARC", call("com.webos.service.audio/tv/getArcAvSyncTime"))
    for v in call("com.webos.service.videooutput/getStatus").get("video", []):
        if v.get("connected"):
            from video import read_output
            output = read_output() if Path("/proc/lxvo").exists() else None
            print("Video", v.get("sink"), v.get("frameRate"), "VO offset (ms)",
                  output[1].get("display_offset") if output else None)


if __name__ == "__main__":
    main()
