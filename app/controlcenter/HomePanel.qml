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
    function selectScene(index) {
        if (index<0 || index>=scenes.length) return;
        function confirm() { feedback.index=index; feedback.restart(); }
        if (paired && center.runScene) center.runScene(scenes[index].id, confirm);
        else confirm();
    }
    Timer { id: feedback; interval: 540; property int index: -1; onTriggered: index=-1 }
    // The image itself is the same item from the tile through to full screen.
    MouseArea {
        width: 432; height: 243; enabled: panel.center.hasHomeCamera && panel.current
        hoverEnabled: panel.center.pointerEnabled
        onPositionChanged: if (panel.current) panel.center.row=0
        onClicked: { panel.center.row=0; panel.center.activate(); }
    }
    CenterText {
        x: 2; y: panel.sceneY - 49; width: 422; height: 34
        visible: panel.center.hasHomeCamera && panel.scenes.length>0
        center: panel.center; motion: panel.motion; text: Ui.text("Scenes").toLocaleUpperCase()
        font.pixelSize: 22; font.weight: Font.DemiBold; verticalAlignment: Text.AlignVCenter
    }
    Repeater {
        model: panel.visibleScenes
        delegate: CenterButton {
            readonly property int sceneIndex: panel.pageStart + index
            readonly property int homeRow: panel.center.sceneStart + sceneIndex
            x: (index%2)*224; y: panel.sceneY+Math.floor(index/2)*100; width: 208; height: 88
            center: panel.center; motion: panel.motion; selected: panel.current && panel.center.row===homeRow
            Accessible.name: panel.paired ? modelData.title : Ui.text(modelData.title)
            onPointed: if (panel.current) panel.center.row=homeRow
            onActivated: if (panel.current) { panel.center.row=homeRow; panel.center.activate(); }
            SymbolIcon { x: 15; anchors.verticalCenter: parent.verticalCenter; width: 38; height: 36
                glyph: modelData.glyph || "scene-home"; symbol: modelData.symbol || ""
                ink: parent.selected ? Qt.darker(modelData.tint || "#ffd067", 1.5) : modelData.tint || "#ffd067"
                visible: feedback.index !== parent.sceneIndex }
            SymbolIcon { x: 17; width: 34; height: 23; anchors.verticalCenter: parent.verticalCenter
                visible: feedback.index===parent.sceneIndex; profile: "scene"; symbol: "checkmark"
                ink: parent.selected ? "#222222" : "white" }
            UiText { x: 65; width: parent.width-x-9; height: parent.height; text: panel.paired ? modelData.title : Ui.text(modelData.title)
                font.pixelSize: 22; font.weight: Font.Medium; color: parent.selected ? "#242424" : "white"
                verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
        }
    }
}
