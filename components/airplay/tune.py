"""Calibrate the LG sender over SSH. Does not select a receiver or start playback."""
import argparse
from pathlib import Path
import shlex
import subprocess

from timing import PRESETS, checked

parser = argparse.ArgumentParser()
parser.add_argument("--tv")
parser.add_argument("--preset", choices=PRESETS)
parser.add_argument("--latency-ms", type=int)
parser.add_argument("--buffer-ms", type=int)
parser.add_argument("--arc-steps", type=int)
parser.add_argument("--arc-trim-ms", type=int)
parser.add_argument("--speaker-trim-ms", type=int)
parser.add_argument("--reset", action="store_true")
args = parser.parse_args()
changes = {k:v for k,v in vars(args).items() if v is not None and k.endswith(("_ms", "_steps"))}
checked(changes)
target = args.tv or subprocess.check_output(
    ["git","config","--local","tvos-suite.tv"],cwd=Path(__file__).resolve().parents[2],text=True).strip()
command = ["python3","/mnt/lg/appstore/tvos-suite-airplay/adapter/timing.py"]
if args.reset:
    command.append("--reset")
if args.preset:
    command.extend(["--preset",args.preset])
for key,value in changes.items():
    command.extend(["--"+key.replace("_","-"),str(value)])
subprocess.run(["ssh","-oBatchMode=yes","-oConnectTimeout=5",target,
                'D=/var/lib/tvos-suite; '
                + shlex.join(command) + ' --data "$D"'],check=True)
