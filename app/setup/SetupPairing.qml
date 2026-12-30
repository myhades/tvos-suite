import QtQuick 2.9
import "../shell"

Item {
    id: link
    property var backend
    property bool pairing
    property bool preparing
    signal ready()
    signal failed()
    property bool suspended
    property string deviceAddress
    readonly property alias settings: receiver.settings
    readonly property string code: receiver.pairing ? receiver.pairing.code : ""
    signal progress(string step)

    Connections {
        target:link.backend
        onListening: {
            if (!link.preparing) return;
            link.preparing=false;
            if (!address || !host) {
                link.failed();
                return;
            }
            link.deviceAddress=host;
            link.ready();
            receiver.address=address;
        }
    }
    CompanionClient {
        id:receiver
        onSettingsChanged:Qt.callLater(link.sync)
        onPairingChanged:Qt.callLater(link.sync)
    }
    onSuspendedChanged: if (!suspended) Qt.callLater(sync)
    function begin() {
        if (preparing) return;
        preparing=true;
        receiver.settings=null;
        backend.prepare_receiver();
    }
    onPairingChanged: if (!pairing) {
        receiver.updateGeneration++;
        receiver.address="";
    }
    function sync() {
        if (!pairing || suspended || !receiver.settings) return;
        progress(receiver.pairing ? "code" : receiver.settings.awaitingCatalog ? "catalog" :
                 receiver.settings.paired ? "paired" : "pair");
    }
    function cancelCode() { receiver.cancel(); }
    function stop() {
        cancelCode();
        backend.cancel_pairing();
    }
}
