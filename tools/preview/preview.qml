import QtQuick 2.9
import QtQuick.Window 2.3
import "../../app/setup/greeting/SetupMark.js" as Mark

// Keep the first frame free of Home, media and setup imports.
Window {
    id: win
    readonly property bool setupPreview: Qt.application.arguments.indexOf("--oobe") >= 0
    readonly property bool scripted: Qt.application.arguments.some(function(a) { return a.indexOf("--steps=") === 0; })
    readonly property bool desktop: setupPreview || typeof tvSnapshot !== "undefined"
    readonly property real windowedWidth: Math.min(2560 / Screen.devicePixelRatio, Screen.desktopAvailableWidth - 32,
                                                   (Screen.desktopAvailableHeight - 72) * 16 / 9)
    width: desktop ? windowedWidth : 960
    height: width * 9 / 16
    visible: true
    color: "black"
    title: content.item ? content.item.title : "tvOS Suite · Setup"
    readonly property var home: content.item ? content.item.home : null
    // Keep pointer events out of Home, Setup and all modal overlays.
    MouseArea {
        anchors.fill: parent
        z: 1000
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        preventStealing: true
        onWheel: wheel.accepted = true
    }
    readonly property var setup: content.item ? content.item.setup : null
    readonly property string setupStep: setup ? setup.currentStep : ""
    signal prepareRequested()
    property bool prepared: !setupPreview
    property string phase: !setupPreview ? "playing" :
                           Qt.application.arguments.indexOf("--after-reset") >= 0 ? "black" : "white"
    Timer { id: resetDelay; interval: Mark.restartBlackMs; onTriggered: win.phase = "white" }
    property bool minimumElapsed: false
    property string openingLanguage: ""
    readonly property bool canStart: minimumElapsed && !!setup
    onCanStartChanged: if (canStart && phase === "loading") {
        if (openingLanguage && setup.openingGreeting) setup.openingGreeting.preferred = openingLanguage;
        if (setup.capabilities.homeChooser) chooser.active = true;
        else playGreeting();
    }
    function playGreeting() {
        setup.forceActiveFocus();
        phase = "playing";
        setup.started = true;
    }

    // Count from presentation, not process creation. The decoder and
    // snapshot are only requested after the first white frame is visible.
    Connections {
        target: win.setupPreview ? win : null
        function onFrameSwapped() {
            if (win.phase === "black" && !resetDelay.running) resetDelay.start();
            if (win.phase === "white" && (mark.status === Image.Ready || mark.status === Image.Error)) {
                win.phase = "loading";
                minimum.interval = Mark.whiteMinimumMs();
                minimum.start();
                if (!win.prepared) win.prepareRequested();
            }
        }
    }
    Timer { id: minimum; onTriggered: win.minimumElapsed = true }
    Loader {
        id: content
        anchors.fill: parent
        focus: true
        asynchronous: win.setupPreview
        active: win.prepared && (win.phase === "loading" || win.phase === "playing")
        source: "PreviewContent.qml"
        onStatusChanged: if (status === Loader.Error) Qt.exit(1)
    }
    // Same silhouette, padding and optical centre used to bake the glass mark.
    Item {
        id: whiteMark
        anchors.centerIn: parent
        width: 1920; height: 1080
        scale: Math.min(win.width / width, win.height / height)
        visible: win.setupPreview && win.phase !== "black" && opacity > 0
        opacity: !win.setupPreview ? 0 : win.phase !== "playing" ? 1 :
                 win.setup ? win.setup.whiteOpacity : 0
        Rectangle { anchors.fill: parent; color: "black"; visible: win.phase === "loading" && chooser.active }
        Image {
            id: mark
            source: win.setupPreview ? "../../assets/ui/settings-device-mark.png" : ""
            x: Mark.textureX - width / 2
            y: Mark.centerY - height / 2
            width: Mark.fieldWidth * Mark.scale * sourceSize.width / (sourceSize.width + 2 * Mark.padding)
            height: Mark.fieldHeight * Mark.scale * sourceSize.height / (sourceSize.height + 2 * Mark.padding)
            mipmap: true
        }
    }
    Loader {
        id: chooser
        active: false
        anchors.centerIn: parent
        width: 1920; height: 1080; scale: whiteMark.scale
        source: "../../app/setup/HomeChooserNotice.qml"
        onLoaded: {
            item.sceneSource = whiteMark;
            item.assistant = win.setup;
            item.presentWarning(win.setup.chooserSelected);
        }
        onStatusChanged: if (status === Loader.Error) win.playGreeting()
        Connections {
            target: chooser.item
            function onProceed() {
                win.playGreeting();
                chooser.active = false;
            }
        }
    }
    function restartSetup(nextLanguage) {
        if (!setupPreview || phase !== "playing" || (setup && (setup.checking || setup.importing || setup.ending))) return;
        if (nextLanguage && setup && setup.openingGreeting) {
            // Step through the opening languages independently of the timed wipes.
            // Keep the simulated device language and the setup choices untouched.
            var order = setup.languages;
            var greeting = setup.openingGreeting;
            openingLanguage = order[(order.indexOf(greeting.preferred) + 1) % order.length];
            if (setupStep === "welcome" && !setup.moving && greeting.visible) {
                greeting.preferred = openingLanguage;
                greeting.replay();
                return;
            }
        } else {
            openingLanguage = "";
        }
        minimumElapsed = false;
        phase = "white";
    }
    Shortcut { sequence: "F1"; enabled: win.setupPreview; autoRepeat: false; onActivated: win.restartSetup(false) }
    Shortcut { sequence: "Ctrl+F1"; enabled: win.setupPreview && !!win.setup; autoRepeat: false; onActivated: win.restartSetup(true) }
    Shortcut { sequence: "F11"; onActivated: win.visibility === Window.FullScreen ? win.showNormal() : win.showFullScreen() }
    Component.onCompleted: {
        if (desktop && !setupPreview && !scripted && Qt.application.arguments.indexOf("--windowed") < 0)
            showFullScreen();
    }
}
