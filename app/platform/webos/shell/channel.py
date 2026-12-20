"""Local datagrams between independently restartable Home and Shell services."""
from contextlib import contextmanager
import ctypes
from pathlib import Path
import sys
import json
import os
import socket
import stat

from app_frames import CACHE

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from luna import Subscriptions, SETTINGS  # noqa: E402,F401

HOME_TIMEOUT = 0.68  # 140 ms snapshot wait, 450 ms return cover, plus scheduling margin.
CORE = str(CACHE / "home.sock")
SHELL = str(CACHE / "shell.sock")


def init_cache():
    os.umask(0o077)
    CACHE.mkdir(exist_ok=True, mode=0o700)
    info = CACHE.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError("Invalid app frame cache directory")
    (CACHE / "commands").mkdir(exist_ok=True)


@contextmanager
def endpoint(path):
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
        sock.setblocking(False)
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass
        sock.bind(path)
        try:
            yield sock
        finally:
            os.unlink(path)


def send(sock, peer, *fields):
    try:
        sock.sendto(json.dumps(fields).encode(), peer)
        return True
    except OSError:
        return False


def receive(sock, peer):
    data, address = sock.recvfrom(2048)
    if address == peer:
        return json.loads(data)


def watch_directory(directory):
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK)
    if fd < 0:
        raise OSError(ctypes.get_errno(), "inotify_init1")
    if libc.inotify_add_watch(fd, os.fsencode(directory), 0x40|0x80|0x100|0x200) < 0:
        os.close(fd)
        raise OSError(ctypes.get_errno(), f"watch {directory}")
    return fd
