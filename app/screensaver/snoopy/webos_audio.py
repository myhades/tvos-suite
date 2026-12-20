"""PulseAudio sink for the shared scene timeline."""
import ctypes as c

from .renderer import RATE


class SampleSpec(c.Structure):
    _fields_ = (("format", c.c_int), ("rate", c.c_uint32), ("channels", c.c_uint8))


class BufferAttr(c.Structure):
    _fields_ = [(field, c.c_uint32) for field in ("maxlength", "tlength", "prebuf", "minreq", "fragsize")]


class PulseOutput:
    def __init__(self):
        self.lib = c.CDLL("libpulse-simple.so.0")
        pointer, string, integer = c.c_void_p, c.c_char_p, c.c_int
        self.lib.pa_simple_new.argtypes = [string, string, integer, string, string, c.POINTER(SampleSpec),
                                           pointer, c.POINTER(BufferAttr), pointer]
        self.lib.pa_simple_new.restype = pointer
        self.lib.pa_simple_write.argtypes = [pointer, string, c.c_size_t, pointer]
        self.lib.pa_simple_get_latency.argtypes = [pointer, pointer]
        self.lib.pa_simple_get_latency.restype = c.c_uint64
        self.lib.pa_simple_flush.argtypes = [pointer, pointer]
        self.lib.pa_simple_free.argtypes = [pointer]
        self.lib.pa_simple_free.restype = None
        spec = SampleSpec(3, RATE, 2)  # PA_SAMPLE_S16LE
        attr = BufferAttr(-1, RATE*4//10, RATE*4//24, -1, -1)
        self.stream = self.lib.pa_simple_new(b"unix:/run/pulse/native", b"tvos-suite", 1, None, b"Snoopy",
                                             c.byref(spec), None, c.byref(attr), None)
        if not self.stream:
            raise OSError("Cannot open the webOS audio output")

    def write(self, samples):
        if self.lib.pa_simple_write(self.stream, samples, len(samples), None) < 0:
            raise OSError("Snoopy audio output failed")
        usec = self.lib.pa_simple_get_latency(self.stream, None)
        return usec / 1e6 if usec < 500_000 else None

    def close(self):
        self.lib.pa_simple_flush(self.stream, None)
        self.lib.pa_simple_free(self.stream)
