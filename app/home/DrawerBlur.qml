import QtQuick 2.9
import "../design/materials"
import "../shelf"
import "../ui"

// A radius in 1080p scene pixels. Each stop is a filtered image of the same artwork.
// The last stop is PosterBlur's original reconstruction, including its up passes.
PosterBlur {
    id: blur
    property Item original
    property real amount: 0
    readonly property var radii: [0, 3.4, 7, 14, 28, 64]
    readonly property var levels: [original, fine, near, middle, broad, texture]
    readonly property real radius: amount * radii[radii.length - 1]
    readonly property int band: {
        for (var i = 1; i < radii.length - 1; ++i)
            if (radius < radii[i]) return i - 1;
        return radii.length - 2;
    }
    readonly property bool moving: amount > 0 && amount < 1
    readonly property Item currentTexture: amount <= 0 ? original : amount >= 1 ? texture : result

    // Reconstruct adjacent scales before magnifying them to avoid visible texel squares.
    BlurPass { id: fine; up: true; inputTexture: blur.halfTexture; textureSize: blur.level(2); spread: blur.spread }
    BlurPass { id: near; up: true; inputTexture: blur.quarterTexture; textureSize: blur.level(2); spread: blur.spread }
    BlurPass { id: middle; up: true; inputTexture: blur.eighthTexture; textureSize: blur.level(4); spread: blur.spread }
    BlurPass { id: broad; up: true; inputTexture: blur.coarseTexture; textureSize: blur.level(8); spread: blur.spread }

    ShaderEffect {
        id: sample
        anchors.fill: parent; visible: false
        property variant lower: blur.levels[blur.band]
        property variant upper: blur.levels[blur.band + 1]
        // Interpolate variance between neighboring kernels. At the sharp end, grow the
        // footprint on the original texture itself, before its first downsample.
        property real fraction: {
            var lo = blur.radii[blur.band], hi = blur.radii[blur.band + 1];
            return (blur.radius * blur.radius - lo * lo) / (hi * hi - lo * lo);
        }
        property size stepSize: Qt.size(blur.band === 0 ? blur.radius / Math.max(1, width) : 0,
                                        blur.band === 0 ? blur.radius / Math.max(1, height) : 0)
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D lower;
            uniform sampler2D upper;
            uniform highp vec2 stepSize;
            uniform mediump float fraction;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 uv = qt_TexCoord0;
                mediump vec4 a = texture2D(lower, uv);
                if (stepSize.x > 0.0) {
                    highp vec2 d = stepSize;
                    a = (4.0*a + texture2D(lower, uv+d) + texture2D(lower, uv-d)
                         + texture2D(lower, uv+vec2(d.x,-d.y)) + texture2D(lower, uv+vec2(-d.x,d.y))) / 8.0;
                }
                gl_FragColor = mix(a, texture2D(upper, uv), fraction) * qt_Opacity;
            }"
    }
    ShaderEffectSource {
        id: result
        sourceItem: blur.moving ? sample : null
        textureSize: blur.level(blur.band === 0 ? 1 : 2)
        visible: false; smooth: true
    }
}
