import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/BackdropRegion.js" as Region
import "../design/materials"
import "../ui"

// The header and the module grid have separate blur fields; the rest of the
// launcher remains in focus under the full-screen shade.
Item {
    id: backdrop
    property Item scene
    property bool sampledBackground: false
    readonly property real sampleMix: scene ? 1 : 0
    property real blurProgress
    property real reveal
    property rect headerRect
    property rect panelRect
    property real panelCorner: 0
    readonly property alias sharp: sceneTexture
    readonly property alias soft: softened
    // The external overlay uses only the right-hand 640 pixels. Keep a 32 px
    // margin for the blur and refraction, aligned to all three downsample passes.
    readonly property rect sampleRect: sampledBackground
        ? Qt.rect(Region.field.x,0,Region.field.width,scene ? scene.height : Region.compactHeight)
        : Qt.rect(0,0,1920,1080)

    // Filtering at the measured grid keeps the broadest blur from collapsing
    // to 21 x 27 texels. Kernel offsets below are in screen pixels.
    readonly property int fieldColumns: sampledBackground ? (scene ? scene.fieldColumns || 56 : Region.columns) : 56
    readonly property real filterScale: sampledBackground ? fieldColumns / sampleRect.width : 1
    function bufferSize(divisor) {
        if (sampledBackground) return Qt.size(fieldColumns,Math.round(sampleRect.height*filterScale));
        return Qt.size(Math.ceil(sampleRect.width * filterScale / divisor),
                       Math.ceil(sampleRect.height * filterScale / divisor));
    }

    ShaderEffectSource {
        id: sceneTexture
        visible: false; smooth: true
        sourceItem: backdrop.scene
        sourceRect: backdrop.sampleRect
        textureSize: backdrop.bufferSize(1)
    }
    BlurPass { id: half; inputTexture: sceneTexture; textureSize: backdrop.bufferSize(2); spread: backdrop.filterScale }
    BlurPass { id: quarter; inputTexture: half; textureSize: backdrop.bufferSize(4); spread: backdrop.sampledBackground ? 2*backdrop.filterScale : 1 }
    BlurPass { id: eighth; inputTexture: quarter; textureSize: backdrop.bufferSize(8); spread: backdrop.sampledBackground ? 4*backdrop.filterScale : 1 }
    BlurPass { id: softened; up: true; spread: Styles.control.blurSpread*(backdrop.sampledBackground ? backdrop.filterScale : 0.125); inputTexture: eighth; textureSize: quarter.textureSize }

    ShaderEffect {
        id: field
        visible: !!backdrop.scene
        x: Math.min(backdrop.headerRect.x,backdrop.panelRect.x)-1
        y: Math.min(backdrop.headerRect.y,backdrop.panelRect.y)-1
        width: Math.max(backdrop.headerRect.x+backdrop.headerRect.width,
                        backdrop.panelRect.x+backdrop.panelRect.width)-x+1
        height: Math.max(backdrop.headerRect.y+backdrop.headerRect.height,
                         backdrop.panelRect.y+backdrop.panelRect.height)-y+1
        property vector4d area: Qt.vector4d(x,y,width,height)
        property rect header: backdrop.headerRect
        property rect panel: backdrop.panelRect
        property real corner: backdrop.panelCorner
        property real amount: backdrop.blurProgress
        property bool sampled: backdrop.sampledBackground
        property rect sampleRect: backdrop.sampleRect
        property variant sharp: sceneTexture
        property variant small: half
        property variant mediumBlur: quarter
        property variant broad: eighth
        property variant soft: softened
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform lowp float qt_Opacity;
            uniform highp vec4 area;
            uniform highp vec4 header;
            uniform highp vec4 panel;
            uniform highp float corner;
            uniform highp float amount;
            uniform bool sampled;
            uniform highp vec4 sampleRect;
            uniform sampler2D sharp;
            uniform sampler2D small;
            uniform sampler2D mediumBlur;
            uniform sampler2D broad;
            uniform sampler2D soft;

            void main() {
                highp vec2 pos=area.xy+area.zw*qt_TexCoord0;
                highp vec2 h=abs(pos-header.xy-header.zw*0.5);
                highp float cap=header.w*0.5-length(vec2(max(h.x-(header.z-header.w)*0.5,0.0),h.y));
                highp float headerRadius=1.3*smoothstep(0.0,22.0,cap);
                highp vec2 edges=panel.zw*0.5-abs(pos-panel.xy-panel.zw*0.5);
                highp vec2 q=vec2(corner)-edges;
                highp float inside=max(0.0,corner-length(max(q,0.0))-min(max(q.x,q.y),0.0));
                // Measured on the texture probe: about 2 px near the outer buttons
                // and 7–8 px in the central gap. The field reaches zero at the bounds.
                highp float panelRadius=min(8.1,0.76+0.052*inside)*smoothstep(0.0,2.2,inside);
                highp float radius=max(headerRadius,panelRadius)*amount;
                if (radius<0.005) { gl_FragColor=vec4(0.0); return; }
                highp vec2 uv=(pos-sampleRect.xy)/sampleRect.zw;
                mediump vec4 art;
                if (radius<1.2) art=mix(texture2D(sharp,uv),texture2D(small,uv),radius/1.2);
                else if (radius<2.6) art=mix(texture2D(small,uv),texture2D(mediumBlur,uv),(radius-1.2)/1.4);
                else if (radius<5.0) art=mix(texture2D(mediumBlur,uv),texture2D(broad,uv),(radius-2.6)/2.4);
                else art=mix(texture2D(broad,uv),texture2D(soft,uv),(radius-5.0)/3.9);
                // At the edge the real app is already visible through the
                // window. Blend into it as the reconstructed blur radius falls.
                lowp float coverage=sampled ? 0.74*smoothstep(0.0,3.2,radius) : 1.0;
                gl_FragColor=art*(qt_Opacity*coverage);
            }"
    }
    Rectangle {
        anchors.fill: parent; opacity: backdrop.reveal
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(0,0,0,Styles.centerScrim.x) }
            GradientStop { position: Styles.centerScrim.z / Math.max(Styles.centerScrim.z, backdrop.height); color: Qt.rgba(0,0,0,Styles.centerScrim.y) }
            GradientStop { position: 1; color: Qt.rgba(0,0,0,Styles.centerScrim.y) }
        }
    }
}
