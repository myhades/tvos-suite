import QtQuick 2.9
import "../../ui"

// In the direct recording, secondary text adds about 148 levels to the
// glass underneath. A fixed translucent white loses the blue on dark glass.
UiText {
    id: label
    property Item surface
    property point panelPosition
    property bool instruction: false
    color:"white"
    font:instruction ? Style.setupInstruction : Style.setupBody
    wrapMode:Text.WordWrap
    lineHeightMode:Text.FixedHeight
    lineHeight:instruction ? 32 : 36
    layer.enabled:!!surface && width>0 && height>0
    layer.smooth:true
    layer.effect:ShaderEffect {
        property variant source
        property variant glass:label.surface
        property rect area:Qt.rect(label.panelPosition.x/740,label.panelPosition.y/900,
                                  label.width/740,label.height/900)
        property real gain:Style.setupBodyGain
        fragmentShader:"
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform sampler2D glass;
            uniform highp vec4 area;
            uniform lowp float qt_Opacity;
            uniform lowp float gain;
            void main(){
                lowp float coverage=texture2D(source,qt_TexCoord0).a;
                lowp vec3 bg=texture2D(glass,area.xy+qt_TexCoord0*area.zw).rgb;
                gl_FragColor=vec4(min(bg+gain,vec3(1.)),1.)*coverage*qt_Opacity;
            }"
    }
}
