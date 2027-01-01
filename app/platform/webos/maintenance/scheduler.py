"""Schedule updates and standby work independently of the selected Home application."""

import selectors
from datetime import datetime, timedelta
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from luna import POWER, SAM, Subscriptions

DATA = Path("/var/lib/tvos-suite")
STATE = DATA / "lifecycle"
APP = "io.github.myhades.tvossuite"
FOREGROUND = SAM + "getForegroundAppInfo"
APPS = SAM + "listApps"


def suite_removed(reply):
    # The initial snapshot and updateCompleted are not removal requests.
    return (reply.get("returnValue") is True
            and reply.get("change") == "removed"
            and reply.get("changeReason") == "appUninstalled"
            and isinstance(reply.get("app"), dict) and reply["app"].get("id") == APP)


def update_task(script, action):
    path = (Path(__file__).parent if action in ("automatic", "analytics-upload") else STATE) / script
    if not path.is_file():
        return
    try:
        subprocess.run(
            [
                "systemd-run",
                "--no-block",
                "--collect",
                "--unit=tvos-suite-" + action,
                sys.executable,
                "-B",
                str(path),
                action,
            ],
            timeout=5,
            check=True,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        print("Update worker unavailable:", exc, flush=True)


class NightlyCheck:
    def __init__(self):
        self.due = time.monotonic() + 90
        self.last = None

    def tick(self, now):
        if now < self.due:
            return
        self.due = now + 900
        local = datetime.now()
        if 6 <= local.hour < 20:
            return
        night = (local - timedelta(hours=6)).date()
        if night != self.last and (DATA / "automatic-updates").is_file():
            self.last = night
            update_task("service.py", "automatic")


def stop_file_sharing():
    # Standby also applies when webOS already reclaimed the launcher window.
    from http.client import HTTPConnection, HTTPException
    from launcher_http import UI_PORT
    client = HTTPConnection("127.0.0.1", UI_PORT, timeout=1)
    try:
        client.request("POST", "/ui/file-sharing", b'{"enabled":false}')
        client.getresponse().read()
    except (OSError, HTTPException):
        pass
    finally:
        client.close()


def run():
    check = NightlyCheck()
    previous = None
    journal = STATE / "transaction.json"
    with selectors.DefaultSelector() as selector, Subscriptions(selector) as bus:
        bus.add(POWER)
        bus.add(APPS)
        # Activation restarts this unit. Watch for the first actual foreground
        # presentation even if LG Home owns the remote and Shell is absent.
        if journal.exists():
            bus.add(FOREGROUND)
        while True:
            entered_standby = False
            for name, reply in bus.events(max(0, check.due - time.monotonic())):
                if not reply:
                    previous = None if name == POWER else previous
                elif name == APPS and suite_removed(reply):
                    # The IPK is gone and cleanup will stop this service. Run
                    # from the independent manager in its own systemd unit.
                    update_task("transaction.py" if journal.exists() else "recover.py", "external-remove")
                elif name == POWER:
                    state = reply.get("state")
                    if state == "Active Standby" and previous != state:
                        entered_standby = True
                        stop_file_sharing()
                        if not journal.exists():
                            update_task("next.py", "standby")
                    previous = state
                elif (
                    name == FOREGROUND
                    and reply.get("appId") == APP
                    and journal.exists()
                ):
                    update_task("transaction.py", "confirm-trial")
            if FOREGROUND in bus.requests and not journal.exists():
                bus.remove(FOREGROUND)
            now = time.monotonic()
            if (previous == "Active Standby" and (entered_standby or now >= check.due)
                    and not journal.exists() and not (STATE / "next.py").exists()
                    and (DATA / "setup.json").is_file()):
                from maintenance import analytics_upload
                if analytics_upload.ready():
                    update_task("analytics_upload.py", "analytics-upload")
            check.tick(now)


if __name__ == "__main__":
    run()
