"""Handle the launcher's local, app-scoped audio picker requests."""
import json
import os
from pathlib import Path
import re
import subprocess
import time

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


def handle(token):
    active, routes = outputs()
    route = token.split(":")[1]
    error = ""
    if route != "read" and route != active:
        if route not in routes:
            error = "unavailable"
        else:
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
    value = {"token":token,"active":active,"routes":routes,"error":error}
    tmp = DATA/"audio-outputs.tmp"
    tmp.write_text(json.dumps(value))
    tmp.replace(DATA/"audio-outputs.json")


def main():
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
