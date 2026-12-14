.pragma library

// The source tiles are flattened. Measure their original fill at the same y
// outside the mark so the flat and layered versions use the same coverage.
function gradientShader(style) {
    if (!style) return "";
    var common = [
        "highp float y = qt_TexCoord0.y;",
        "highp vec3 base = texture2D(tex, vec2(.10, y)).rgb;",
        "highp vec3 delta = col.rgb - base;"
    ];
    if (style === "store") return common.concat([
        // Red separates the translucent strokes from the cyan-blue background.
        "highp vec3 fill = mix(vec3(4.,185.,255.),vec3(4.,105.,255.),y)/255.;",
        "highp float mask = max(0.,delta.r)/(1.-base.r);",
        "highp float overlap = smoothstep(.81,.96,mask);",
        "highp float tip = mix(.60,.80,smoothstep(.42,.58,qt_TexCoord0.x));",
        "highp float tint = mix(.95,tip,smoothstep(.47,.79,y));",
        "highp float coverage = mask * mix(tint,.93,overlap);",
        "highp vec3 ink = vec3(coverage,min(1.,coverage*1.18),0.);",
        "col.rgb = mix(fill,vec3(1.),ink) + .38*min(delta,vec3(0.));"
    ]).join("\n");
    return common.concat([
        // The lower teeth transmit more of the graphite base than the top rim.
        "highp vec3 fill = mix(vec3(167.,167.,172.),vec3(94.,93.,95.),y)/255.;",
        "highp vec3 mask = max(delta,vec3(0.))/(1.-base);",
        "highp float coverage = 1.0 - .40*smoothstep(.22,.91,y);",
        "mask += .07*smoothstep(.04,.35,mask.r)*(1.-smoothstep(.52,.82,mask.r));",
        "col.rgb = mix(fill,vec3(1.),mask*coverage) + .22*min(delta,vec3(0.));"
    ]).join("\n");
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
