import QtQuick 2.9

// Only the currently focused label is magnified. Never sample text inputs
// or create another copy of the scene just to enlarge its contents.
Item {
    id: reader
    property string label
    property Item targetItem
    readonly property string placement: Accessibility.options.position || "Top"
    readonly property int points: Accessibility.options.points || 80
    readonly property int gap: 44
    function inlineY(h) {
        if (!targetItem) return 40;
        // A scroll or a scale on an ancestor changes the mapped bounds too.
        for (var item=targetItem; item && item!==parent; item=item.parent) {
            item.y; item.scale;
        }
        var top=targetItem.mapToItem(reader,0,0).y;
        var bottom=targetItem.mapToItem(reader,0,targetItem.height).y;
        var below=bottom+24;
        if (below+h<=height-32) return below;
        return Math.max(32,top-24-h);
    }
    Rectangle {
        id: bubble
        visible: !!reader.label
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width-128, textLine.implicitWidth+reader.gap*2)
        height: textLine.implicitHeight+40
        y: reader.placement==="Inline" ? reader.inlineY(height) :
           reader.placement==="Bottom" ? parent.height-height-40 : 40
        readonly property color fill: Accessibility.colors[Accessibility.options.background] || "black"
        color: Qt.rgba(fill.r,fill.g,fill.b,Accessibility.opaque ? 1 : (Accessibility.options.alpha || 85)/100)
        border.width: 3; border.color: Accessibility.colors[Accessibility.options.border] || "white"; radius: 25
        MarqueeMotion {
            id: scroll
            distance: textLine.travel
            initialDelay: 1000
            speed: reader.points * (({Slowest:.7, Slower:1, Faster:2, Fastest:2.6})[Accessibility.options.speed] || 1.5)
        }
        MarqueeText {
            id: textLine
            width: parent.width-reader.gap*2
            anchors.centerIn: parent
            text: reader.label; color: Accessibility.colors[Accessibility.options.foreground] || "white"
            font: Accessibility.hoverFace(Accessibility.options.family,reader.points)
            motion: scroll; highlighted: visible; gap: reader.points
        }
    }
}
