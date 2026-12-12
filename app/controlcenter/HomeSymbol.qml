import QtQuick 2.9

ShaderEffect {
    id: icon
    property string imageMask
    property string glyph
    property string symbol
    property color ink: "white"
    property variant source: mask
    Image {
        id: mask
        anchors.fill: parent
        visible: false
        smooth: true
        mipmap: true
        fillMode: Image.PreserveAspectFit
        source: icon.imageMask ? icon.imageMask : icon.symbol ? Qt.resolvedUrl("../../assets/ui/home-symbols/" + icon.symbol + ".png") :
                icon.glyph ? Qt.resolvedUrl("../../assets/ui/control-center/" + icon.glyph + ".png") : ""
        // Preserve the glyph's aspect even when it is drawn in a square button.
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(2, Math.ceil(width*2)), Math.max(2, Math.ceil(height*2)))
    }
    fragmentShader: "varying highp vec2 qt_TexCoord0;
        uniform sampler2D source; uniform lowp vec4 ink; uniform lowp float qt_Opacity;
        void main() { gl_FragColor = ink * texture2D(source, qt_TexCoord0).a * qt_Opacity; }"
}
