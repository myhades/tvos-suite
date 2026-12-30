import QtQuick 2.9
import QtQuick.Window 2.2

// Opt-in single line. Bind motion.distance to the longest travel in a group.
Item {
    id: line
    property alias text: label.text
    property alias font: label.font
    property alias color: label.color
    property bool highlighted: false
    property MarqueeMotion motion
    property real gap: 40
    property real fadeWidth: 12
    property real minimumResolution: 1
    implicitWidth: Math.ceil(label.implicitWidth)
    implicitHeight: label.implicitHeight
    readonly property real travel: highlighted && width > 0 && implicitWidth > width ? implicitWidth + gap : 0
    onTextChanged: if (travel && motion) motion.reset()
    readonly property real scrollX: travel && motion && motion.offset < travel ? motion.offset : 0

    UiText {
        id: label
        width: parent.width
        textFormat: Text.PlainText
        maximumLineCount: 1
        elide: Text.ElideRight
        visible: !line.travel
    }
    Loader {
        anchors.fill: parent
        active: line.travel > 0
        sourceComponent: Item {
            id: viewport
            clip: true
            layer.enabled: true
            layer.smooth: true
            readonly property real resolution: Math.max(line.minimumResolution,
                Window.window ? Window.window.width * Screen.devicePixelRatio / 1920 : 1)
            layer.textureSize: Qt.size(Math.ceil(width * resolution), Math.ceil(height * resolution))
            layer.effect: ShaderEffect {
                property real leading: Math.min(1, line.scrollX / Math.max(1, line.fadeWidth))
                property real feather: Math.min(.5, line.fadeWidth / Math.max(1, line.width))
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform lowp float qt_Opacity;
                    uniform highp float leading;
                    uniform highp float feather;
                    void main() {
                        highp float x = qt_TexCoord0.x;
                        highp float w = max(.0001, feather);
                        lowp float mask = mix(1., smoothstep(0.,w,x),leading) * smoothstep(0.,w,1.-x);
                        gl_FragColor = texture2D(source,qt_TexCoord0) * mask * qt_Opacity;
                    }"
            }
            Repeater {
                model: 2
                UiText {
                    x: index * line.travel - line.scrollX
                    text: line.text; font: line.font; color: line.color
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                }
            }
        }
    }
}
