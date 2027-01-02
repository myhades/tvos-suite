import QtQuick 2.9
import "../shell"
import "../data/Catalog.js" as Catalog
import "../platform/webos/MaintenanceRequest.js" as Maintenance
import "../data/Store.js" as Store

// The webOS receiver is already running. Pairing never owns its lifetime.
Item {
    id: service
    property var luna
    property string appId
    property var state: ({})
    property bool reading: false
    property var archive: null
    signal listening(string address, string host)
    signal verified(string result)
    signal imported(bool ok)
    signal committed(bool ok)
    CompanionClient { id: client; address:Catalog.LOCAL_API; polling:false }
    function call(uri,data,done) { luna.call(uri,data,done); }
    function request(action,data,done) {
        Maintenance.send(client,appId,call,action,data,done);
    }
    signal shared(bool enabled, var details)
    function share(enabled, renew) {
        client.request("/ui/setup/sharing",{enabled:enabled,renew:renew},function(reply) {
            service.shared(enabled,reply || {});
        });
    }
    function scan() {
        if (!reading) {
            reading=true;
            client.request("/ui/setup",null,function(reply) {
                reading=false;
                if (reply) service.state=reply;
            });
        }
        return state.backups || [];
    }
    function is_paired() { return !!state.paired; }
    function prepare_receiver() {
        if (is_paired()) { listening(client.address, ""); return; }
        client.request("/ui/setup/address",{},function(reply) {
            var host=reply && reply.host || "";
            service.listening(host ? client.address : "",host);
        });
    }
    function cancel_pairing() {
        client.request("/ui/setup/cancel",{},function() {});
    }
    function verify(file,password) {
        archive=null;
        request("setup-verify",{file:file,password:password},function(reply) {
            var result=reply && reply.verification || "invalid";
            if (result==="ready") archive={file:file,password:password,finishSetup:true};
            service.verified(result);
        });
    }
    function apply() {
        // A successful import replaces the webOS process. Only failure is
        // delivered to the old UI. Do not claim success before the handoff.
        var data=archive;
        archive=null;
        if (!data) { service.imported(false); return; }
        request("import",data,function(reply) {
            if (!reply || !reply.imported) service.imported(false);
        });
    }
    function finish(choices) {
        request("setup-finish",choices,function(reply) {
            if (reply && reply.unavailable) console.warn("Unavailable setup options:",reply.unavailable.join(", "));
            if (reply && reply.complete) Store.reloadSetup();
            service.committed(!!reply && !!reply.complete);
        });
    }
}
