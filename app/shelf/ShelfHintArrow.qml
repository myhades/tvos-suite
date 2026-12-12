import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
Glass {
    width: 54; height: 21
    property var background
    frostA: background.back.frost; frostB: background.front.frost
    lightA: background.back.brightness; lightB: background.front.brightness
    shiftA: background.back.pictureShift; shiftB: background.front.pictureShift
    fade: background.mix; pageEdge: background.pageEdge; pageDirection: background.pageDirection
    // A narrow stroke picks up nearby detail as well as the pager's broader tint.
    sharpA: background.back.thumbnail
    sharpB: background.front.thumbnail
    material: Styles.swipeHint
    radius: 0
    opacity: 0.95

    // Shade the same glass as the pager first, then cut the chevron out of that result.
    layer.enabled: true
    layer.effect: ShaderEffect {
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform lowp float qt_Opacity;
            void main() {
                lowp vec3 glass = texture2D(source, qt_TexCoord0).rgb;
                lowp float luma = dot(glass, vec3(0.213, 0.715, 0.072));
                lowp float chroma = max(glass.r, max(glass.g, glass.b)) - min(glass.r, min(glass.g, glass.b));
                lowp float light = 0.368 + 0.74 * luma + 0.19 * chroma;
                lowp vec3 ink = clamp(vec3(light) + 1.22 * (glass - luma), 0.0, 1.0);
                highp vec2 p = qt_TexCoord0 * vec2(54.0, 21.0);
                highp vec2 v = vec2(abs(p.x - 27.0), p.y - 5.0);
                highp vec2 arm = vec2(24.0, 9.0);
                highp float dist = length(v - arm * clamp(dot(v,arm) / dot(arm,arm), 0.0, 1.0));
                lowp float alpha = qt_Opacity * clamp(3.5 - dist, 0.0, 1.0);
                gl_FragColor = vec4(ink, 1.0) * alpha;
            }"
    }
}
