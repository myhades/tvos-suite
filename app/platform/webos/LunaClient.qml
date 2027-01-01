import QtQuick 2.9
import WebOSServices 1.0
import "../../data/Regions.js" as Regions

QtObject {
    id: client
    property string applicationId
    // Fetch the system locale while the card compiles. The shelf can select
    // the right language cache before it resolves the first poster.
    property string tvRegion: "US"
    property string tvLanguage: Qt.locale().name.replace('_', '-')
    property string tvTimeFormat: "HH12"
    Component.onCompleted: readTvLocale()
    property Timer localeRefresh: Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: client.readTvLocale()
    }
    function readTvLocale() {
        call('luna://com.webos.settingsservice/getSystemSettings',
             { category: 'option', keys: ['smartServiceCountryCode2', 'country'] }, function (r) {
            var value = r && r.settings;
            if (value) tvRegion = Regions.code(value.smartServiceCountryCode2) || Regions.code(value.country) || tvRegion;
        });
        call('luna://com.webos.settingsservice/getSystemSettings', { keys: ['localeInfo'] }, function (r) {
            var info = r && r.settings && r.settings.localeInfo;
            if (info && info.locales && info.locales.UI) tvLanguage = String(info.locales.UI).replace(/_/g, '-');
        });
        call('luna://com.webos.service.systemservice/getPreferences', { keys: ['timeFormat'] }, function (r) {
            if (r && (r.timeFormat === 'HH12' || r.timeFormat === 'HH24')) tvTimeFormat = r.timeFormat;
        });
    }

    signal enteredStandby()
    property Service powerWatch: Service {
        appId: client.applicationId
        Component.onCompleted: call("luna://com.webos.service.tvpower", "/power/getPowerState", '{"subscribe":true}')
        onResponse: {
            var reply;
            try { reply = JSON.parse(payload); } catch (e) { return; }
            if (reply.state === "Active Standby") client.enteredStandby();
        }
    }

    property string selectedHome: ""
    property Service homeSelection: Service {
        appId: client.applicationId
        Component.onCompleted: call("luna://com.webos.settingsservice", "/getSystemSettings",
                                    '{"category":"general","keys":["defaultApps"],"subscribe":true}')
        onResponse: {
            var reply;
            try { reply = JSON.parse(payload); } catch (e) { return; }
            if (reply.settings && reply.settings.defaultApps)
                client.selectedHome = reply.settings.defaultApps.home || "";
        }
    }

    property Service transport: Service {
        id: service
        appId: client.applicationId
        property var pending: ({})
        function finish(token, result) {
            var cb = pending[token];
            if (!cb) return;
            delete pending[token];
            cb(result);
        }
        onResponse: {
            var r = null;
            try { r = JSON.parse(payload); } catch (e) {}
            finish(token, r);
        }
        onError: finish(token, { returnValue: false, errorCode: errorCode, errorText: errorText })
    }

    function readRoutes(done) {
        function read(path, next) {
            var request=new XMLHttpRequest();
            request.onreadystatechange=function() {
                if (request.readyState===XMLHttpRequest.DONE) next(request.responseText || '');
            };
            request.open('GET','file:///proc/net/'+path); request.send();
        }
        read('route',function(v4) {
            read('ipv6_route',function(v6) { done({ipv4:v4,ipv6:v6}); });
        });
    }

    function call(uri, payload, done) {
        var m = /^(luna:\/\/[^\/]+)(\/.*)$/.exec(uri);
        if (!m) return;
        var token;
        try { token = service.call(m[1], m[2], JSON.stringify(payload || {})); }
        catch (e) {
            if (done) done({ returnValue: false, errorText: String(e) });
            return;
        }
        if (!token) {
            if (done) done({ returnValue: false, errorText: 'webOS service registration failed (token 0)' });
            return;
        }
        if (done) service.pending[token] = done;
    }
}
