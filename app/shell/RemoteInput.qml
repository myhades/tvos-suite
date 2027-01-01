import QtQuick 2.9
import "../data/Store.js" as Store
import "../ui"

Item {
    id: remote
    visible: false
    signal changed()
    signal saveFailed()
    signal gesture(string button, string kind)
    property var remoteButtons: Store.get('remoteButtons',{}) || ({})
    readonly property var remoteActions: ['none','home','recents','center','quick','settings']
    function remoteButton(button) {
        var defaults=button==='home' ? {enabled:false,single:'home',long:'center',double:'recents'} :
                                       {enabled:false,single:'quick',long:'settings',double:'none'};
        var saved = remoteButtons[button] || {};
        return Object.assign(defaults, saved, {enabled: saved.enabled === true});
    }
    function configureButton(button,field,value) {
        var next=Object.assign({},remoteButtons), item=remoteButton(button);
        item[field]=value; next[button]=item;
        if (!Store.set('remoteButtons',next)) { saveFailed(); return; }
        remoteButtons=next; changed();
    }
    function remoteActionLabel(action) {
        return Ui.text(({none:'No Action',home:'Go to Home Screen',recents:'Open App Switcher',center:'Open Control Center',quick:'Open Quick Settings',settings:'Open System Settings'})[action]);
    }
    property bool homePressed: false
    property bool homeLong: false
    property bool homeSecond: false
    Timer { id: centerHold; interval: 550; onTriggered: { remote.homeLong=true; remote.gesture(remote.gestureButton,'long'); } }
    Timer { id: homeTap; interval: 260; onTriggered: remote.gesture(remote.gestureButton,'single') }
    property string gestureButton: "home"
    function homeDown(button) {
        button=button || "home";
        if (button!==gestureButton) { cancelHomeGesture(); gestureButton=button; }
        if (homePressed) return;
        homePressed=true; homeLong=false; homeSecond=homeTap.running;
        homeTap.stop(); centerHold.restart();
    }
    function homeUp() {
        if (!homePressed) return;
        homePressed=false; centerHold.stop();
        if (!homeLong) {
            if (homeSecond) gesture(gestureButton,'double');
            else homeTap.restart();
        }
        homeSecond=false; homeLong=false;
    }
    function cancelHomeGesture() {
        homeTap.stop(); centerHold.stop(); homePressed=false; homeSecond=false; homeLong=false;
    }
}
