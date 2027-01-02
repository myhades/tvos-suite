import QtQuick 2.9
import "../ui"

Item {
    id: restore
    property var backend
    property var strings
    property Item backdrop
    property bool scanning
    property int cursor
    property bool paused
    signal selected(int index)
    signal failed()
    signal refocus()
    readonly property bool entering: secretInput.active
    property var backups: []
    property string selectedFile
    property bool checking: false
    property bool importing: false
    property bool wrongPassword: false
    property bool importReadable: false
    function scan() {
        if (!backend || paused || checking || entering || importing) return;
        var list=restore.backend.scan();
        if (JSON.stringify(list)===JSON.stringify(backups)) return;
        var previous=backups[cursor-1];
        backups=list;
        restore.selected(cursor===0 ? 0 : Math.min(list.length,Math.max(1,list.indexOf(previous)+1)));
    }
    Timer {
        interval:800; running:restore.scanning; repeat:true; triggeredOnStart:true
        onTriggered:restore.scan()
    }
    function checkPassword(value) {
        checking=true;
        restore.backend.verify(selectedFile,value);
    }
    function restoreError() {
        importEntrance.stop();
        importReadable=false;
        importing=false;
        importPage.opacity=0;
        secretInput.active=false;
        restore.refocus();
        failed();
    }
    function begin() {
        if (!backups[cursor-1] || checking || importing) return;
        selectedFile=backups[cursor-1];
        wrongPassword=false;
        checkPassword("");
    }
    Connections {
        target:restore.backend
        onVerified: {
            restore.checking=false;
            if (result==="password") {
                restore.wrongPassword=secretInput.active;
                if (secretInput.active) secretInput.item.begin("",256);
                else secretInput.active=true;
                return;
            }
            if (result!=="ready") { restore.restoreError(); return; }
            restore.importing=true;
            importEntrance.start();
        }
        onImported: if (!ok) restore.restoreError()
    }
    // Both adapters start work after the status has faded to black. On
    // success the new Home process replaces this UI without a second signal.
    SequentialAnimation {
        id:importEntrance
        NumberAnimation { target:importPage; property:"opacity"; to:1; duration:300; easing.type:Easing.InOutSine }
        ScriptAction { script:{ secretInput.active=false; restore.refocus(); } }
        PauseAnimation { duration:900 }
        ScriptAction { script:restore.importReadable=true }
        NumberAnimation { target:importPage; property:"opacity"; to:0; duration:300; easing.type:Easing.InOutSine }
        ScriptAction { script:restore.backend.apply() }
    }
    Loader {
        id:secretInput
        enabled:!restore.importing
        anchors.fill:parent
        active:false
        focus:active
        onLoaded:item.begin("",256)
        sourceComponent:TextInputOverlay {
            backgroundItem:restore.backdrop
            heading:restore.strings.password
            subtitle:restore.wrongPassword ? restore.strings.incorrect : ""
            password:true
            onAccepted:if (!restore.checking && !restore.importing) restore.checkPassword(value)
            onCancelled:if (!restore.checking && !restore.importing) {
                secretInput.active=false;
                restore.refocus();
            }
        }
    }
    // Keep the old setup screen covered until the new home process takes over.
    Rectangle { anchors.fill:parent; color:"black"; visible:restore.importReadable }
    Rectangle {
        id:importPage
        anchors.fill:parent; color:"black"; opacity:0; visible:opacity>0
        layer.enabled:opacity>0 && opacity<1
        UiText {
            anchors.centerIn:parent
            color:"white"; font:Style.tvHeadline
            text:restore.strings.importing
        }
    }
}
