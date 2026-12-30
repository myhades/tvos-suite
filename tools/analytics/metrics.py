"""Opt-in local metrics. No transport, credentials, content or persistent identifier."""

import argparse
import json
import math
import os
import sys
import time
from pathlib import Path

if sys.platform == "win32":
    import ctypes as c
    from ctypes.wintypes import DWORD

    class Memory(c.Structure):
        _fields_ = [("size", DWORD), ("faults", DWORD)] + [
            (k, c.c_size_t) for k in ["peak", "rss", "a", "b", "c", "d", "paged", "maxpaged", "private"]
        ]


class Recorder:
    """Allowlisted numeric counters by default. Detailed diagnostics stay local."""

    fields = frozenset(
        [
            "seconds",
            "cpu_ms",
            "rss_mib",
            "private_mib",
            "threads",
            "handles",
            "objects",
            "frames",
            "p50_ms",
            "p95_ms",
            "p99_ms",
            "max_ms",
            "slow",
            "first_ms",
            "errors",
            "cycles",
            "idle_s",
        ]
    )

    def __init__(self, path, detailed=False, limit=1024 * 1024):
        self.path = Path(path)
        self.detailed = detailed
        self.limit = limit

    def write(self, counters, **detail):
        row = {
            k: v
            for k, v in counters.items()
            if k in self.fields and type(v) in (float, int) and math.isfinite(v)
        }
        if self.detailed:
            row["detail"] = detail
        data = (json.dumps(row, separators=(",", ":"), allow_nan=False) + "\n").encode()
        if len(data) > self.limit:
            raise ValueError("Oversized metrics record")
        if self.path.exists() and self.path.stat().st_size + len(data) > self.limit:
            self.path.replace(self.path.with_suffix(".previous.jsonl"))
        with open(os.open(self.path, os.O_CREAT | os.O_APPEND | os.O_WRONLY, 0o600), "ab") as out:
            out.write(data)


def process(pid):
    if sys.platform == "win32":
        if pid != os.getpid():
            raise ValueError("Windows preview measures its own process")
        mem, handles = Memory(), DWORD()
        handle = c.c_void_p(-1)
        if not (
            c.windll.psapi.GetProcessMemoryInfo(handle, c.byref(mem), c.sizeof(mem))
            and c.windll.kernel32.GetProcessHandleCount(handle, c.byref(handles))
        ):
            raise c.WinError()
        return {
            "rss_mib": round(mem.rss / 1048576, 2),
            "private_mib": round(mem.private / 1048576, 2),
            "handles": handles.value,
            "cpu_ms": round(time.process_time() * 1000),
        }
    proc = Path("/proc") / str(pid)
    stat = (proc / "stat").read_text().rsplit(")", 1)[1].split()
    return {
        "cpu_ms": round((int(stat[11]) + int(stat[12])) * 1000 / os.sysconf("SC_CLK_TCK")),
        "rss_mib": round(int(stat[21]) * os.sysconf("SC_PAGE_SIZE") / 1048576, 2),
        "threads": int(stat[17]),
        "handles": len(list((proc / "fd").iterdir())),
    }


def observe(pid, path, minutes, detailed):
    """External Linux sampler. Exit on process replacement, even if PID is reused."""

    def birth():
        return (Path("/proc") / str(pid) / "stat").read_text().rsplit(")", 1)[1].split()[19]

    recorder = Recorder(path, detailed)
    start = time.monotonic()
    try:
        initial = birth()
        while True:
            sample = process(pid)
            if birth() != initial:
                break
            elapsed = time.monotonic() - start
            recorder.write(dict(sample, seconds=round(elapsed, 2)), pid=pid, timestamp=time.time())
            if elapsed >= minutes * 60:
                break
            time.sleep(min(30, minutes * 60 - elapsed))
    except (FileNotFoundError, ProcessLookupError):
        if not Path(f"/proc/{pid}").exists():
            return
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Observe a Linux process locally, once every 30 s")
    parser.add_argument("pid", type=int)
    parser.add_argument("output", type=Path)
    parser.add_argument("--minutes", type=int, default=60)
    parser.add_argument("--detail", action="store_true")
    args = parser.parse_args()
    if (
        args.minutes <= 0
        or args.output.exists()
        or args.output.with_suffix(".previous.jsonl").exists()
        or not sys.platform.startswith("linux")
    ):
        parser.error("Use Linux, a positive duration and a fresh output path")
    observe(args.pid, args.output, args.minutes, args.detail)
