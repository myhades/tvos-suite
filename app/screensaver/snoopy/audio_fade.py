"""Playback gain for the existing screen saver effects, independent of system volume."""


class AudioFade:
    def __init__(self, volume):
        self.volume = volume
        self.start = self.target = self.when = 0.0
        self.duration = 0.5

    def set_enabled(self, enabled, now):
        target = self.volume if enabled else 0.0
        if target != self.target:
            self.start = self.gain(now)
            self.target = target
            self.when = now
            self.duration = 0.50 if enabled else 0.32

    def gain(self, now):
        t = (now - self.when) / self.duration
        if t >= 1:
            return self.target
        if t <= 0:
            return self.start
        return self.start + (self.target - self.start) * t * t * (3 - 2 * t)
