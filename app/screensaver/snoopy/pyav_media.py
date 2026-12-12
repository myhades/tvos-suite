"""Desktop FFmpeg adapter backed by PyAV."""
from contextlib import closing
from itertools import chain

import av
from av.video.reformatter import VideoReformatter
import numpy as np

from .media import configuration, hevc_layers, packet_units, placement, sprite_bounds


def clip_info(path):
    with av.open(str(path)) as media:
        stream = media.streams.video[0]
        return stream.frames, stream.average_rate


def auxiliary_frames(path, alpha_only=False):
    """Match color and alpha in display order, also for reordered HEVC frames."""
    with av.open(str(path)) as media:
        stream = media.streams.video[0]
        size, headers = configuration(stream.codec_context.extradata)
        indices = [1] if alpha_only else [0, 1]
        decoders = []
        pending = [[] for _ in indices]
        for index in indices:
            decoder = av.CodecContext.create("hevc", "r")
            decoder.extradata = bytes(headers[index])
            # Sprite layers must be safe to release immediately when the saver
            # is dismissed, even on the first frame of a new cue.
            decoder.thread_count = 4
            decoder.thread_type = "SLICE"
            decoders.append(decoder)
        for packet in media.demux(stream):
            layers = hevc_layers(packet_units(bytes(packet), size)) if packet.size else None
            for queue, decoder, index in zip(pending, decoders, indices):
                if layers is None or layers[index]:
                    queue.extend(decoder.decode(av.Packet(layers[index]) if layers else None))
            while all(pending):
                yield tuple(queue.pop(0) for queue in pending)
        if any(pending):
            raise ValueError(f"Unpaired color and alpha frames in {path.name}")


def plane_view(plane):
    return np.frombuffer(plane, np.uint8).reshape(plane.height, plane.line_size)[:, :plane.width]


def sprite_patch(frame, alpha_frame, width, height, scaler):
    # The yard sprites are mostly transparent. Convert only their visible pixels.
    alpha = plane_view(alpha_frame.planes[0])
    bounds = sprite_bounds(alpha)
    if bounds is None:
        return None
    x, y, right, bottom = bounds
    w, h = right-x, bottom-y
    parts = [plane_view(frame.planes[0])[y:bottom, x:right]]
    for plane in frame.planes[1:3]:
        parts.append(plane_view(plane)[y//2:bottom//2, x//2:right//2])
    packed = np.concatenate([part.ravel() for part in parts]).reshape(h*3//2, w)
    crop = av.VideoFrame.from_numpy_buffer(packed, format="yuv420p")
    crop.colorspace, crop.color_range = frame.colorspace, frame.color_range
    image = scaler.reformat(crop, format="rgba", threads=2).to_ndarray()
    image[:, :, 3] = alpha[y:bottom, x:right]
    dest = placement(bounds, frame.width, frame.height, width, height)
    return dest, image


def video_frames(path, kind, width, height):
    color_scale = VideoReformatter()
    matte_scale = VideoReformatter()
    if kind == "movie":
        with av.open(str(path)) as media:
            stream = media.streams.video[0]
            stream.thread_type = "AUTO"
            stream.codec_context.thread_count = 4
            for frame in media.decode(stream):
                yield (0, 0, width, height), color_scale.reformat(frame, width, height, "rgba", threads=4).to_ndarray()
        return
    with closing(auxiliary_frames(path, kind == "mask")) as decoder:
        for layers in decoder:
            if kind == "mask":
                yield matte_scale.reformat(layers[-1], width, height, "gray", threads=4).to_ndarray()
            else:
                yield sprite_patch(layers[0], layers[-1], width, height, color_scale)



def audio_frames(path, rate, samples):
    with av.open(str(path)) as media:
        resampler = av.AudioResampler(format="s16", layout="stereo", rate=rate)
        fifo = av.AudioFifo()
        for source in chain(media.decode(audio=0), [None]):
            for chunk in resampler.resample(source):
                chunk.pts = None
                fifo.write(chunk)
            while fifo.samples >= samples:
                yield fifo.read(samples).to_ndarray().reshape(-1, 2)
        if fifo.samples:
            tail = np.zeros((samples, 2), dtype=np.int16)
            count = fifo.samples
            tail[:count] = fifo.read(count).to_ndarray().reshape(-1, 2)
            yield tail


