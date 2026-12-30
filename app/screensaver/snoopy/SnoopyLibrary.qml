import QtQuick 2.9

Item {
    id: library
    visible: false
    property string endpoint: "http://127.0.0.1:17463"
    property bool available: false
    property var packages: ({})
    property var percentages: ({})
    readonly property bool installed: packageInfo("base").ready && !packageInfo("base").deleting
    property bool pending: false
    property int lastEvent: -1
    property string packageLayout: ""
    signal libraryChanged()
    signal stillReady(string key, string image)
    function requestStill(key, aerial, environment) {
        var file = aerial ? decodeURIComponent(aerial.split("/").pop()) : "";
        request("/still", {key:key, aerial:file, environment:JSON.parse(environment)}, function(result) {
            if (result && result.image) library.stillReady(key,result.image);
        });
    }
    signal failed(string key, string message)
    signal removalFinished(string key, string error)

    function packageInfo(key) {
        return packages[key] || {ready:false, busy:false, deleting:false, sizeMB:0, usedMB:0};
    }
    function request(path, body, callback) {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            var response = null;
            try { response = JSON.parse(xhr.responseText); } catch (_) {}
            if (callback) callback(response);
        };
        xhr.open(body ? "POST" : "GET", endpoint + path);
        if (body) {
            xhr.setRequestHeader("Content-Type", "application/json");
            xhr.setRequestHeader("X-Suite-Saver", "1");
        }
        xhr.send(body ? JSON.stringify(body) : "");
    }
    function refresh() {
        if (pending) return;
        pending = true;
        request("/status?after=" + Math.max(0,lastEvent), null, function(state) {
            pending = false;
            available = !!state && !!state.packages;
            if (!available) {
                if (lastEvent >= 0) {
                    lastEvent = -1;
                    packages = {};
                    packageLayout = "";
                    percentages = {};
                    libraryChanged();
                }
                return;
            }
            var layout = Object.keys(state.packages).map(function(key) {
                var pack = state.packages[key];
                return [key, pack.ready, pack.busy, pack.deleting, pack.sizeMB,
                        pack.busy ? 0 : pack.usedMB].join(":");
            }).join(",");
            packages = state.packages;
            percentages = state.percentages;
            if (layout !== packageLayout) {
                packageLayout = layout;
                libraryChanged();
            }
            if (lastEvent >= 0) state.events.forEach(function(event) {
                if (event.kind === "failed") failed(event.key, event.error);
                else removalFinished(event.key, event.error);
            });
            lastEvent = state.event;
        });
    }
    function command(action,key) {
        request("/package", {action:action, key:key}, function(result) {
            if (!result || result.error) {
                if (action === "delete") removalFinished(key, "Try again later.");
                else failed(key, "Check the network connection and available storage, then try again.");
            }
            refresh();
        });
    }
    function startPackage(key) { command("download",key); }
    function cancelPackage(key) { command("cancel",key); }
    function deletePackage(key) { command("delete",key); }
    Component.onCompleted: refresh()
    Timer {
        interval: Object.keys(library.percentages).length ? 400 : 1800
        repeat: true
        running: true
        onTriggered: library.refresh()
    }
}
