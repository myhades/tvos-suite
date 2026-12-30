.pragma library

var tileExitMs = 150;
var tileFocusScale = 1.224;

// Poster lighting and geometry share one response, with a slower release.
function posterProgress(gaining, elapsed) {
    var duration = gaining ? 120 : 450;
    if (elapsed < 0 || elapsed >= duration) return 1;
    var tau = gaining ? 21 : 83, u = elapsed / tau, end = duration / tau;
    return (1 - (1 + u) * Math.exp(-u)) / (1 - (1 + end) * Math.exp(-end));
}

// Tile width fitted to the simulator's moving left/right edges at 1080p.
// The incoming tile overshoots once. The outgoing tile settles without bouncing.
function tileProgress(gaining, ms) {
    var t = ms / 1000;
    if (gaining) {
        if (ms >= 340) return 1;
        var decay = 19.46, frequency = 23.90;
        return 1 - Math.exp(-decay * t) * (Math.cos(frequency * t) + decay / frequency * Math.sin(frequency * t));
    }
    if (ms >= 420) return 1;
    var slow = 14.66, fast = 44.55;
    return 1 - (fast * Math.exp(-slow * t) - slow * Math.exp(-fast * t)) / (fast - slow);
}
