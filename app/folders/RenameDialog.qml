import QtQuick 2.9
import "../ui"
import "../design/motion/Curves.js" as Curves
Item {
    id: dialog
    visible: false
    property var backKeys: []
    property Item launcher
    property Item backgroundItem
    property bool lightAppearance: false
    property string heading: ''
    property string subtitle: ''
    property bool password: false
    property bool numeric: false
    property var commit
    property bool departing: false
    signal closed()

    function edit(value, limit, callback, title, note, digitsOnly, secret) {
        fade.stop();
        keyboardClosed.stop();
        heading = title || '';
        subtitle = note || '';
        numeric = !!digitsOnly;
        password = !!secret;
        commit = callback;
        departing = false;
        editor.opacity = 0;
        visible = true;
        editor.item.begin(value, limit);
        fade.travel(0, 1, openFade, 0, 0);
    }
    function finish(save) {
        if (!visible || departing) return;
        departing = true;
        if (save) Qt.inputMethod.commit();
        var value = password ? editor.item.value : editor.item.value.trim();
        var callback = commit;
        commit = null;
        forceActiveFocus();
        Qt.inputMethod.hide();
        if (save && callback) callback(value);
        fade.travel(editor.opacity, 0, closeFade, 0, 0);
    }
    readonly property var openFade: Curves.fromPoints([[0,0],[30,.10],[94,.5],[257,.90],[335,1]])
    readonly property var closeFade: Curves.fromPoints([[0,0],[45,.10],[145,.5],[367,.90],[460,1]])
    FolderTransition {
        id: fade
        onValueChanged: editor.opacity = value
        onFinished: if (dialog.departing) {
            dialog.visible = false;
            dialog.departing = false;
            dialog.closed();
        }
    }
    Connections {
        target: Qt.inputMethod
        onVisibleChanged: if (!Qt.inputMethod.visible && dialog.visible && !dialog.departing && !dialog.launcher.inputSuspended) keyboardClosed.restart()
    }
    Timer {
        id: keyboardClosed
        interval: 0
        // Give the input method time to deliver its final composition.
        onTriggered: if (!dialog.launcher.inputSuspended && !Qt.inputMethod.visible) dialog.finish(!dialog.password)
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    Loader {
        id: editor
        anchors.fill: parent
        active: dialog.visible
        enabled: !dialog.departing
        layer.enabled: fade.running
        sourceComponent: TextInputOverlay {
            launcher: dialog.launcher
            lightAppearance: dialog.lightAppearance
            backgroundItem: dialog.backgroundItem
            heading: dialog.heading
            subtitle: dialog.subtitle
            backKeys: dialog.backKeys
            numeric: dialog.numeric
            password: dialog.password
            onAccepted: dialog.finish(true)
            onCancelled: dialog.finish(false)
        }
    }
}
