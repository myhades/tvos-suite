"""Event-driven Luna subscriptions for the TV processes."""

import json
import os
import selectors
import subprocess
import sys
import time

SAM = "com.webos.applicationManager/"
STATUS = "com.webos.service.bus/signal/registerServerStatus"
POWER = "com.webos.service.tvpower/power/getPowerState"
SETTINGS = "com.webos.settingsservice/getSystemSettings"


class Subscriptions:
    """Share a selector with the caller. A disconnected stream emits None once."""

    def __init__(self, selector):
        self.selector = selector
        self.requests = {}
        self.live = {}
        self.retry = {}
        self.failures = {}
        self.connected = None

    def add(self, name, uri=None, **options):
        uri = uri or name
        if uri.startswith(SAM) and STATUS not in self.requests:
            self.add(STATUS, serviceName=SAM.rstrip("/"))
        self.requests[name] = (uri, options)
        self._start(name)

    def _start(self, name):
        uri, options = self.requests[name]
        params = options if uri == STATUS else {"subscribe": True, **options}
        try:
            proc = subprocess.Popen(
                ["luna-send", "-i", "luna://" + uri, json.dumps(params)],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                bufsize=0,
            )
        except OSError:
            self._retry(name)
            return
        self.live[name] = (proc, time.monotonic(), bytearray())
        self.selector.register(proc.stdout, selectors.EVENT_READ, name)

    def _stop(self, name):
        self.retry.pop(name, None)
        if name not in self.live:
            return
        proc, started, _ = self.live.pop(name)
        self.selector.unregister(proc.stdout)
        proc.terminate()
        try:
            proc.wait(timeout=0.2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        proc.stdout.close()
        proc.stdin.close()
        if time.monotonic() - started > 60:
            self.failures.pop(name, None)

    def remove(self, name):
        self._stop(name)
        self.requests.pop(name, None)
        self.failures.pop(name, None)

    def _retry(self, name):
        self._stop(name)
        count = self.failures.get(name, 0)
        self.retry[name] = time.monotonic() + min(60, 2**count)
        self.failures[name] = min(count + 1, 6)

    def _status(self, connected):
        previous, self.connected = self.connected, connected
        if previous == connected or (previous is None and connected):
            return
        # SAM can disappear while luna-send keeps its subscription pipe open.
        for name, (uri, _) in self.requests.items():
            if uri.startswith(SAM):
                self._retry(name)
                if connected:
                    self.retry[name] = time.monotonic()
                else:
                    yield name, None

    def events(self, timeout=None):
        now = time.monotonic()
        for name, due in list(self.retry.items()):
            if due <= now:
                self.retry.pop(name)
                self._start(name)
        if self.retry:
            wait = max(0, min(self.retry.values()) - time.monotonic())
            timeout = wait if timeout is None else min(wait, timeout)
        for key, _ in self.selector.select(timeout):
            name = key.data
            if name not in self.requests:
                yield key, None
                continue
            if name not in self.live or self.live[name][0].stdout is not key.fileobj:
                continue
            buf = self.live[name][2]
            try:
                chunk = os.read(key.fd, 65536)
                if not chunk:
                    raise EOFError
                buf.extend(chunk)
                if len(buf) > 16 * 1024 * 1024:
                    raise ValueError("Oversized Luna reply")
                while b"\n" in buf:
                    line, _, tail = buf.partition(b"\n")
                    buf[:] = tail
                    reply = json.loads(line)
                    if not isinstance(reply, dict) or reply.get("returnValue") is False:
                        raise ValueError("Luna subscription rejected")
                    if name == STATUS:
                        if type(reply.get("connected")) is bool:
                            yield from self._status(reply["connected"])
                    else:
                        yield name, reply
                    if name not in self.live:
                        break
            except (OSError, EOFError, ValueError):
                self._retry(name)
                if name == STATUS:
                    self.connected = None
                else:
                    yield name, None

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        for name in list(self.requests):
            self.remove(name)


def stream(uri, **options):
    with selectors.DefaultSelector() as selector, Subscriptions(selector) as bus:
        bus.add(uri, **options)
        while True:
            for _, reply in bus.events():
                yield reply


def inventory():
    # Keep the existing five-minute catalog refresh independent of SAM restarts.
    with selectors.DefaultSelector() as selector, Subscriptions(selector) as bus:
        bus.add(SAM + "listApps")
        refresh = None
        while True:
            timeout = None if refresh is None else max(0, refresh - time.monotonic())
            for _, reply in bus.events(timeout):
                if reply is None:
                    refresh = None
                elif "apps" in reply or "change" in reply:
                    print("refresh", flush=True)
                    if refresh is None:
                        refresh = time.monotonic() + 300
            if refresh is not None and time.monotonic() >= refresh:
                print("refresh", flush=True)
                refresh = time.monotonic() + 300


if __name__ == "__main__" and sys.argv[1:] == ["inventory"]:
    inventory()
