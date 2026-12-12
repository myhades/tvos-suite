import QtQuick 2.9
import "../../ui"

UiText {
    property real focusAmount: 0
    property color restingInk: "white"
    color: Qt.tint(restingInk, Qt.rgba(1,1,1,Math.min(1,focusAmount)))
    style: Text.Raised
    styleColor: Qt.rgba(0,0,0,.37*Math.min(1,focusAmount))
    font.pixelSize: 29
    font.weight: Font.Medium
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
}
