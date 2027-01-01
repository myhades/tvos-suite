import QtQuick 2.9

ShaderEffect {
    id: glyph
    property var device
    // Keep the last hand position while the cancelled indicator fades away.
    property real fraction: 1
    readonly property double endTime: device && device.minutes ? device.deadline : 0
    function sync() {
        if (endTime && device.minutes)
            fraction = Math.max(0, Math.min(1, (endTime - Date.now()) / (60000 * device.minutes)))
    }
    onEndTimeChanged: sync()
    Timer {
        running: glyph.visible && glyph.endTime > 0 && glyph.fraction > 0
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: glyph.sync()
    }
    property real viewportScale: 1
    property color ink: "#00c7b3"
    property real aa:1/Math.max(1,width*viewportScale)
    fragmentShader:"varying highp vec2 qt_TexCoord0; uniform highp float fraction; uniform highp float aa;
        uniform lowp float qt_Opacity; uniform lowp vec4 ink;
        void main(){
            highp vec2 p=qt_TexCoord0-.5;
            highp float ring=abs(length(p)-.424)-.051;
            highp float angle=6.2831853*fraction;
            highp float arc=mod(atan(p.x,-p.y)+6.2831853,6.2831853);
            highp float caps=min(length(p+vec2(0.,.424)),length(p-.424*vec2(sin(angle),-cos(angle))));
            lowp float active=arc<=angle ? 1. : 1.-smoothstep(.051-aa,.051+aa,caps);
            highp vec2 hand=mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
            highp float needle=max(abs(hand.x)-max(.014,.069+.17*hand.y),max(-.31-hand.y,hand.y));
            lowp float dial=(1.-smoothstep(-aa,aa,ring))*mix(.26,1.,active);
            lowp float a=max(dial,1.-smoothstep(-aa,aa,min(needle,length(p)-.069)))*qt_Opacity;
            gl_FragColor=ink*a;
        }"
}
