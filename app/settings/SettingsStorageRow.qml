import QtQuick 2.9
import "../ui"
import "../design/materials"

Item {
    id: storage
    property var theme
    property var info
    property real outset
    property real focusFill
    readonly property color ink: theme ? theme.labelColor : 'white'

    Rectangle {
        anchors.fill: parent; radius: height / 2; antialiasing: true
        color: storage.theme.rowColor
    }
    UiText {
        x: 31; width: Math.max(0, occupied.x - x - 28)
        anchors.verticalCenter: parent.verticalCenter
        text: storage.info ? storage.info.label : ''
        elide: Text.ElideRight
        font.pixelSize: 38; font.weight: Font.Medium
        font.letterSpacing: storage.theme.labelSpacing(text)
        color: storage.ink
    }
    UiText {
        id: occupied
        anchors.right: action.left; anchors.rightMargin: 40
        anchors.verticalCenter: parent.verticalCenter
        text: storage.info ? storage.info.value : ''
        color: storage.theme.secondaryColor
        font.pixelSize: 38
    }
    Item {
        id: action
        width: 66; height: 66
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        Shadow {
            shapeW: action.width + 2 * storage.outset; shapeH: shapeW
            radius: shapeW / 2; blur: 48; dy: 14; strength: .30
            x: -storage.outset - blur; y: -storage.outset - blur + dy
            opacity: storage.focusFill; visible: opacity > 0
        }
        Rectangle {
            anchors.fill: parent; anchors.margins: -storage.outset
            radius: height / 2; antialiasing: true
            color: Qt.tint(Qt.tint(storage.theme.rowColor, storage.theme.light ? '#60ffffff' : '#28ffffff'),
                           Qt.rgba(1,1,1,storage.focusFill))
        }
        SymbolIcon {
            anchors.centerIn: parent
            width: 36; height: 41; symbol: "trash"
            ink: Qt.tint(storage.theme.light ? "#666666" : "white", Qt.rgba(.56,.56,.56,storage.focusFill))
        }
    }
}
