"""Publish the pairing address with the TV's existing Avahi daemon."""

import ctypes as c
import os
import time

SERVER = b"org.freedesktop.Avahi"
GROUP = SERVER + b".EntryGroup"
NO_REVERSE = 16
ESTABLISHED = 2


def check(status):
    if status < 0:
        raise OSError(-status, os.strerror(-status))


class Address:
    """The private system bus connection owns the entry group and releases it on exit."""

    def __init__(self, name, address):
        self.lib = lib = c.CDLL("libsystemd.so.0")
        ptr, string = c.c_void_p, c.c_char_p
        lib.sd_bus_open_system.argtypes = [c.POINTER(ptr)]
        lib.sd_bus_close_unref.argtypes = [ptr]
        lib.sd_bus_close_unref.restype = ptr
        lib.sd_bus_message_unref.argtypes = [ptr]
        lib.sd_bus_message_unref.restype = ptr
        lib.sd_bus_set_method_call_timeout.argtypes = [ptr, c.c_uint64]
        lib.sd_bus_call_method.argtypes = [ptr, string, string, string, string, ptr, c.POINTER(ptr), string]
        lib.sd_bus_message_read.argtypes = [ptr, string]
        self.bus = ptr()
        check(lib.sd_bus_open_system(c.byref(self.bus)))
        try:
            check(lib.sd_bus_set_method_call_timeout(self.bus, 750_000))
            self.path = self.call(b"EntryGroupNew", result=b"o")
            # Publish IPv4 without changing the TV's own reverse mapping.
            self.call(b"AddAddress", b"iiuss", -1, 0, NO_REVERSE, name.encode(), address.encode())
            self.call(b"Commit")
            deadline = time.monotonic() + 2.5
            while time.monotonic() < deadline:
                state = self.call(b"GetState", result=b"i")
                if state == ESTABLISHED:
                    return
                if state > ESTABLISHED:
                    break
                time.sleep(.1)
            raise OSError("Avahi did not establish the pairing address")
        except Exception:
            self.close()
            raise

    def call(self, method, signature=b"", *args, result=None):
        path = getattr(self, "path", b"/")
        interface = SERVER + b".Server" if path == b"/" else GROUP
        reply = c.c_void_p()
        try:
            check(self.lib.sd_bus_call_method(self.bus, SERVER, path, interface, method, None,
                                              c.byref(reply), signature, *args))
            if result:
                value = c.c_char_p() if result == b"o" else c.c_int()
                if self.lib.sd_bus_message_read(reply, result, c.byref(value)) != 1:
                    raise OSError("Missing Avahi reply")
                return value.value
        finally:
            self.lib.sd_bus_message_unref(reply)

    def close(self):
        if self.bus:
            self.lib.sd_bus_close_unref(self.bus)
            self.bus = None
