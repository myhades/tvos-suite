import QtQuick 2.9
import "../design/materials"
import "../design/materials/MaterialStyles.js" as Styles

Item {
    id: slide
    property alias source: photo.source
    property alias sourceSize: photo.sourceSize
    readonly property alias status: photo.status
    readonly property real aspect: width / height
    readonly property real photoAspect: photo.paintedHeight > 0 ? photo.paintedWidth / photo.paintedHeight : aspect
    readonly property bool hasMargins: Math.abs(photoAspect - aspect) > .001
    layer.enabled: true
    layer.smooth: true

    Loader {
        anchors.fill: parent
        active: photo.status === Image.Ready && slide.hasMargins
        sourceComponent: MaterialBlur {
            anchors.fill: parent
            material: Styles.artworkBackdrop
            scene: crop
            ShaderEffect {
                id: crop
                anchors.fill: parent
                visible: false
                property variant picture: photo
                property size coverage: Qt.size(Math.min(1, slide.aspect / slide.photoAspect),
                                               Math.min(1, slide.photoAspect / slide.aspect))
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D picture;
                    uniform highp vec2 coverage;
                    uniform lowp float qt_Opacity;
                    void main() {
                        gl_FragColor = texture2D(picture, (qt_TexCoord0 - 0.5) * coverage + 0.5) * qt_Opacity;
                    }"
            }
        }
    }
    Image {
        id: photo
        anchors.fill: parent
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
        smooth: true
    }
}
