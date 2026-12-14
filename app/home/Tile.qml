import QtQuick 2.9
import "../design/materials"
import "../ui"
import "../design/focus"
import "../design/focus/FocusMotion.js" as FocusMotion
// Focus lifts and enlarges the tile. A grabbed tile also wiggles while editing.
Item {
    id: tile
    width: 250
    height: 150

    property var app: ({})
    property bool focused: false
    property bool inGrid: false
    property real labelWidth: width + 120
    property bool suppressLabel: false
    property bool menuSelected: false
    property bool holding: false
    property bool pressed: false
    property bool editing: false
    property bool departing: false
    property bool appearOnInsert: false
    property real departure: departing ? 1 : 0
    property real arrival: 1
    property real transitionOpacity: 1
    opacity: transitionOpacity * arrival * (1 - departure)
    Behavior on departure { NumberAnimation { duration: FocusMotion.tileExitMs; easing.type: Easing.OutQuad } }
    NumberAnimation { id: appear; target: tile; property: "arrival"; from: 0; to: 1; duration: 210; easing.type: Easing.OutQuad }
    readonly property alias transitionArtwork: art
    property Component folderContent
    readonly property bool artReady: !!app.id && (app.folder ? !!folderView && folderView.previewReady : artwork.ready)
    readonly property Item folderView: folderLoader.item

    readonly property real lift: inGrid ? -4 : 0
    readonly property real focusLift: liftTransform.y
    // A built-in tile drawn with an SF Symbol (Settings' gear) when SF Pro is installed, instead of its picture.
    z: focused ? 2 : 0

    // Focus: scale + lift (around the centre).
    transform: [
        Scale { origin.x: tile.width / 2; origin.y: tile.height / 2; xScale: 1 + 0.09 * tile.departure; yScale: xScale },
        Translate {
            x: tile.wiggling ? -0.81 * Math.cos(tile.phase) + 0.40 * Math.cos(2 * tile.phase) : 0
            y: tile.wiggling ? -0.39 * Math.sin(tile.phase) - 0.43 * Math.cos(tile.phase) - 0.80 * Math.cos(2 * tile.phase) : 0
        },
        Translate { id: liftTransform; y: tile.focused ? tile.lift : 0; Behavior on y { NumberAnimation { duration: 250 } } }
    ]
    // One owner for scale. Retarget from the value currently on screen, including mid-flight reversals.
    readonly property bool compressing: holding && (!app.folder || (folderView && folderView.heldOnHome))
    readonly property string pose: menuSelected ? "menu" : compressing ? "held" : pressed ? "pressed" : focused ? "focus" : "rest"
    readonly property real focusScale: 1.224
    function poseScale() {
        switch (pose) {
        case "menu": return 1.188;
        case "held": return 1.109;
        case "pressed": return 1.09;
        case "focus": return focusScale;
        default: return 1;
        }
    }
    property bool poseReady: false
    Component.onCompleted: {
        scale = poseScale(); poseReady = true;
        if (appearOnInsert) { arrival = 0; appear.start(); }
    }
    onPoseChanged: {
        if (!poseReady) return;
        if (pose === "held") heldLight = scaleLight;
        resize.stop();
        focusMotion.stop();
        if (pose === "focus" || pose === "rest") {
            focusMotion.startScale = scale;
            focusMotion.startedAt = Date.now();
            if (scale !== poseScale()) focusMotion.start();
            return;
        }
        resize.from = scale;
        resize.to = poseScale();
        resize.easing.type = Easing.Bezier;
        switch (pose) {
        case "held":
            resize.duration = 305;
            resize.easing.bezierCurve = [0.20, 0.48, 0.30, 1, 1, 1];
            break;
        case "menu":
            resize.duration = 235;
            resize.easing.bezierCurve = [0.14, 0.70, 0.30, 1.32, 1, 1];
            break;
        case "pressed":
            resize.duration = 100;
            resize.easing.type = Easing.OutQuad;
            break;
        }
        resize.start();
    }
    NumberAnimation { id: resize; target: tile; property: "scale" }
    Timer {
        id: focusMotion
        property double startedAt: 0
        property real startScale: 1
        // Sample elapsed time on animation ticks. Missed swaps must not stretch the spring.
        interval: 1; repeat: true
        onTriggered: {
            var elapsed = Date.now() - startedAt;
            var progress = elapsed < 0 ? 1 : FocusMotion.tileProgress(tile.pose === "focus", elapsed);
            tile.scale = startScale + (tile.poseScale() - startScale) * progress;
            if (progress === 1) stop();
        }
    }

    // Centre travel and roll have different phases. The second harmonic bends the return path.
    readonly property bool wiggling: editing && focused
    property real phase: 0
    rotation: wiggling ? 1.31 * Math.sin(phase) - 0.14 * Math.sin(3 * phase) : 0
    onWigglingChanged: {
        phase = 0;
        wobble.started = Date.now();
    }
    Timer {
        id: wobble
        property double started: 0
        running: tile.wiggling; interval: 1; repeat: true
        onTriggered: tile.phase = Math.max(0, Date.now() - started) % 325 * (2 * Math.PI / 325)
    }
    // Both shadows are carried by the scaling tile. Begin lighting on the first focus frame.
    readonly property real scaleLight: Math.min(1, Math.max(0, (scale - 1) / (focusScale - 1)))
    property real heldLight: 1
    readonly property real focusLight: menuSelected || suppressLabel ? 0 : holding ? heldLight : scaleLight

    // Use the icon's average colour for the outer halo.
    ShaderEffectSource {
        id: glowSrc
        sourceItem: tile.focused || glow.opacity > 0 ? art : null
        textureSize: Qt.size(4, 4)
        smooth: true
        // Hold the thumbnail's last halo colour while the folder is in the overlay.
        live: !tile.folderView || !tile.folderView.blocking
        hideSource: false
        visible: false
    }
    Glow {
        id: glow
        source: glowSrc
        shapeW: tile.width
        shapeH: tile.height
        strength: 0.28
        opacity: tile.focusLight * (tile.folderView ? 1 - tile.folderView.expansion : 1)
        visible: opacity > 0
    }
    Shadow {
        opacity: tile.folderView ? 1 - tile.folderView.expansion : 1
        shapeW: tile.width
        shapeH: tile.height
        radius: 28
        // Resting footprint sampled on a white backdrop. Lift the same shadow with the tile.
        blur: 21 + (58 - 21) * tile.focusLight
        dy: 7 + (22 - 7) * tile.focusLight
        strength: 0.16 + (0.32 - 0.16) * tile.focusLight
    }

    Item {
        id: art
        anchors.fill: parent
        AppArtwork {
            id: artwork
            anchors.fill: parent
            app: tile.app
            light: tile.focusLight
            radius: 28
        }
        // No icon (some LG system apps, or the desktop preview): its name on its colour.
        Rectangle {
            anchors.fill: parent
            visible: !tile.app.folder && !tile.app.gap && !artwork.hasBanner && !artwork.hasIcon
            radius: 28
            antialiasing: true
            color: tile.app.color || '#3a3c46'
            UiText {
                anchors.centerIn: parent
                width: parent.width - 32
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: Ui.appName(tile.app)
                font.weight: Font.DemiBold; font.pixelSize: 30
                color: 'white'
            }
            TileLight {
                anchors.fill: parent
                radius: 28
                lit: tile.focusLight
            }
        }
        Loader {
            id: folderLoader
            anchors.fill: parent
            property Item hostTile: tile
            active: !!tile.app.folder && !!tile.folderContent
            sourceComponent: tile.folderContent
        }
    }

    // Name: only under the focused icon, only in rows below the Dock (as on tvOS). Scaled with the tile.
    FocusCaption {
        id: caption
        x: (tile.width - width) / 2
        width: tile.labelWidth
        transformOrigin: Item.Top
        scale: 1 / tile.scale
        property real thumbnailScale: tile.scale
        y: tile.height / 2 + (tile.height * thumbnailScale / 2 + 19) / tile.scale
        text: Ui.appName(tile.app)
        property real menuFade: tile.menuSelected || tile.suppressLabel ? 0 : 1
        Behavior on menuFade { NumberAnimation { duration: 185 } }
        focusAmount: tile.holding || tile.menuSelected ? 1 : Math.max(0, Math.min(1, (tile.scale - 1) / (tile.focusScale - 1)))
        opacity: tile.inGrid ? menuFade * focusAmount : 0
        visible: opacity > 0

        // The tile stays in the home scene. Pin its caption's baseline while the tile releases the press.
        states: State {
            when: !!tile.folderView && tile.folderView.blocking
            PropertyChanges { target: caption; explicit: true; thumbnailScale: tile.scale; opacity: caption.opacity }
        }
    }
}
