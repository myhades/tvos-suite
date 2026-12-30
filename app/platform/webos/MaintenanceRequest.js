.pragma library

// Mutations require the foreground card to confirm the short-lived request via Luna.
function send(client, appId, call, action, data, done) {
    var path = '/ui/maintenance';
    data.action = action;
    if (action === 'info') { client.request(path, data, done); return; }
    client.request(path + '/prepare', {action:action}, function(reply) {
        if (!reply || !reply.token) { done(null); return; }
        data.token = reply.token;
        call('luna://com.webos.settingsservice/setSystemSettings', {
            app_id: appId, category: 'tvos-suite', settings: {powerRequest: 'maintenance:' + data.token}
        }, function(result) {
            if (result && result.returnValue) client.request(path, data, done);
            else done(null);
        });
    });
}
