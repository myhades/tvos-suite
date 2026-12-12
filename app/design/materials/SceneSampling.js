.pragma library

// Translate at native scale. Reflect only the exposed edge pixels to fill the viewport.
var shader = [
    "highp vec2 shelfUV(highp vec2 uv, highp float dx) {",
    "    highp float x = uv.x - dx;",
    "    return vec2(1.0 - abs(1.0 - abs(x)), uv.y);",
    "}",
    "lowp float shelfBlend(highp float x, lowp float fade, highp float edge, highp float dir) {",
    "    return dir == 0.0 ? fade : clamp((x - edge) * dir * 1920.0 + 0.5, 0.0, 1.0);",
    "}"
].join("\n");

var detailScrim = [
    "highp float detailScrim(highp float y) {",
    "    highp float t = (y - 490.0) / 590.0;",
    "    return (9.0 * clamp(t / 0.06, 0.0, 1.0)",
    "         + 117.0 * clamp((t - 0.06) / 0.55, 0.0, 1.0)",
    "         + 38.0 * clamp((t - 0.61) / 0.20, 0.0, 1.0)",
    "         + 28.0 * clamp((t - 0.81) / 0.19, 0.0, 1.0)) / 255.0;",
    "}"
].join("\n");
