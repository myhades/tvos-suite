import QtQuick 2.9
import "../ui"

// The inactive glyphs take on the hue of the transmitted light. A focused module
// uses dark ink on white. This mask contains only text and neutral artwork.
ShaderEffect {
    readonly property bool solidPanel: Accessibility.opaque
    readonly property bool strongInk: Accessibility.contrast
    property variant source
    property Item center
    property Item sampleItem
    property real motion
    property real emphasis: 0
    property color solidInk: "transparent"
    property real sampleMix: center.backdrop.sampleMix
    property variant soft: center.backdrop.soft
    property point start: { motion; return sampleItem.mapToItem(center,0,0); }
    property point end: { motion; return sampleItem.mapToItem(center,sampleItem.width,sampleItem.height); }
    property rect sampleRect: center.backdrop.sampleRect
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform sampler2D soft;
        uniform lowp float sampleMix;
        uniform highp vec2 start;
        uniform highp vec2 end;
        uniform highp vec4 sampleRect;
        uniform lowp float emphasis;
        uniform lowp vec4 solidInk;
        uniform lowp float qt_Opacity;
        uniform bool solidPanel;
        uniform bool strongInk;
        void main() {
            lowp vec4 shape=texture2D(source,qt_TexCoord0);
            // Qt's subpixel text can give this white mask different RGB and alpha
            // coverage. Use one grayscale coverage for both ink and compositing.
            lowp float coverage=dot(shape.rgb,vec3(0.213,0.715,0.072))*qt_Opacity;
            if (solidInk.a>0.0) { gl_FragColor=solidInk*coverage; return; }
            highp vec2 uv=(mix(start,end,qt_TexCoord0)-sampleRect.xy)/sampleRect.zw;
            lowp vec3 art=texture2D(soft,uv).rgb*sampleMix;
            lowp float luma=dot(art,vec3(0.213,0.715,0.072));
            lowp vec3 ink=clamp(vec3(0.755)+0.88*art-0.24*luma,0.0,1.0);
            ink=mix(strongInk || solidPanel ? vec3(1.) : ink,vec3(strongInk ? 0. : .09),emphasis);
            gl_FragColor=vec4(ink,1.0)*coverage;
        }"
}
