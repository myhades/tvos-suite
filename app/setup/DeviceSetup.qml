import QtQuick 2.9
import WebOS.Global 1.0
import "../data/Store.js" as Store
import "../data/Catalog.js" as Catalog

FocusScope {
    id: boot
    property var luna
    property string appId
    property var initialState: ({})
    onInitialStateChanged: if (loaded) service.state=initialState
    property string language: Qt.locale().name
    property string country: "US"
    property Component decoder
    property bool minimum: false
    property bool loaded: false
    readonly property bool committing: !!wizard.item && (wizard.item.ending || wizard.item.importing)
    signal prepareHome()
    signal finished()
    function revealHome() { wizard.item.revealHome(); }
    function failed() { wizard.item.finishFailed(); }
    function initialize() {
        if (loaded) return;
        Store.open();
        service.state=initialState;
        if (initialState.capabilities && initialState.capabilities.homeChooser) {
            // Resolve during the white mark. Older services may not expose getInfo.
            luna.call("luna://org.webosbrew.homechooser.service/getInfo", {}, function(reply) {
                if (reply && reply.returnValue && typeof reply.isSelectedHome === "boolean")
                    boot.chooserSelected = reply.isSelectedHome;
            });
        }
        loaded=true;
        decoder=Qt.createComponent(Qt.resolvedUrl("SetupMovie.qml"));
        if (decoder.status===Component.Error) console.warn("Setup background unavailable", decoder.errorString());
        luna.call("luna://com.webos.settingsservice/getSystemSettings",{keys:["localeInfo"]},function(r) {
            var info=r && r.settings && r.settings.localeInfo;
            if (info && info.locales && info.locales.UI && !start) boot.language=info.locales.UI;
        });
        luna.call("luna://com.webos.settingsservice/getSystemSettings",
                  {category:"option",keys:["smartServiceCountryCode2","country"]},function(r) {
            if (r && r.settings && !start)
                boot.country=r.settings.smartServiceCountryCode2 || r.settings.country || boot.country;
        });
    }
    property var chooserSelected: undefined
    readonly property bool start: !!wizard.item && wizard.item.started
    // The white-mark notice is an interactive first frame too. No install
    // transaction may time out while the owner is reading it.
    readonly property bool interactive: warning.shown || (start && wizard.item.interactive)
    readonly property bool canStart: minimum && !!wizard.item
    onCanStartChanged: if (canStart && !start) {
        if (initialState.capabilities && initialState.capabilities.homeChooser) {
            var selected = chooserSelected;
            if (selected === undefined) {
                var saved = initialState.chooserHome;
                selected = typeof saved === "string" ? !!saved && saved === appId :
                           !luna.selectedHome || luna.selectedHome === appId;
            }
            warning.presentWarning(selected);
        } else wizard.item.started=true;
    }
    SetupController {
        id:service; appId:boot.appId; luna:boot.luna
        onCommitted:if (ok) boot.prepareHome(); else boot.failed()
    }
    readonly property bool showingVideo: !!wizard.item && wizard.item.videoReady
    Rectangle { anchors.fill:parent; color:"black"; visible:!boot.showingVideo }
    Loader {
        id:wizard; anchors.fill:parent; focus:true
        active:boot.loaded; asynchronous:true
        sourceComponent:SetupWizard {
            capabilities:boot.initialState.capabilities || ({})
            externalVideo:true
            deviceLanguage:boot.language
            deviceRegion:boot.country
            deviceBack:WebOS.Key_webOS_Back
            backend:service
            backupPath:Catalog.BACKUP_DIR
            moviePlayer:boot.decoder && boot.decoder.status===Component.Ready ? boot.decoder : null
            onPrepareHome:service.finish(choices)
            onFinished:boot.finished()
        }
        onLoaded:item.forceActiveFocus()
    }
    Item {
        id:mark
        anchors.fill:parent
        Rectangle { anchors.fill:parent; color:"black"; visible:!boot.start }
        SetupMark { opacity:!boot.start ? 1 : wizard.item.whiteOpacity }
    }
    HomeChooserNotice {
        id:warning; anchors.fill:parent; sceneSource:mark
        assistant:wizard.item
        onProceed: {
            wizard.item.forceActiveFocus();
            wizard.item.started=true;
        }
    }
}
