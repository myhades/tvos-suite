.pragma library

// Interleaved gradient noise (Jorge Jimenez), used for rounding at the 8-bit SDR output.
// Sharing a fixed threshold across channels keeps greys neutral and RGB bounded by alpha.
var threshold = [
    "highp float sdrThreshold() {",
    "    return fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));",
    "}"
].join("\n");

var shader = threshold + "\n" + [
    "highp vec4 ditherSdr(highp vec4 premul) {",
    "    highp float threshold = sdrThreshold();",
    "    return floor(clamp(premul, 0.0, 1.0) * 255.0 + threshold) / 255.0;",
    "}"
].join("\n");
