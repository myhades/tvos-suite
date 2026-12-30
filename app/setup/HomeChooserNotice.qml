import QtQuick 2.9
import "../ui"
import "../data/Store.js" as Store

ConfirmDialog {
    id: notice
    property Item assistant
    property int pressedKey: 0
    property bool continuing: false
    signal proceed()
    noticeRole: "destructive"

    function presentWarning(selected) {
        var copy = assistant.strings.chooser;
        var body = copy[1].replace("Home Chooser", "Home\u00a0Chooser");
        continuing = selected;
        if (selected) {
            prepare(copy[0], body, copy[2], "notice", null);
            present(false);
        } else {
            presentActions(copy[0], body, [
                {label:copy[2], role:notice.noticeRole, act:function() { notice.continuing = true; }}
            ], {dismissLabel:Ui.text("OK"), dismissRole:"normal"});
        }
        forceActiveFocus();
    }
    // Keep the white mark in place through the entire dismissal.
    onActiveChanged: if (!active) {
        if (continuing) {
            Store.set("homeChooserSeen", true);
            proceed();
        } else Qt.quit();
    }

    Binding {
        target: notice.assistant
        property: "startupChoice"
        value: notice.shown ? notice.choice : -1
    }
    function isBack(key) {
        return key === assistant.deviceBack || key === Qt.Key_Escape ||
               key === Qt.Key_Back || key === Qt.Key_Backspace;
    }
    Keys.onPressed: {
        event.accepted = true;
        if (!shown || pressedKey || event.isAutoRepeat) return;
        if (assistant.isConfirm(event.key) || isBack(event.key)) pressedKey = event.key;
        else navigate(event.key);
    }
    Keys.onReleased: {
        event.accepted = true;
        if (!event.isAutoRepeat && pressedKey === event.key) {
            pressedKey = 0;
            if (shown) dismiss(assistant.isConfirm(event.key));
        }
    }
}
