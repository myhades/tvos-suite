import QtQuick 2.9
import QtGraphicalEffects 1.0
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
    property bool incubateFolder: false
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
        Translate { id: liftTransform; y: tile.focused && !Accessibility.reduced ? tile.lift : 0; Behavior on y { NumberAnimation { duration: 250 } } }
    ]
    // One owner for scale. Retarget from the value currently on screen, including mid-flight reversals.
    readonly property bool compressing: holding && (!app.folder || (folderView && folderView.heldOnHome))
    readonly property string pose: menuSelected ? "menu" : compressing ? "held" : pressed ? "pressed" : focused ? "focus" : "rest"
    readonly property real focusScale: Accessibility.reduced ? 1.035 : FocusMotion.tileFocusScale
    onFocusScaleChanged: if (poseReady) { resize.stop(); focusMotion.stop(); scale = poseScale(); }
    function poseScale() {
        if (Accessibility.reduced) return pose === "rest" ? 1 : focusScale;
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
        if (Accessibility.reduced) { scale = poseScale(); return; }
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
    readonly property bool wiggling: editing && focused && !Accessibility.reduced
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

    // Sample a small copy of the artwork for the coloured halo.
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
        gridIcon: tile.inGrid
        blur: gridIcon ? 19 : 44
        strength: gridIcon ? .56 : .28
        opacity: tile.focusLight * (tile.folderView ? 1 - tile.folderView.expansion : 1)
        visible: opacity > 0
    }
    Shadow {
        opacity: tile.folderView ? 1 - tile.folderView.expansion : 1
        shapeW: tile.width
        shapeH: tile.height
        // The focused grid shadow reaches below the caption. The Dock
        // has no captions and keeps its shorter footprint.
        radius: 28 + (tile.inGrid ? 26 * tile.focusLight : 0)
        blur: 21 + (tile.inGrid ? 69 : 37) * tile.focusLight
        dy: 7 + (tile.inGrid ? 37 : 15) * tile.focusLight
        strength: 0.16 + (tile.inGrid ? 0.18 : 0.16) * tile.focusLight
    }

    Item {
        id: art
        anchors.fill: parent
        AppArtwork {
            id: artwork
            preferLayers: !Accessibility.reduced
            anchors.fill: parent
            app: tile.app
            light: tile.focusLight
            radius: 28
        }
        Loader {
            id: folderLoader
            anchors.fill: parent
            property Item hostTile: tile
            asynchronous: tile.incubateFolder
            active: !!tile.app.folder && !!tile.folderContent
            sourceComponent: tile.folderContent
        }
    }

    // High Contrast outlines the artwork, including folders, without changing its fill.
    Loader {
        anchors.fill: parent; anchors.margins: -6
        active: Accessibility.focus && tile.focusLight > 0
        opacity: tile.focusLight
        sourceComponent: FocusOutline { corner: 34; thickness: 6 }
    }

    // Name: only under the focused icon, only in rows below the Dock (as on tvOS). Scaled with the tile.
    // At 1080p the Home caption has a soft, 3 px sigma shadow 2 px below
    // the glyphs. Blur only the mask, keeping the foreground text native.
    Loader {
        active: caption.visible && caption.text.length>0
        x: caption.x; y: caption.y+2/tile.scale
        width: caption.width; height: caption.height
        scale: caption.scale; transformOrigin: Item.Top
        opacity: caption.opacity*.40
        sourceComponent: Item {
            UiText {
                id: mask
                anchors.fill: parent
                visible: false
                text: caption.text; font: caption.font
                color: "black"; elide: caption.elide
                horizontalAlignment: caption.horizontalAlignment
            }
            GaussianBlur {
                anchors.fill: parent
                source: mask
                radius: 9; samples: 19; deviation: 3
                transparentBorder: true
            }
        }
    }
    FocusCaption {
        id: caption
        style: Text.Normal
        x: (tile.width - width) / 2
        width: tile.labelWidth
        transformOrigin: Item.Top
        scale: 1 / tile.scale
        property real thumbnailScale: tile.scale
        y: tile.height / 2 + (tile.height * thumbnailScale / 2 + 13.5) / tile.scale
        text: Ui.appName(tile.app)
        property real menuFade: tile.menuSelected || tile.suppressLabel ? 0 : 1
        Behavior on menuFade { NumberAnimation { duration: 185 } }
        focusAmount: tile.holding || tile.menuSelected ? 1 : Math.max(0, Math.min(1, (tile.scale - 1) / (tile.focusScale - 1)))
        opacity: tile.inGrid ? menuFade * focusAmount : 0
        visible: opacity > 0

        // Pin only during opening. Restore the focused baseline before the
        // closing folder uncovers the Home caption.
        states: State {
            when: !!tile.folderView && tile.folderView.shown
            PropertyChanges { target: caption; explicit: true; thumbnailScale: tile.scale; opacity: caption.opacity }
        }
    }
}
