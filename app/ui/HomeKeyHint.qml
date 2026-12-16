import QtQuick 2.9

Item {
    id: keyHint
    property string preference: "LG Magic Remote"
    property real inkOpacity: 1
    anchors.verticalCenter: parent.verticalCenter
    width: 21; height: width
    Image {
        id: keyArtwork
        visible: false
        source: RemoteButtons.hintSource('expandDoorbell', keyHint.preference)
        smooth: true
    }
    ShaderEffect {
        // Allow the outer antialiasing ramp to extend past the layout box.
        anchors.fill: parent; anchors.margins: -2
        opacity: keyHint.inkOpacity
        visible: keyArtwork.status === Image.Ready
        property variant source: keyArtwork
        property real diameter: parent.width
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform highp float diameter;
            uniform lowp float qt_Opacity;
            void main() {
                highp vec2 p = (qt_TexCoord0 - 0.5) * (diameter + 4.0);
                highp float r = length(p);
                highp float disc = 1.0 - smoothstep(-0.80, 0.80, r - diameter * 0.5);
                highp float ink = 0.0;
                if (r < diameter * 0.43) {
                    // Integrate the original negative strokes over the pixel area.
                    for (int y = 0; y < 6; ++y) {
                        for (int x = 0; x < 6; ++x) {
                            highp vec2 offset = (vec2(float(x),float(y)) - 2.5) * 0.20;
                            ink += 1.0 - texture2D(source, 0.5 + (p + offset) / diameter).a;
                        }
                    }
                    ink = min(1.0, ink * (1.45 / 36.0));
                }
                gl_FragColor = vec4(vec3(1.0 - ink), 1.0) * (disc * qt_Opacity);
            }"
    }
}
