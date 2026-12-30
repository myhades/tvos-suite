import QtQuick 2.9
import "../ui"

Item {
    id: panel
    property Item center
    property real motion
    property bool current
    readonly property bool paired: center.companionScenes !== null
    readonly property var scenes: paired ? center.companionScenes : [
        {title:"Leave Home", glyph:"scene-leave", tint:"#ffd067"},
        {title:"Good Night", glyph:"scene-night", tint:"#c7a6ff"},
        {title:"Bedroom Bright", glyph:"scene-home", tint:"#fff0cc"}
    ]
    readonly property int pageSize: 6
    readonly property int pageStart: Math.max(0, Math.floor((center.row-center.sceneStart)/pageSize)*pageSize)
    readonly property var visibleScenes: scenes.slice(pageStart,pageStart+pageSize)
    readonly property int sceneY: center.sceneTop
    function buttonAt(index) {
        return index<center.sceneStart ? preview : sceneButtons.itemAt(index-center.sceneStart-pageStart);
    }
    function selectScene(index) {
        if (index<0 || index>=scenes.length) return;
        center.sceneActions.start(scenes[index],paired ? center.runScene : null);
    }
    // The image itself is the same item from the tile through to full screen.
    MouseArea {
        id: preview
        Accessible.name: panel.center.cameraName
        width: 432; height: 243; enabled: panel.center.hasHomeCamera && panel.current
        hoverEnabled: panel.center.pointerEnabled
        onPositionChanged: if (panel.current) panel.center.row=0
        onClicked: { panel.center.row=0; panel.center.activate(); }
    }
    CenterText {
        x: 2; y: panel.sceneY - 49; width: 422; height: 34
        visible: panel.center.hasHomeCamera && panel.scenes.length>0
        center: panel.center; motion: panel.motion; text: Ui.text("Scenes").toLocaleUpperCase()
        font: Style.face(22, Font.DemiBold); verticalAlignment: Text.AlignVCenter
    }
    Repeater {
        id: sceneButtons
        model: panel.visibleScenes.length
        delegate: CenterButton {
            id: tile
            readonly property var scene: panel.visibleScenes[index] || ({})
            readonly property var frame: panel.center.sceneActions.frame(scene)
            readonly property color tint: scene.tint || "#f4f3f5"
            readonly property bool white: Qt.colorEqual(tint, "#f4f3f5") || Qt.colorEqual(tint, "white")
            readonly property real mixLevel: !white && frame ? frame.color : 0
            readonly property color neutral: Qt.rgba(1-.91*emphasis,1-.91*emphasis,1-.90*emphasis,1)
            function blend(level) {
                return Qt.rgba(neutral.r+(tint.r-neutral.r)*level, neutral.g+(tint.g-neutral.g)*level,
                               neutral.b+(tint.b-neutral.b)*level,1);
            }
            readonly property int sceneIndex: panel.pageStart + index
            readonly property int homeRow: panel.center.sceneStart + sceneIndex
            x: (index%2)*224; y: panel.sceneY+Math.floor(index/2)*100; width: 208; height: 88
            center: panel.center; motion: panel.motion; selected: panel.current && panel.center.row===homeRow
            readonly property string title: panel.paired ? scene.title : Ui.text(scene.title)
            readonly property string statusText: panel.center.sceneActions.failures[scene.id || scene.title] === true
                ? Ui.text("Failed") : scene.available === false ? Ui.text("No Response") : ""
            Accessible.name: title + (statusText ? ", " + statusText : "")
            onPointed: if (panel.current) panel.center.row=homeRow
            onActivated: if (panel.current) { panel.center.row=homeRow; panel.center.activate(); }
            SymbolIcon {
                x: 18; width: 38; height: 36; anchors.verticalCenter: parent.verticalCenter
                glyph: tile.scene.glyph || "scene-home"; symbol: tile.scene.symbol || ""
                mode: "mono"; ink: tile.blend(tile.mixLevel)
            }
            ShaderEffect {
                x: 6; width: 62; height: 62; anchors.verticalCenter: parent.verticalCenter
                property real progress: tile.frame ? tile.frame.arc : 0
                property color ink: tile.blend(tile.mixLevel)
                opacity: tile.frame ? tile.frame.opacity : 0
                visible: opacity>0 && progress>0
                fragmentShader: "varying highp vec2 qt_TexCoord0;
                    uniform highp float progress;
                    uniform lowp vec4 ink;
                    uniform lowp float qt_Opacity;
                    void main() {
                        highp vec2 p = (qt_TexCoord0-.5)*62.;
                        highp float angle = 6.2831853*progress;
                        highp float a = mod(atan(p.x,-p.y)+6.2831853,6.2831853);
                        highp vec2 endPoint = vec2(sin(angle),-cos(angle))*27.;
                        highp float d = a<=angle ? abs(length(p)-27.) :
                            min(length(p-vec2(0.,-27.)),length(p-endPoint));
                        gl_FragColor = ink * qt_Opacity * (1.-smoothstep(1.75,3.05,d));
                    }"
            }
            Column {
                x: 73; width: parent.width-x-9; anchors.verticalCenter: parent.verticalCenter
                UiText {
                    width: parent.width; text: tile.title; textFormat: Text.PlainText
                    font: Style.face(22, Font.Medium); color: tile.neutral
                    wrapMode: Text.WordWrap; maximumLineCount: tile.statusText ? 1 : 2
                    elide: Text.ElideRight
                }
                UiText {
                    width: parent.width; height: 27; visible: !!tile.statusText
                    text: tile.statusText; textFormat: Text.PlainText
                    font: Style.face(20, Font.Medium); color: tile.neutral; opacity: .65 - .15*tile.emphasis
                    verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
                }
            }
        }
    }
}
