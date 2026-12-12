import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/SceneSampling.js" as SceneSampling
import "../design/materials/Dither.js" as Dither

ShaderEffect {
    property var backdrop
    property bool pageIndicator: false
    property variant backFrost: pageIndicator ? backdrop.back.localFrost : backdrop.back.frost
    property variant frontFrost: pageIndicator ? backdrop.front.localFrost : backdrop.front.frost
    property vector2d shifts: Qt.vector2d(backdrop.back.pictureShift, backdrop.front.pictureShift)
    property vector2d gains: Qt.vector2d(backdrop.back.brightness, backdrop.front.brightness)
    property real fade: backdrop.mix
    property real pageDirection: backdrop.pageDirection
    property real pageEdge: backdrop.pageEdge
    property real detail: backdrop.detailShade
    property rect area: Qt.rect(x, y, width, height)
    property real sampleSpan: Styles.pager.sampleSpan
    property vector3d tone: pageIndicator ? Styles.pager.dotsTone : Styles.pager.arrowTone
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform highp vec4 area;
        uniform highp vec2 shifts;
        uniform highp vec2 gains;
        uniform highp float fade;
        uniform highp float pageEdge;
        uniform highp float pageDirection;
        uniform highp float detail;
        uniform highp float sampleSpan;
        uniform mediump vec3 tone;
        uniform sampler2D backFrost;
        uniform sampler2D frontFrost;
        uniform lowp float qt_Opacity;
        " + SceneSampling.shader + SceneSampling.detailScrim + Dither.shader + "
        void main() {
            highp vec2 size = area.zw;
            highp vec2 p = (qt_TexCoord0 - 0.5) * size;
            highp float r = size.y * 0.5;
            highp float d = length(vec2(max(0.0, abs(p.x) - (size.x * 0.5 - r)), p.y)) - r;
            lowp float alpha = clamp(0.5 - d, 0.0, 1.0) * qt_Opacity;
            if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }

            highp vec2 center = area.xy + size * 0.5;
            highp vec2 uv = (center + sampleSpan * p) / vec2(1920.0, 1080.0);
            highp float x = (center.x + p.x) / 1920.0;
            mediump vec3 art = mix(texture2D(backFrost, shelfUV(uv, shifts.x)).rgb * gains.x,
                                   texture2D(frontFrost, shelfUV(uv, shifts.y)).rgb * gains.y,
                                   shelfBlend(x, fade, pageEdge, pageDirection));
            mediump float luma = dot(art, vec3(0.213, 0.715, 0.072));
            mediump vec3 fill = clamp(tone.x * luma + tone.y * (art - luma) + tone.z, 0.0, 1.0);
            fill *= 1.0 - detail * detailScrim(center.y + p.y);
            gl_FragColor = ditherSdr(vec4(fill, 1.0) * alpha);
        }"
}
