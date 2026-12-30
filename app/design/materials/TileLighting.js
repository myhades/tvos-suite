.pragma library
.import "GlassLighting.js" as Glass

// The source tiles are flattened. Measure their original fill at the same y
// outside the mark so the flat and layered versions use the same coverage.
function gradientShader(style) {
    if (style !== "store") return "";
    return [
        "highp float y = qt_TexCoord0.y;",
        "highp vec3 base = texture2D(tex, vec2(.10, y)).rgb;",
        "highp vec3 delta = col.rgb - base;",
        // Red separates the translucent strokes from the cyan-blue background.
        "highp vec3 fill = mix(vec3(4.,185.,255.),vec3(4.,105.,255.),y)/255.;",
        "highp float mask = max(0.,delta.r)/(1.-base.r);",
        "highp float overlap = smoothstep(.81,.96,mask);",
        "highp float tip = mix(.60,.80,smoothstep(.42,.58,qt_TexCoord0.x));",
        "highp float tint = mix(.95,tip,smoothstep(.47,.79,y));",
        "highp float coverage = mask * mix(tint,.93,overlap);",
        "highp vec3 ink = vec3(coverage,min(1.,coverage*1.18),0.);",
        "col.rgb = mix(fill,vec3(1.),ink) + .38*min(delta,vec3(0.));"
    ].join("\n");
}

// tvOS 27.2 Home, 4K. The rim adds the same RGB increment on light
// and dark icons. Only the broad reflection mixes towards white.
var appShader = Glass.contour + "\n" + [
    "lowp vec4 lightIcon(lowp vec4 col, highp vec2 uv, highp vec2 size, highp float radius, lowp float lit) {",
    "    highp vec2 p = (uv - 0.5) * size;",
    "    highp float corner = min(radius * 1.46, min(size.x,size.y) * 0.5);",
    "    highp vec2 q = abs(p) - size * 0.5 + corner;",
    "    highp vec3 edge = continuousContour(q, vec2(corner), vec2(2.9), sign(p));",
    "    highp float depth = -edge.z;",
    "    highp float across = abs(uv.x - 0.5);",
    "    lowp float ends = 1.0 - 0.72 * smoothstep(0.17, 0.49, across);",
    "    mediump float band = edge.y < 0.0 ? mix(41.,63.,lit) : mix(26.,47.,lit);",
    "    mediump float side = mix(2.,5.,lit) + 10. * abs(uv.y - 0.5) * 2.;",
    "    lowp float rim = mix(side, band * ends, edge.y * edge.y) / 255.;",
    "    rim *= 1.0 - smoothstep(mix(1.25,1.08,lit), mix(1.75,2.37,lit), depth);",
    "    if (lit > 0.0) {",
    "        highp vec2 d = (uv - vec2(.38,-.19)) / vec2(.29,.34);",
    "        lowp float pool = .184 * lit * exp(-.5 * (dot(d,d) + .31*d.x*d.y));",
    "        col.rgb += (col.a - col.rgb) * pool;",
    "    }",
    "    col.rgb = min(vec3(col.a), col.rgb + col.a * rim);",
    "    lowp float coverage = clamp(0.5 + depth * 1.8, 0.0, 1.0);",
    // The thin dark lip follows only the curved, subpixel part of the edge.
    "    col.rgb *= 1. - .75 * (1. - coverage) * smoothstep(0., 8., min(q.x,q.y));",
    "    return col * coverage;",
    "}"
].join("\n");

// Keep the gear and its inset shadow from the original artwork. It enlarges
// slightly within the tile and darkens towards the bottom as focus arrives.
function sampleArtwork(style) {
    if (style === "settings") return [
        "lowp vec4 col = texture2D(tex, (qt_TexCoord0 - .5) / (1. + .020 * lit) + .5);",
        "col.rgb = max(vec3(0.), col.rgb - vec3(.071 * qt_TexCoord0.y * lit * col.a));"
    ].join("\n");
    return "lowp vec4 col = texture2D(tex, qt_TexCoord0);\n" + gradientShader(style);
}

// Returns the coverage of the rounded tile and the amount of white light to composite on it.
// Both pools have a Gaussian tail. Poster lighting keeps its upper-centre placement and circular footprint.
var shader = [
    "highp vec2 tileLighting(highp vec2 p, highp vec2 size, highp float radius, lowp float focus, bool poster) {",
    "    highp vec2 centre = size * 0.5;",
    "    highp vec2 q = abs(p - centre) - (centre - vec2(radius));",
    "    highp float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;",
    "    highp vec2 signXY = sign(p - centre);",
    "    highp vec2 normal = (q.x > 0.0 && q.y > 0.0) ? normalize(q) * signXY :",
    "        (q.x > q.y ? vec2(signXY.x, 0.0) : vec2(0.0, signXY.y));",
    "    highp float depth = max(0.0, -dist);",
    "    highp float x = p.x / size.x;",
    "    highp float across = abs(x - (normal.y < 0.0 ? 0.47 : 0.50));",
    "    highp float ends = 1.0 - 0.70 * smoothstep(0.18, 0.50, across);",
    "    lowp float side = mix(0.018, 0.035, focus);",
    "    lowp float band = normal.y < 0.0 ? mix(0.19, 0.33, focus) : mix(0.10, 0.20, focus);",
    "    lowp float rim = mix(side, band * ends, normal.y * normal.y);",
    "    lowp float light = rim * (1.0 - smoothstep(0.70, mix(2.35, 2.70, focus), depth));",
    "    if (focus > 0.0) {",
    "        highp vec2 delta = poster ? (p - vec2(centre.x, -0.02 * size.y)) / (0.30 * size.x)",
    "                                  : (p / size - vec2(0.37, -0.11)) / vec2(0.30, 0.31);",
    "        highp float metric = dot(delta, delta) + (poster ? 0.0 : 0.27 * delta.x * delta.y);",
    "        lowp float pool = (poster ? 0.18 : 0.158) * exp(-0.5 * metric);",
    "        light += (1.0 - light) * focus * pool;",
    "    }",
    "    return vec2(clamp(0.5 - dist, 0.0, 1.0), clamp(light, 0.0, 1.0));",
    "}"
].join("\n");
