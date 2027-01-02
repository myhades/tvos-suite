import QtQuick 2.9

// Session choices and the back stack never outlive this assistant.
QtObject {
    property string step: "welcome"
    property var history: []
    property int cursor: 0
    property int lesson: 0
    property bool tutorialAvailable: true
    // Preview has all features. The device supplies a snapshot before the first page.
    property var capabilities: ({})
    function supports(key) {
        if (capabilities.homeChooser && (key==="home" || key==="remote")) return false;
        return capabilities[key] !== false;
    }
    function nextManual(after, knownPairing) {
        if (after==="setup" && supports("home")) { visit("home"); return; }
        if (after==="setup" || after==="home") { visit(profileName ? "profileCreated" : "profileName"); return; }
        if (after==="profile" && supports("privacy")) { visit("privacy"); return; }
        if (after==="analytics") { visit("tmdb"); return; }
        if (after!=="tmdb") { visit("analytics"); return; }
        if (!supports("companion")) { visit("updates"); return; }
        paired=paired || knownPairing;
        visit(paired ? "paired" : "family");
    }
    property string profileName: ""
    property string profileImage: ""
    property bool useHome: false
    property bool privacy: false
    property string analytics: "off"
    property bool paired: false
    property bool automatic: false
    readonly property bool pairing: step==="pair" || step==="code" || step==="catalog"
    signal transitioning(string destination, bool backwards)
    signal returnToGreeting()
    signal pairingRequested()
    signal nameRequested()
    signal restoreRequested()
    signal cancelRequested()
    signal finishRequested()

    function reset(destination) {
        history=[];
        cursor=0;
        step=destination;
    }
    function visit(destination, backwards, selection, replace) {
        if (destination===step) return;
        if (!backwards && !replace) history=history.concat([{step:step, cursor:cursor}]);
        transitioning(destination, !!backwards);
        if (destination!=="done") cursor=selection || 0;
        step=destination;
    }
    function previous() {
        if (step==="setup") { returnToGreeting(); return; }
        if (!history.length) return;
        var last=history[history.length-1];
        history=history.slice(0,-1);
        visit(last.step,true,last.step==="profileName" ? 0 : last.cursor);
    }
    function pairingChangedTo(next) {
        if (!pairing || next===step) return;
        paired=next==="paired";
        if (paired && history.length && history[history.length-1].step==="family")
            history=history.slice(0,-1);
        visit(next,false,0,true);
    }
    function choices(language, region) {
        return {language:language, region:region, profileName:profileName, profileImage:profileImage,
                useHome:useHome && supports("home"),
                privacy:privacy, analytics:analytics, remote:supports("remote"), paired:paired, automatic:automatic};
    }
    function confirm(knownPairing) {
        var yes=cursor===0;
        switch (step) {
        case "setup":
            if (yes) nextManual("setup",false);
            else visit("backup");
            break;
        case "profileCreated": nextManual("profile",false); break;
        case "profileName":
            if (yes) nameRequested();
            else { profileName=""; profileImage=""; nextManual("profile",false); }
            break;
        case "tmdb": nextManual(step,knownPairing); break;
        case "backup": restoreRequested(); break;
        case "home": useHome=yes; nextManual(step,knownPairing); break;
        case "privacy": privacy=yes; nextManual(step,knownPairing); break;
        case "analytics": analytics=yes ? "limited" : "off"; nextManual(step,knownPairing); break;
        case "family": if (yes) pairingRequested(); else visit("updates"); break;
        case "pair":
        case "code":
        case "catalog": cancelRequested(); break;
        case "paired": visit("updates"); break;
        case "updates": automatic=yes; visit(useHome && supports("remote") && tutorialAvailable ? "remote" : "done"); break;
        case "remote":
            if (!yes || lesson===3) visit("done");
            else lesson++;
            break;
        case "done": finishRequested(); break;
        }
    }
}
