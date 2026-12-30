import QtQuick 2.9
import "../ui"
import "../design/materials/TileLighting.js" as Lighting
Item {
    id: slot
    property var app: null
    readonly property string tile: app && app.tile || ''
    layer.enabled: useTile && app.tileGradient === "store"
    layer.effect: ShaderEffect {
        property variant tex
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D tex;
            uniform lowp float qt_Opacity;
            void main() {
                lowp vec4 col = texture2D(tex, qt_TexCoord0);
                " + Lighting.gradientShader(slot.app && slot.app.tileGradient) + "
                gl_FragColor = col * qt_Opacity;
            }"
    }
    layer.samplerName: "tex"
    readonly property string icon: app && app.icon || ''
    readonly property bool useTile: (planes.sources.length > 0 && !planes.failed) || (!!tile && banner.status !== Image.Error)
    readonly property bool useIcon: !useTile && !!icon && nativeIcon.status !== Image.Error
    readonly property bool ready: !!app && (useTile ? planes.ready || banner.status === Image.Ready :
                                            useIcon ? nativeIcon.status === Image.Ready : true)
    readonly property string iconSource: !ready ? '' : useTile && !planes.ready ? (app.tileSource || 'Built-in') :
                                         useIcon ? (app.iconSource || 'System Icon') : 'Built-in'

    Image {
        id: banner
        anchors.fill: parent
        visible: slot.useTile && !planes.ready
        source: slot.tile
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
    }
    IconPlanes {
        id: planes
        anchors.fill: parent
        sources: slot.app && slot.app.planes || []
        visible: slot.useTile && ready
    }
    IconTile {
        id: nativeIcon
        anchors.fill: parent
        visible: slot.useIcon
        source: slot.useTile ? '' : slot.icon
        color: slot.app && slot.app.color || '#45464c'
        decorate: false
    }
    // SettingsAppArtwork applies one continuous mask over both slots.
    Image {
        anchors.fill: parent
        source: slot.app && !slot.useTile && !slot.useIcon ? Ui.appPlaceholder : ""
    }
}
