import QtQuick 2.9
import "../data/Store.js" as Store
import "../ui"

// One policy for the whole device. Only the continuation that asked for a
// passcode is resumed. There is no global "unlocked" window.
Loader {
    id: access
    property var host
    property bool enforced: false
    property var rules: ({})
    property var continuation
    property bool pending: false
    readonly property real depth: item ? item.progress : 0
    active: false
    source: "PasscodeView.qml"
    anchors.fill: parent
    z: 6000

    function load() {
        enforced = Store.get("accessEnabled", false)
        rules = Store.get("accessRules", {})
    }
    function blocked(key) {
        if (!enforced) return false
        if (key==="import") return !!(rules.profiles || rules.launcher || rules.reset)
        if (key==="uninstall") return !!(rules.deleteApps || rules.launcher || rules.reset)
        return rules[key]===true
    }
    function lockedApp(id) { return enforced && (rules.apps || []).indexOf(id) !== -1 }
    function update(value) {
        if (!Store.switchLayout({accessRules:value})) {
            host.reportFailure(Ui.text("Restrictions"), null)
            return
        }
        rules = value
        host.refreshSettings()
    }
    function toggle(key) {
        var next = Object.assign({},rules)
        next[key] = !next[key]
        update(next)
    }
    function toggleApp(id) {
        var list = rules.apps || []
        update(Object.assign({},rules,{apps: lockedApp(id) ? list.filter(function(a){return a!==id}) : list.concat([id])}))
    }
    function guardApp(id, action) {
        if (lockedApp(id)) prompt("verify",action)
        else action()
    }
    function guard(key, action) {
        if (blocked(key)) prompt("verify",action)
        else action()
    }
    function prompt(mode, action) {
        if (active || pending) return
        host.cancelTransitionPress()
        host.cancelHomeGesture()
        continuation = action
        active = true
        if (!item) {
            active=false; continuation=null
            host.reportFailure(Ui.text("Restrictions"),null)
            return
        }
        item.begin(mode)
        item.forceActiveFocus()
    }
    function cancel() {
        continuation=null
        if (item) item.close(false)
    }
    function submit(request) {
        if (pending) return
        pending=true
        var view = item
        function reply(result) {
            pending=false
            if (result && result.ok && request.mode!=="verify") {
                enforced=request.mode!=="off"
                Store.accessChanged(enforced)
                if (host.currentSettingsPage==="restrictions" || host.currentSettingsPage==="preferences") host.refreshSettings()
            }
            if (view && view===item) view.completed(result || {})
        }
        if (typeof previewHost !== "undefined") {
            function received(r) { previewHost.passcodeReply.disconnect(received); reply(r) }
            previewHost.passcodeReply.connect(received)
            previewHost.passcode(request)
        } else host.maintenanceRequest("restrictions",request,reply)
    }
    onLoaded: {
        item.host=host
        item.submitted.connect(submit)
        item.finished.connect(function(accepted) {
            var next=continuation
            continuation=null
            active=false
            host.restoreInputFocus()
            if (accepted && next) next()
        })
    }
}
