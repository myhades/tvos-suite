.pragma library

// A separable Gaussian. Each filtered lookup combines two adjacent texels using bilinear interpolation.
function buildKernel(radius, sigma, stepScale) {
    var weights = [], sum = 0, i;
    for (i = 0; i <= radius; ++i) {
        var w = Math.exp(-0.5 * i * i / (sigma * sigma));
        weights.push(w);
        sum += i === 0 ? w : 2 * w;
    }
    var lines = ["lowp vec3 blurMenu(highp vec2 uv, highp vec2 axis) {"];
    if (stepScale) lines.push("    axis *= " + stepScale + ";");
    lines.push("    mediump vec3 c = texture2D(source, uv).rgb * " + (weights[0] / sum).toFixed(8) + ";");
    for (i = 1; i < radius; i += 2) {
        var pair = weights[i] + weights[i + 1];
        var offset = (i + weights[i + 1] / pair).toFixed(6);
        lines.push("    c += (texture2D(source, uv + axis * " + offset + ").rgb +" +
                   " texture2D(source, uv - axis * " + offset + ").rgb) * " + (pair / sum).toFixed(8) + ";");
    }
    lines.push("    return c;", "}");
    return lines.join("\n");
}
var shader = buildKernel(14, 5.8);
// A wider, contiguous kernel for the app menus. Scaling the short kernel's
// offsets skips source texels and aliases repeating artwork into the frosted area.
var contextRadius = 36;
var contextHorizontal = buildKernel(contextRadius, 14.5);
// Each intermediate row covers two input rows. Adjacent filtered rows can
// again be paired with bilinear lookups in the vertical pass.
var contextVertical = buildKernel(contextRadius / 2, 7.25);
// Keep both passes clearer near the rim, where detail shows through the glass.
var dialogShader = [
    "uniform highp vec2 blurExtent;",
    "uniform highp float blurInset;",
    "highp float dialogStepScale(highp vec2 uv) {",
    "    highp vec2 edges = (0.5 - abs(uv - 0.5)) * blurExtent - blurInset;",
    "    return mix(0.42, 1.0, smoothstep(10.0, 78.0, min(edges.x, edges.y)));",
    "}"
].join("\n") + "\n" + buildKernel(34, 13.5, "dialogStepScale(uv)");
