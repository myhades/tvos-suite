"""Handle the launcher's local, app-scoped audio picker requests."""
import json
import re
import queue
import sys
import subprocess
import time
import threading

from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from maintenance import airplay_state
from luna import POWER, stream
from bus import DATA, ADAPTER, bridge, call, current

APP = "io.github.myhades.tvossuite"
OUTPUT_PROVIDER = airplay_state.ROOT / "adapter/start.sh"
SETTINGS = "com.webos.settingsservice/"
KEY = {"category":"tvos-suite", "app_id":APP}


def outputs():
    active = current()
    routes = {"tv_speaker":""} if active else {}
    for port in call(ADAPTER + "tv/getExternalInputList").get("devices", []):
        if port.get("connected") and any(str(d.get("cecpDevType"))=="5" for d in port.get("subList", [])):
            routes["external_arc"] = port.get("label") or ""
            break
    if call("com.webos.service.audio/tv/getHeadphoneStatus").get("headPhoneStatus"):
        routes["headphone"] = ""
    bt = call("com.webos.service.btaudiosrc/getConnectedDevice")
    if bt.get("connected"):
        routes["bt_soundbar"] = bt.get("name") or ""
    if active:
        routes.setdefault(active, "")
    return active, routes


def maintain_sender():
    # Component installation/removal restarts this worker. While installed,
    # block on webOS power events and child exits instead of polling the TV.
    if not airplay_state.status(airplay_state.ROOT)["component"]:
        return
    events = queue.Queue()

    def watch_power():
        for reply in stream(POWER):
            if reply is None:
                events.put(("closed", None))
            elif reply.get("state"):
                events.put(("power", reply["state"]))

    def reap(child):
        child.wait()
        events.put(("exit", child))

    def recover():
        if (DATA / "airplay-restore.json").exists():
            subprocess.run([sys.executable, "-B", str(OUTPUT_PROVIDER.with_name("bridge.py")),
                            "--recover", str(DATA)], check=False)

    sender = None
    started = 0.0
    awake = False
    failures = 0
    threading.Thread(target=watch_power, daemon=True).start()
    while True:
        event, value = events.get()
        if event == "closed":
            awake = False
            if sender:
                sender.terminate()
            continue
        if event == "power":
            awake = value in ("Active", "Screen Saver")
            if not awake:
                failures = 0
                if sender:
                    sender.terminate()
                continue
        elif event == "exit" and sender is value:
            sender = None
            recover()
            if time.monotonic() - started < 10:
                failures += 1
        if not awake or sender or failures >= 3:
            continue
        try:
            started = time.monotonic()
            sender = subprocess.Popen(["/bin/sh", str(OUTPUT_PROVIDER)], stdin=subprocess.DEVNULL,
                                      stdout=subprocess.DEVNULL, start_new_session=True)
            threading.Thread(target=reap, args=(sender,), daemon=True).start()
        except OSError:
            sender = None


def handle(token):
    route = token.split(":")[1]
    if route.startswith(("up_airplay_", "down_airplay_")):
        bridge(route)
        return
    active, routes = outputs()
    error = ""
    state = bridge("read")
    if route == "discover":
        route = "read"
    if route.startswith(("airplay_", "join_airplay_", "leave_airplay_")) or (route == active and state.get("remote")):
        action = "local" if route == active else route
        result = bridge(action)
        if not result or result.get("error"):
            error = "unavailable"
        state = result or bridge("read")
    elif route != "read" and route != active:
        if route not in routes:
            error = "unavailable"
        else:
            if state.get("local") is False:
                state = bridge("local")
                if not state.get("local"):
                    return publish(token, active, routes, state, "refused")
            muted = call("com.webos.audio/getVolume").get("muteStatus") is True
            changed = call(ADAPTER + "audio/changeSoundOutput", {"output":route}).get("returnValue")
            if not changed:
                error = "refused"
            else:
                # Switching sinks resets mute on this firmware, including when
                # HDMI-CEC finishes its handshake after the route first changes.
                for attempt in range(12):
                    if muted and call("com.webos.audio/getVolume").get("muteStatus") is False:
                        call("com.webos.audio/setMuted", {"muted":True})
                    if current() == route and (not muted or attempt >= 8):
                        break
                    time.sleep(.25)
                active, routes = outputs()
                if active != route:
                    error = "unconfirmed"
    publish(token, active, routes, state, error)


def publish(token, active, routes, state, error):
    routes.update(state.get("devices", {}))
    value = {"token":token, "active":active, "routes":routes, "error":error,
             "volumes":state.get("volumes", {}), "connecting":state.get("connecting", []),
             "glyphs":state.get("glyphs", {}), "remote":state.get("remote", []), "local":state.get("local", True)}
    tmp = DATA/"audio-outputs.tmp"
    tmp.write_text(json.dumps(value))
    tmp.replace(DATA/"audio-outputs.json")


def main():
    threading.Thread(target=maintain_sender, daemon=True).start()
    request = {**KEY, "keys":["audioRequest"]}
    last = call(SETTINGS+"getSystemSettings", request).get("settings", {}).get("audioRequest", "")
    if not last:
        call(SETTINGS+"setSystemSettings", {**KEY,"settings":{"audioRequest":"idle"}})
    for reply in stream(SETTINGS + "getSystemSettings", **request):
        if reply is None:
            continue
        token = reply.get("settings", {}).get("audioRequest", "")
        if not isinstance(token, str) or not re.fullmatch(r"[0-9]{13}:[a-z0-9_]+:[0-9]{1,7}", token):
            continue
        if token == last or not 0 <= time.time()*1000-int(token[:13]) < 15000:
            last = token
            continue
        last = token
        try:
            handle(token)
        except (ValueError, OSError, TypeError):
            continue


if __name__ == "__main__":
    main()
