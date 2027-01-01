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
    property vector3d tone: Styles.button.glassTone
    property vector3d focusTone: Qt.vector3d(0,0,1)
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
        uniform mediump vec3 focusTone;
        uniform lowp float emphasis;
        uniform lowp float qt_Opacity;
        " + Lighting.panelTone + "
        void main() {
            highp vec2 p = (qt_TexCoord0 - .5) * extent;
            highp float r = extent.y * .5;
            highp float d = length(vec2(max(0.,abs(p.x)-extent.x*.5+r),p.y))-r;
            lowp float a = clamp(.5-d,0.,1.) * qt_Opacity;
            // Soften the broad cloud shapes on the already blurred panel.
            highp vec2 uv = area.xy + qt_TexCoord0*area.zw;
            highp vec2 stepUV = (1.-emphasis) * 27. * area.zw / extent;
            highp vec2 across = vec2(stepUV.x,-stepUV.y);
            mediump vec3 ground = texture2D(source,uv).rgb * .2
                + (texture2D(source,uv+stepUV).rgb + texture2D(source,uv-stepUV).rgb
                 + texture2D(source,uv+across).rgb + texture2D(source,uv-across).rgb) * .2;
            mediump vec3 idle = clamp(transmitPanel(ground,tone),0.,1.);
            mediump vec3 focus = transmitPanel(ground,focusTone);
            gl_FragColor = vec4(mix(idle,clamp(focus,0.,1.),emphasis)*a,a);
        }"
}
