import QtQuick 2.9
import "../../ui"
import "../../design/motion/Curves.js" as Curves

// Each animated glyph uses 36 masks at 20 ms intervals, underneath the shared entrance motion.
ShaderEffect {
    id: icon
    property string symbol
    property real elapsed: -1
    property real departure: 1
    property color ink: Style.setupAccent
    readonly property var light: Curves.fromPoints([
        [0,0],[33,.12],[67,.23],[100,.36],[133,.55],[167,.83],[200,.97],[233,1]])
    readonly property var sizeCurve: Curves.fromPoints([
        [0,0],[33,.096],[83,.24],[133,.346],[183,.5],[233,.615],
        [283,.721],[366,.827],[466,.923],[566,.962],[716,1]])
    opacity: elapsed<=0 ? 0 : departure*Curves.progressAt(light,elapsed/light.duration)
    scale: .48+.52*Curves.progressAt(sizeCurve,Math.max(0,elapsed)/sizeCurve.duration)
    readonly property real frame: Math.min(35,Math.max(0,elapsed/20))
    property variant source: Image {
        visible: false
        // Decode the sheet during the page turn, before the icon starts tracing.
        asynchronous: true
        source: icon.symbol ? "../assets/"+icon.symbol+".png" : ""
        smooth: true
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform lowp vec4 ink;
        uniform highp float frame;
        uniform lowp float qt_Opacity;
        lowp float coverage(highp float i) {
            highp vec2 cell=vec2(mod(i,6.0),floor(i/6.0));
            return texture2D(source,(cell+qt_TexCoord0)/6.0).r;
        }
        void main() {
            lowp float mask=mix(coverage(floor(frame)),coverage(ceil(frame)),fract(frame));
            gl_FragColor=ink*(mask*qt_Opacity);
        }"
}
