import QtQuick 2.9

Item {
    id: keyHint
    property string preference: "LG Magic Remote"
    property string action: "home"
    readonly property string key: RemoteArtwork.keyFor(action, preference)
    property real inkOpacity: 1
    anchors.verticalCenter: parent.verticalCenter
    anchors.alignWhenCentered: false
    width: 21; height: width
    Image {
        id: keyArtwork
        visible: false
        source: RemoteArtwork.hintSource(keyHint.action, keyHint.preference)
        smooth: true
    }
    ShaderEffect {
        // Allow the outer antialiasing ramp to extend past the layout box.
        anchors.fill: parent; anchors.margins: -2
        opacity: keyHint.inkOpacity
        visible: keyArtwork.status === Image.Ready
        property variant source: keyArtwork
        property real diameter: parent.width
        // Optical offsets are fractions of the disc, shared by PiP and doorbell hints.
        readonly property bool tvKey: keyHint.key === "tv"
        readonly property bool homeKey: tvKey || keyHint.key === "home"
        property real artworkSize: diameter * (tvKey ? 1.035 : 1.02)
        property real strokeGain: tvKey ? 1.53 : 1.55
        property real centerY: diameter * (tvKey ? -0.004 : -0.024)
        fragmentShader: "
            #ifdef GL_OES_standard_derivatives
            #extension GL_OES_standard_derivatives : enable
            #endif
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform highp float diameter;
            uniform highp float artworkSize;
            uniform highp float strokeGain;
            uniform highp float centerY;
            uniform bool tvKey;
            uniform bool homeKey;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 p = (qt_TexCoord0 - 0.5) * (diameter + 4.0);
                // Other keycaps already include the calibrated outline and cutouts.
                // Integrate over one display pixel, including the clickpad's open rings.
                if (!homeKey) {
                    highp vec2 pixel = vec2(1.0);
                    #if !defined(GL_ES) || defined(GL_OES_standard_derivatives) || __VERSION__ >= 300
                    pixel = min(fwidth(p), vec2(2.0));
                    #endif
                    if (max(abs(p.x), abs(p.y)) > 0.5 * diameter + 1.0) {
                        gl_FragColor = vec4(0.0);
                        return;
                    }
                    highp float coverage = 0.0;
                    for (int j = 0; j < 4; ++j) {
                        for (int i = 0; i < 4; ++i) {
                            highp vec2 samplePoint = (p + (vec2(float(i), float(j)) - 1.5) * 0.25 * pixel) / diameter;
                            if (max(abs(samplePoint.x), abs(samplePoint.y)) < 0.5)
                                coverage += texture2D(source, 0.5 + samplePoint).a;
                        }
                    }
                    gl_FragColor = vec4(coverage * (qt_Opacity / 16.0));
                    return;
                }
                highp float r = length(p);
                highp float disc = 1.0 - smoothstep(-0.58, 0.58, r - diameter * 0.5);
                highp float ink = 0.0;
                if (r < diameter * 0.43) {
                    p.y -= centerY;
                    // Skip the added space between screen and stand per sample.
                    // Clamping a whole pixel to the seam repeats the edge of the frame.
                    for (int y = 0; y < 6; ++y) {
                        highp float sy = (p.y + (float(y) - 2.5) * 0.20) / artworkSize;
                        highp float sx = 1.0 / artworkSize;
                        if (tvKey) {
                            sy /= 1.06;
                            if (sy > 0.15 && sy < 0.185) continue;
                            if (sy >= 0.185) {
                                sy -= 0.035;
                                sx /= 1.14;
                            }
                        }
                        for (int x = 0; x < 6; ++x) {
                            highp float tx = (p.x + (float(x) - 2.5) * 0.20) * sx;
                            ink += 1.0 - texture2D(source, 0.5 + vec2(tx, sy)).a;
                        }
                    }
                    // The source artwork has a slightly lighter top rail.
                    highp float gain = strokeGain;
                    if (tvKey && p.y < -0.13 * diameter) gain *= 1.09;
                    ink = smoothstep(0.02, 0.98, ink * (gain / 36.0));
                }
                // A knockout exposes the same glass as the spaces between letters.
                gl_FragColor = vec4((1.0 - ink) * disc * qt_Opacity);
            }"
    }
}
