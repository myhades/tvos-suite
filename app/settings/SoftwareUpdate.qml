import QtQuick 2.9
import "../ui"

// The package is verified and staged by the worker. A foreground card never
// installs it merely because a download finished or Settings was dismissed.
QtObject {
    id: update
    property var pages
    readonly property var host: pages.host
    readonly property var dialog: pages.dialog
    property var ready: null
    property string offered: ""
    property var transfer: null
    property bool cancelling: false
    property bool confirmCancel: false
    property bool enabling: false
    property int demoProgress: 0
    readonly property bool downloading: !!transfer || pages.job === "update"
    readonly property int progress: pages.demo ? demoProgress : transfer ? transfer.progress : 0
    readonly property bool pendingOffer: !!ready && offered !== ready.build
    function receive(state) {
        if (pages.demo || pages.resetting) return;
        if (state && state.queued) {
            finish(state);
            return;
        }
        if (ready) { ready = null; offered = ""; }
        var refresh = !!transfer !== !!state || (state && state.progress >= 100);
        if (state && state.token) {
            if (pages.job === "update" && pages.transfer && pages.transfer.token &&
                state.token !== pages.transfer.token) return;
            transfer = state;
            pages.automatic = state.automatic;
            if (cancelling) cancelTransfer();
        } else {
            transfer = null;
            cancelling = false;
        }
        if (!state && confirmCancel) dialog.dismiss(false);
        if (refresh && host.currentSettingsPage === "updates") pages.refresh();
    }
    function finish(state) {
        if (confirmCancel) dialog.dismiss(false);
        transfer = null;
        cancelling = false;
        pages.automatic = !!state.automatic;
        ready = state;
        if (host.currentSettingsPage === "updates") pages.refresh();
    }
    function start() {
        if (pages.job || downloading) return;
        offered = "";
        demoProgress = 0;
        pages.run("update");
    }
    function confirmCancellation() {
        if (!downloading || progress >= 100 || cancelling) return;
        confirmCancel = true;
        dialog.presentActions(Ui.text("tvOS Suite Update"),
            Ui.text("Are you sure you want to cancel this update? If you cancel now, you can check for an update later."),
            [{label:Ui.text("Cancel Update"), role:"destructive", act:cancelTransfer}],
            {dismissLabel:Ui.text("Continue"), dismissRole:"normal"});
    }
    property Connections dismissal: Connections {
        target: update.dialog
        function onDismissed() { update.confirmCancel = false; }
    }
    function cancelTransfer() {
        if (pages.demo) { pages.run(""); return; }
        if (!transfer) { cancelling = true; return; }
        if (transfer.progress >= 100) return;
        cancelling = false;
        var token = transfer.token;
        host.maintenanceRequest("cancel-transfer", {transferToken:token}, function(reply) {
            if ((!reply || reply.error) && transfer && transfer.token === token && transfer.progress < 100)
                dialog.alert(Ui.text("Unable to Complete Request"), Ui.text("Try again later."));
        });
    }
    function showReady() {
        if (!ready || dialog.active || pages.job) return;
        var release = pages.releaseLabel(ready.version, ready.build, ready.prerelease);
        var body = Ui.text("The update to %1 has finished downloading. Do you want to update tvOS Suite now?", release);
        var buttons = [];
        if (!pages.automatic) {
            body += "\n\n" + Ui.text("To update now and automatically install future updates, select Update Automatically. tvOS Suite will restart automatically to finish installing the update. This may take some time.");
            buttons.push({label:Ui.text("Update Automatically"), role:"normal", act:function(){install(true);}});
        }
        buttons.push({label:Ui.text("Update Now"), role:"normal", act:function(){install(false);}});
        offered = ready.build;
        dialog.presentActions(Ui.text("tvOS Suite Update"), body, buttons,
                              {dismissLabel:Ui.text("Update Later"), dismissRole:"normal", keepHomeStatus:true, focusFirst:true});
    }
    function install(enable) {
        if (!ready || pages.job) return;
        enabling = enable;
        pages.beginOperation("install-update");
    }
    function row() {
        var loading = downloading;
        return {label:Ui.text("Update Software"), busy:loading || pages.job === "check",
            readOnly: loading ? progress >= 100 || cancelling : !!pages.job,
            updateProgress: loading ? update : null,
            note:loading ? "" : pages.versionNote(),
            act:function() {
                if (downloading) confirmCancellation();
                else if (ready) showReady();
                else pages.run("check");
            }};
    }
    function caption() {
        if (progress >= 100) return Ui.text("Preparing…");
        var seconds = pages.demo ? Math.ceil((100-progress)*0.10) : transfer && transfer.eta;
        var eta = seconds == null ? Ui.text("Estimating time remaining…") :
            seconds < 60 ? Ui.text("Less than a minute remaining") :
            seconds < 90 ? Ui.text("About 1 minute remaining") :
            Ui.text("About %1 minutes remaining", Math.round(seconds/60));
        return Ui.text("%1: %2", Ui.text("Downloading"), eta);
    }
}
