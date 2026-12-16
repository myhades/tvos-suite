import QtQuick 2.9

// Each expanded slider is a second focus stop immediately after its route.
QtObject {
    property var device
    property string route: ""
    property bool focused: false
    readonly property bool available: !!device && !!route && device.showSlider(route)
    onRouteChanged: focused=false
    onAvailableChanged: if (!available) focused=false

    function enter(fromBelow) {
        focused=fromBelow && available
    }
    function consume(key) {
        if (focused && (key===Qt.Key_Left || key===Qt.Key_Right)) {
            device.adjustSpeaker(route,key===Qt.Key_Right ? 2 : -2)
            return true
        }
        if (key===Qt.Key_Down && available && !focused) {
            focused=true
            return true
        }
        if (key===Qt.Key_Up && focused) {
            focused=false
            return true
        }
        return false
    }
}
