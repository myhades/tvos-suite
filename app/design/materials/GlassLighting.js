.pragma library

// Geometry and edge coverage shared by differently tinted glass surfaces.
var contour = [
    "highp float roundDistance(highp vec2 q, highp float radius) {",
    "    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;",
    "}",
    // xy is the outward normal, z is signed distance in scene pixels.
    // Used for the cubic alert and for the control's animated, asymmetric corners.
    "highp vec3 continuousContour(highp vec2 q, highp vec2 radii, highp vec2 powers, highp vec2 signXY) {",
    "    highp vec2 side = q - radii;",
    "    if (min(q.x, q.y) <= 0.0) return side.x > side.y ? vec3(signXY.x, 0.0, side.x) : vec3(0.0, signXY.y, side.y);",
    "    highp vec2 curve = pow(q / radii, powers);",
    "    highp vec2 grad = powers * curve / max(q, vec2(0.00001));",
    "    highp float mag = max(length(grad), 0.00001);",
    "    return vec3(signXY * grad / mag, (curve.x + curve.y - 1.0) / mag);",
    "}",
    "highp vec3 rimDirections(highp float normalY, highp float vertical) {",
    "    return vec3(normalY < 0.0 ? vertical : 0.0, 1.0 - vertical, normalY > 0.0 ? vertical : 0.0);",
    "}",
    "highp float rimCoverage(highp float depth, highp float width) {",
    "    return clamp(width - depth + 0.5, 0.0, 1.0);",
    "}"
].join("\n");

// Shared lighting on the curved edge. Depth is measured in design pixels inwards.
var shader = contour + "\n" + [
    "mediump vec3 glassBody(mediump vec3 sharp, mediump vec3 frost, mediump vec3 centre, mediump float amount) {",
    "    return mix(mix(sharp, frost, amount), centre, 0.14);",
    "}",
    "const highp float glassLipDepth = 7.0;",
    "highp vec2 glassNormal(highp vec2 q, highp vec2 signXY) {",
    "    if (q.x > 0.0 && q.y > 0.0) return normalize(q) * signXY;",
    "    return q.x > q.y ? vec2(signXY.x, 0.0) : vec2(0.0, signXY.y);",
    "}",
    "highp float glassBend(highp float depth, highp float band, highp float bend) {",
    "    highp float t = clamp(depth / max(band, 0.01), 0.0, 1.0);",
    "    return bend * (1.0 - t) * (1.0 - t) / (1.0 + 1.4 * t);",
    "}",
    // A thin clear lip carries the local transmitted colour through the frosted body.
    // Change its exposure with the surface normal; compress highlights per channel.
    "mediump vec3 glassRim(mediump vec3 body, mediump vec3 transmitted, highp vec2 normal, highp float depth, highp float trim, mediump float gain) {",
    "    highp float facing = dot(normal, vec2(-0.48, -0.87727));",
    "    mediump float direction = 0.24 + 0.72 * max(facing, 0.0) + 0.14 * max(-facing, 0.0);",
    "    mediump float lip = 1.0 - smoothstep(0.1, 3.8 - trim, depth);",
    "    mediump float shoulder = 1.0 - smoothstep(0.0, glassLipDepth - trim, depth);",
    "    mediump vec3 tint = mix(body, transmitted, 0.90);",
    "    mediump vec3 exposed = tint * 2.9 / (1.0 + 1.9 * tint);",
    "    exposed += 0.18 * (1.0 - exposed);",
    "    mediump vec3 edge = mix(body, exposed, direction * (0.78 * lip + 0.22 * shoulder));",
    // Soft reflected light spans the bevel beyond the clear, brighter outer lip.
    "    mediump vec3 bounce = 0.07 + 0.32 * sqrt(max(tint, vec3(0.0)));",
    "    edge += (1.0 - edge) * bounce * shoulder * direction;",
    // Channel-wise exposure alone washes chroma out of warm and cool reflections.
    "    mediump float luma = dot(tint, vec3(0.2126, 0.7152, 0.0722));",
    "    mediump vec3 radiance = 2.3 * (tint - vec3(luma)) + 0.13 * smoothstep(0.28, 0.65, luma);",
    "    return mix(body, clamp(edge + direction * lip * radiance, 0.0, 1.0), gain);",
    "}"
].join("\n");

// Transmission is evaluated on the live, refracted backdrop. The thin lip
// reflects that same colour, with different exposure on each side of the panel.
var panelTone = [
    "mediump float panelLuma(mediump vec3 ground) {",
    "    return dot(ground, vec3(0.213, 0.715, 0.072));",
    "}",
    "mediump vec3 transmitPanel(mediump vec3 ground, mediump vec3 tone) {",
    "    mediump float luma = panelLuma(ground);",
    "    return tone.z + tone.x * luma + tone.y * (ground - luma);",
    "}"
].join("\n");

var alertRim = [
    "mediump vec3 alertReflection(mediump vec3 body, mediump vec3 ground, highp vec2 normal, highp float depth, bool light) {",
    "    highp vec3 sides = rimDirections(normal.y, abs(normal.y));",
    "    highp vec3 bands = vec3(rimCoverage(depth, 1.0), rimCoverage(depth, 2.0), rimCoverage(depth, 3.0));",
    "    bands = vec3(bands.x, bands.y - bands.x, bands.z - bands.y);",
    "    mediump float luma = panelLuma(ground);",
    "    if (light) {",
    "        mediump vec3 lift = sides.x * vec3(0.46, 0.35, 0.22) + sides.y * vec3(0.22, 0.15, 0.08) + sides.z * vec3(0.20, 0.11, 0.0);",
    "        return body + dot(bands, lift) * (1.0 - 0.50 * luma);",
    "    }",
    "    mediump vec3 lift = mix(vec3(0.16, 0.05, 0.02), vec3(0.25, 0.13, 0.075), sides.x);",
    "    mediump vec3 colour = mix(vec3(0.27, 0.24, 0.10), vec3(0.84, 0.85, 0.55), sides.x);",
    "    return body + dot(bands, lift) + dot(bands, colour) * (ground - luma);",
    "}"
].join("\n");

var menuRim = [
    "mediump vec3 menuReflection(mediump vec3 body, mediump vec3 ground, highp vec2 normal, highp float depth) {",
    "    highp vec3 sides = rimDirections(normal.y, abs(normal.y));",
    // The strongest coloured return sits just inside the outer boundary.
    "    highp float edge = 1.0 - smoothstep(1.5, 4.5, depth);",
    "    highp float lip = 1.0 - smoothstep(2.5, 5.5, depth);",
    "    mediump float luma = panelLuma(ground);",
    "    mediump float lift = dot(sides, vec3(0.13, 0.085, 0.040));",
    "    return body + edge * lift + lip * ((0.06 + 0.16 * sides.x) * luma + (0.13 + 1.17 * sides.x) * (ground - luma));",
    "}"
].join("\n");

var controlRim = [
    "mediump vec3 controlReflection(mediump vec3 body, lowp vec3 frost, lowp vec3 sharp, lowp float clarity) {",
    "    lowp vec3 transmitted = mix(frost,sharp,clarity);",
    "    lowp float intensity = dot(transmitted,vec3(0.213,0.715,0.072));",
    "    mediump vec3 lift = 0.151+0.17*intensity+1.74*(transmitted-intensity);",
    "    return min(vec3(1.0),body+lift);",
    "}",
    "highp vec3 controlRim(highp vec2 p, highp vec2 n, highp float depth, highp float radius,",
    "    highp float cornerProgress, highp float rimVisibility, highp float rimGain, highp float rimWidth, bool powerRim) {",
    "    // The round and oblong controls reflect two crescents. The power tile",
    "    // also reflects along its vertical sides, equally on the left and right.",
    "    highp float vertical=mix(max(0.0,(n.y*n.y-0.25)/0.75),abs(n.y),cornerProgress);",
    "    highp vec3 direction=rimDirections(n.y,vertical);",
    "    highp float strength=rimVisibility*rimGain*dot(direction,mix(vec3(1.0,0.035,0.39),vec3(1.0,0.50,0.39),cornerProgress));",
    "    highp float thickness=rimWidth*dot(direction,mix(vec3(2.12,1.9,1.46),vec3(2.86,2.83,2.0),cornerProgress));",
    "    if (powerRim && p.y>0.0) {",
    "        // Along either lower arc the reflected band narrows and dims",
    "        // before the diagonal, then widens again along the base.",
    "        highp float arc=(p.y-abs(p.x))/radius;",
    "        highp float trough=smoothstep(-1.14,-0.48,arc)*(1.0-smoothstep(-0.48,0.72,arc));",
    "        strength*=1.0-0.30*trough;",
    "        thickness*=1.0-0.29*trough;",
    "    }",
    "    highp float slope=dot(direction,mix(vec3(0.31,0.08,0.43),vec3(0.205,0.29,0.47),cornerProgress));",
    "    highp float lip=rimCoverage(depth,thickness)*clamp(1.0-slope*(depth-0.5),0.0,1.0);",
    "    return vec3(strength,thickness,lip);",
    "}"
].join("\n");
