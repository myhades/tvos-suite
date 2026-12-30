import QtQuick 2.9
import "GlassLighting.js" as Lighting
import "MaterialStyles.js" as Styles

// A capsule over a texture-backed panel. Reuse its resolved colour without
// another backdrop capture or blur for each button.
ShaderEffect {
    id: fill
    property Item surface
    property real emphasis: 0
    readonly property variant source: surface
    readonly property vector3d tone: Styles.button.glassTone
    readonly property color selected: Styles.button.focus
    readonly property size extent: Qt.size(width,height)
    readonly property rect area: {
        if (!visible || !surface || !surface.width || !surface.height) return Qt.rect(0,0,1,1);
        // Subscribe to every local translation, including list and page motion.
        var item=fill;
        while (item && item!==surface.parent) {
            item.x; item.y; item.scale;
            item=item.parent;
        }
        if (!item) return Qt.rect(0,0,1,1);
        var p=mapToItem(surface,0,0), q=mapToItem(surface,width,height);
        return Qt.rect(p.x/surface.width,p.y/surface.height,
                       (q.x-p.x)/surface.width,(q.y-p.y)/surface.height);
    }
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform highp vec4 area;
        uniform highp vec2 extent;
        uniform mediump vec3 tone;
        uniform lowp vec4 selected;
        uniform lowp float emphasis;
        uniform lowp float qt_Opacity;
        " + Lighting.panelTone + "
        void main() {
            highp vec2 p = (qt_TexCoord0 - .5) * extent;
            highp float r = extent.y * .5;
            highp float d = length(vec2(max(0.,abs(p.x)-extent.x*.5+r),p.y))-r;
            lowp float a = clamp(.5-d,0.,1.) * qt_Opacity;
            mediump vec3 ground = texture2D(source,area.xy+qt_TexCoord0*area.zw).rgb;
            mediump vec3 idle = clamp(transmitPanel(ground,tone),0.,1.);
            gl_FragColor = vec4(mix(idle,selected.rgb,emphasis)*a,a);
        }"
}
