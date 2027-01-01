import QtQuick 2.9
import "../ui"
import "../data/Messages.js" as Messages
import "SetupPages.js" as Pages

// Loaded only when the on-device setup service isn't ready. The current
// card stays on screen as the installer brings up the local services.
FocusScope {
    id: screen
    property bool failed: false
    signal retry()
    signal aborted()
    function fail() {
        if (failed) return;
        failed=true;
        aborted();
        forceActiveFocus();
    }
    Loader {
        id: worker
        source:"../platform/webos/Initialize.qml"
        onLoaded:{
            item.failed.connect(screen.fail);
            item.start();
        }
        onStatusChanged:if (status===Loader.Error) screen.fail()
    }
    // A failed worker may finish while the native component is loading.
    // Keep retry focus on the error screen in either case.
    onVisibleChanged:if (visible && failed) forceActiveFocus()
    SetupMark {
        visible:!screen.failed
    }
    UiText {
        visible:screen.failed
        anchors.centerIn:parent
        color:"white"; font: Style.face(36, Font.Normal)
        horizontalAlignment:Text.AlignHCenter
        text:Pages.pages(Messages.resolve("auto",Qt.locale().name)).finishError.join("\n")
    }
    Keys.onReleased:{
        if (failed && !event.isAutoRepeat && (event.key===Qt.Key_Return || event.key===Qt.Key_Enter || event.key===Qt.Key_Select)) {
            event.accepted=true;
            screen.retry();
        }
    }
}
