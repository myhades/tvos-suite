"""On-TV calibration controls. Values are applied only to selected remote outputs."""
import argparse
import json
from pathlib import Path
import sys

PRESETS = {"live": (110, 40), "fast": (250, 24), "normal": (350, 40), "stable": (500, 80), "original": (1500, 120)}
DEFAULT = dict(latency_ms=350, buffer_ms=40, arc_steps=0)
LIMITS = {"latency_ms": (100, 2000), "buffer_ms": (20, 200), "arc_steps": (0, 60)}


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
            depth = metric.get("steady_ms")
            drift = depth - 75 if type(depth) is int else 0
            delays.append((105 if arc else 245) + render - 87 + drift)
    return min(60, max(0, (max(delays, default=0) + 2) // 5))


class ArcDelay:
    """Preserve manual changes and restore the original input on disconnect."""
    def __init__(self, call, key="avSyncSpdif"):
        self.key = key
        self.call = call
        self.original = self.applied = self.source = None

    def read(self):
        params = {"category": "sound", "keys": [self.key, "avSyncBypass", "avSync"]}
        if self.source is not None:
            params["dimension"] = {"audioInput": self.source}
        reply = self.call("com.webos.settingsservice/getSystemSettings", params)
        values = reply.get("settings", {})
        # C5 omits the global bypass flag when an input dimension is supplied.
        if self.source is not None and "avSyncBypass" not in values:
            global_reply = self.call("com.webos.settingsservice/getSystemSettings",
                                     {"category": "sound", "keys": ["avSyncBypass"]})
            values["avSyncBypass"] = global_reply.get("settings", {}).get("avSyncBypass")
        return reply.get("dimension", {}).get("audioInput"), values

    def update(self, steps):
        if not steps and self.original is None:
            return
        source, settings = self.read()
        current = settings.get(self.key)
        if isinstance(current, str) and current.isdecimal():
            current = int(current)
        if not source or type(current) is not int:
            return
        if self.original is not None:
            if source != self.source:
                return
            if current != self.applied:
                # A manual edit takes precedence over this session.
                if not steps:
                    self.original = self.applied = self.source = None
                return
        if steps and (settings.get("avSyncBypass") != "off" or settings.get("avSync") != "on"):
            return
        original = self.original if self.original is not None else current
        target = min(60, original + steps)
        if current == target:
            if not steps:
                self.original = self.applied = self.source = None
            return
        if self.call("com.webos.settingsservice/setSystemSettings",
                     {"category": "sound", "dimension": {"audioInput": source},
                      "settings": {self.key: target}}).get("returnValue"):
            if steps:
                self.original, self.applied, self.source = original, target, source
            else:
                self.original = self.applied = self.source = None


class OutputSync:
    def __init__(self, call):
        self.controllers = {
            "tv_speaker": ArcDelay(call, "avSyncSpeaker"),
            "external_arc": ArcDelay(call),
        }

    def sync_video(self, video, route, steps, remote_only):
        controller = self.controllers.get("external_arc" if route == "external_earc" else route)
        if not remote_only:
            steps = (controller.applied - controller.original
                     if steps and controller and controller.original is not None else 0)
        video.apply(5 * steps)

    def apply(self, route, steps):
        if route == "external_earc":
            route = "external_arc"
        for name, controller in self.controllers.items():
            if name != route:
                controller.update(0)
        if route in self.controllers:
            self.controllers[route].update(steps)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="/var/lib/tvos-suite")
    parser.add_argument("--preset", choices=PRESETS)
    parser.add_argument("--reset", action="store_true")
    for key in LIMITS:
        parser.add_argument("--" + key.replace("_", "-"), type=int)
    args = parser.parse_args()
    root = Path(args.data)
    sys.path.insert(0, str(root))
    from audio_routes import bridge, call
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
    running = bridge("read")
    print("Running", running.get("metrics", {}), "Video compensation (ms)", running.get("videoDelayMs", 0))
    print("Audio", ArcDelay(call).read())
    print("ARC", call("com.webos.service.audio/tv/getArcAvSyncTime"))
    for v in call("com.webos.service.videooutput/getStatus").get("video", []):
        if v.get("connected"):
            from airplay_video import read_output
            output = read_output() if Path("/proc/lxvo").exists() else None
            print("Video", v.get("sink"), v.get("frameRate"), "VO offset (ms)",
                  output[1].get("display_offset") if output else None)


if __name__ == "__main__":
    main()
