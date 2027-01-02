import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
import "."
Item {
    id: editor
    AppearanceFade { id: appearance; light: editor.lightAppearance; showing: editor.visible }
    property Item launcher
    readonly property bool suspended: !!launcher && launcher.inputSuspended
    onSuspendedChanged: {
        if (!enabled || !visible) return;
        if (suspended) {
            showKeyboard.stop();
            Qt.inputMethod.hide();
        } else {
            resumeInput();
        }
    }
    function resumeInput() {
        if (suspended) return;
        field.forceActiveFocus();
        showKeyboard.restart();
    }
    property Item backgroundItem
    property bool drawBackdrop:true
    property real headingY:150
    property bool lightAppearance: false
    property var backKeys: []
    property string heading: ''
    property string subtitle: ''
    property bool password: false
    property bool numeric: false
    property bool requireName: false
    readonly property alias value: field.text
    signal accepted()
    signal cancelled()
    function back() {
        if (password || requireName) cancelled(); else accepted();
    }

    function begin(label, limit) {
        field.maximumLength = limit;
        field.text = label;
        field.cursorPosition = field.length;
        resumeInput();
    }
    Timer { id: showKeyboard; interval: 0; onTriggered: if (field.activeFocus) Qt.inputMethod.show() }
    Rectangle {
        anchors.fill: parent; visible: editor.drawBackdrop && Accessibility.opaque
        color: Style.opaqueBackdrop(appearance.value)
    }
    MaterialBlur {
        anchors.fill: parent; visible: editor.drawBackdrop && !Accessibility.opaque
        scene: visible ? editor.backgroundItem : null
        material: Styles.darkEditor
        lift: appearance.between(Styles.darkEditor.lift, Styles.lightEditor.lift)
    }
    MouseArea {
        anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: if (mouse.button === Qt.RightButton) editor.back()
    }
    Column {
        id: caption
        visible: !!editor.heading
        y: editor.headingY; width: 1160; spacing: 12
        anchors.horizontalCenter: parent.horizontalCenter
        UiText {
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: editor.heading; color: editor.lightAppearance ? '#222222' : '#f1f2f5'
            font: Style.face(50, Font.DemiBold)
        }
        UiText {
            width: parent.width; visible: !!text
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: editor.subtitle; color: editor.lightAppearance ? '#474748' : '#c2c5cc'
            font: Style.face(30, Font.Medium)
        }
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: caption.visible ? Math.max(parent.height * 0.30, caption.y + caption.height + 92) : parent.height * 0.30
        width: caption.visible ? 880 : 690; height: 78; radius: height / 2
        color: appearance.colorAt(Styles.editorFill.dark, Styles.editorFill.light)
        UiTextInput {
            id: field
            anchors.fill: parent; anchors.leftMargin: 30; anchors.rightMargin: 30
            verticalAlignment: TextInput.AlignVCenter; horizontalAlignment: TextInput.AlignLeft
            color: editor.lightAppearance ? '#333333' : Qt.rgba(1, 1, 1, 0.62); selectionColor: '#697788'; selectedTextColor: 'white'
            font: Style.face(49, Font.Medium); clip: true
            selectByMouse: true; activeFocusOnPress: true
            Accessible.name: editor.heading
            Accessible.description: editor.subtitle
            echoMode: editor.password ? TextInput.Password : TextInput.Normal
            inputMethodHints: editor.password ? (Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText) : editor.numeric ? Qt.ImhDigitsOnly : Qt.ImhNone
            validator: editor.numeric ? digits : null
            RegExpValidator { id: digits; regExp: /[0-9]*/ }
            EnterKey.type: Qt.EnterKeyDone
            onAccepted: if (!inputMethodComposing && (!editor.requireName || text.trim())) editor.accepted()
            Keys.onPressed: {
                if (editor.launcher && editor.launcher.previewAdapter && editor.launcher.previewAdapter.editorKey(event)) {
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back || editor.backKeys.indexOf(event.key) >= 0) {
                    editor.back(); event.accepted = true;
                } else if (event.key === Qt.Key_Select && !inputMethodComposing) {
                    Qt.inputMethod.show(); event.accepted = true;
                } else event.accepted = false;
            }
        }
    }
}
