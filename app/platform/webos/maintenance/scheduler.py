"""Schedule signed updates independently of the selected Home application."""

import selectors
from datetime import datetime, timedelta
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from luna import POWER, SAM, STATUS, Subscriptions

DATA = Path("/var/lib/tvos-suite")
STATE = DATA / "lifecycle"
APP = "com.myhades.tvossuite"
FOREGROUND = SAM + "getForegroundAppInfo"


def update_task(script, action):
    path = (Path(__file__).parent if action == "automatic" else STATE) / script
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


def run():
    check = NightlyCheck()
    previous = None
    journal = STATE / "transaction.json"
    with selectors.DefaultSelector() as selector, Subscriptions(selector) as bus:
        bus.add(POWER)
        # Activation restarts this unit. Watch for the first actual foreground
        # presentation even if LG Home owns the remote and Shell is absent.
        if journal.exists():
            bus.add(FOREGROUND)
        while True:
            for name, reply in bus.events(max(0, check.due - time.monotonic())):
                if not reply:
                    previous = None if name == POWER else previous
                elif name == POWER:
                    state = reply.get("state")
                    if (
                        state == "Active Standby"
                        and previous != state
                        and not journal.exists()
                    ):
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
                bus.remove(STATUS)
            check.tick(time.monotonic())


if __name__ == "__main__":
    run()
