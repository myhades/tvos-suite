"""Handle the launcher's local, app-scoped audio picker requests."""
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import time
import threading

APP = "com.myhades.tvossuite"
DATA = Path("/var/lib/tvos-suite")
SETTINGS = "com.webos.settingsservice/"
ADAPTER = "com.webos.service.apiadapter/"
KEY = {"category":"tvos-suite", "app_id":APP}


def call(uri, params=None):
    read, write = os.pipe()
    try:
        result = subprocess.run(["luna-send", "-w", "1800", "-n", "1", "luna://" + uri,
                                 json.dumps(params or {})], stdin=read, capture_output=True, timeout=3)
        return json.loads(result.stdout)
    except (ValueError, subprocess.SubprocessError):
        return {}
    finally:
        os.close(read)
        os.close(write)


def current():
    return call(ADAPTER + "audio/getSoundOutput").get("soundOutput", "")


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


def bridge(action):
    try:
        with socket.socket(socket.AF_UNIX) as peer:
            peer.settimeout(1 if action == "read" else 8)
            peer.connect(str(DATA / "airplay.sock"))
            peer.sendall((action + "\n").encode())
            with peer.makefile("rb") as stream:
                return json.loads(stream.readline(16384))
    except (OSError, ValueError):
        return {}


_sender = None


def start_sender():
    global _sender
    launcher = DATA / "airplay-start.sh"
    if not launcher.is_file() or (_sender and _sender.poll() is None):
        return
    try:
        _sender = subprocess.Popen(["/bin/sh", str(launcher)], stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass  # The native picker remains usable when the optional runtime is absent.


def maintain_sender():
    # Keep the RAOP catalog ready even when neither picker is visible.
    while True:
        if _sender is None or _sender.poll() is not None:
            if call("com.webos.service.tvpower/power/getPowerState").get("state") in ("Active", "Screen Saver"):
                if not bridge("read"):
                    start_sender()
        time.sleep(5)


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
    if (DATA / "airplay-start.sh").is_file():
        threading.Thread(target=maintain_sender, daemon=True).start()
    request = {**KEY, "keys":["audioRequest"]}
    last = ""
    if not call(SETTINGS+"getSystemSettings", request).get("settings", {}).get("audioRequest"):
        call(SETTINGS+"setSystemSettings", {**KEY,"settings":{"audioRequest":"idle"}})
    while True:
        with subprocess.Popen(["luna-send","-i","luna://"+SETTINGS+"getSystemSettings",
                               json.dumps({**request,"subscribe":True})], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True) as sub:
            for line in sub.stdout:
                try:
                    reply = json.loads(line)
                    if not reply.get("returnValue"):
                        sub.terminate()
                        break
                    token = reply.get("settings", {}).get("audioRequest", "")
                    if not isinstance(token,str) or not re.fullmatch(r"[0-9]{13}:[a-z0-9_]+:[0-9]{1,7}",token):
                        continue
                    if token==last or not 0 <= time.time()*1000-int(token[:13]) < 15000:
                        continue
                    last = token
                    handle(token)
                except (ValueError, OSError, TypeError):
                    continue
        time.sleep(2)


if __name__ == "__main__":
    main()
