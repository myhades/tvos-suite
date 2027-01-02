import QtQuick 2.9
import QtQuick.Window 2.3
import "../ui"

FocusScope {
    id: pairing
    property bool lightAppearance: false
    property var challenge
    property var isBack
    property Item scene
    property Item returnFocus
    property Item previousFocus
    property bool ownsFocus: false
    signal cancelled()
    signal finished()
    visible: !!challenge || dialog.active
    enabled: visible

    onChallengeChanged: {
        if (challenge) {
            if (!ownsFocus) {
                var window = pairing.Window.window;
                previousFocus = window ? window.activeFocusItem : null;
                ownsFocus = true;
            }
            dialog.prepare(Ui.text("Pair Home Assistant"), Ui.text("Enter the code %1.", challenge.code),
                           Ui.text("Cancel"), "notice", null);
            dialog.present(false);
            forceActiveFocus();
        } else {
            dialog.notices = [];
            dialog.dismiss(false);
            Qt.callLater(restoreFocus);
        }
    }
    function restoreFocus() {
        if (!ownsFocus || challenge || dialog.active) return;
        var target = previousFocus;
        if (!target || target === pairing || !target.visible || !target.enabled)
            target = returnFocus;
        previousFocus = null;
        ownsFocus = false;
        focus = false;
        if (target && target.visible && target.enabled) target.forceActiveFocus();
        finished();
    }
    Keys.onPressed: {
        if (!event.isAutoRepeat && ((isBack && isBack(event.key)) || event.key === Qt.Key_Escape ||
            event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) cancelled();
        event.accepted = true;
    }
    ConfirmDialog {
        id: dialog
        anchors.fill: parent
        lightAppearance: pairing.lightAppearance
        sceneSource: pairing.scene
        onDismissed: if (pairing.challenge) pairing.cancelled()
        onActiveChanged: if (!active) Qt.callLater(pairing.restoreFocus)
    }
}

