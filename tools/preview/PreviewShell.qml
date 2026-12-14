import QtQuick 2.9
import "../../app/design/materials/BackdropRegion.js" as Region
import TvosSuite.Preview 1.0
import "../../app/shell"

Item {
    id: shell
    property Item home
    property int sampleHz: 36
    property int sampleColumns: 168
    property bool simulateHome: false
    readonly property bool centerVisible: session.active
    readonly property bool waitingForFrame: session.waitingForFrame
    readonly property bool useSampler: !!home && (home.away || simulateHome)
    readonly property bool passiveActive: !!home && home.away && home.passiveGlassActive
    readonly property alias controls: front
    readonly property bool samplePending: visible && !(sampling.item && sampling.item.primed)
    readonly property Item liveScene: sampling.item && sampling.item.hasImage ? sampling.item.backdrop : null
    anchors.fill: parent; z: 112
    visible: centerVisible || passiveActive

    ExternalCenterSession {
        id: session
        onPrepare: shell.home.prepareExternalCenter()
        onReveal: shell.home.showExternalCenter()
        onDiscard: shell.home.discardPreparedCenter()
    }
    function present() { session.present(!!sampling.item && sampling.item.primed); }
    function hide() { session.close(); }
    function prioritizeInput() { if (sampling.item) sampling.item.reserve(); }
    Item { id: front; anchors.fill: parent }
    Loader {
        id: sampling; anchors.fill: parent; active: shell.visible
        sourceComponent: Item {
            id: stage
            property bool primed: false
            readonly property alias backdrop: background
            readonly property bool hasImage: feed.hasImage
            function reserve() { feed.prioritizeInput(); }
            Item {
                id: background; visible: false; width: 1920; height: Region.field.height
                readonly property int fieldColumns: shell.sampleColumns
                PreviewFeed {
                    id: feed; x:Region.field.x; width:shell.sampleColumns; height:Region.rows(width)
                    transformOrigin:Item.TopLeft; scale:Region.field.width/width; smooth:true
                    sampleHz: shell.sampleHz
                    onPlanRequested: output.prepare(ticket,grid,feed)
                    onInitialFrameReady: { stage.primed=true; session.frameReady(); }
                }
            }
            OverlayComposition {
                id: output; anchors.fill: parent
                controls: front
                waitingForFrame: shell.waitingForFrame && !shell.passiveActive
                sparseHud: shell.passiveActive && !shell.centerVisible
                fullFrame: shell.home.centerCameraExpanded || shell.home.doorbellExpanded
                pulse: feed.pulse
            }
            // Render only the addressable part of the graphics plane. This copy uses
            // the same foreground shader as the visible one, with its phase latched
            // until readback completes, independent of the desktop window size/DPR.
            Item {
                id: tap; x: -4096; width:Region.capture.width; height:Region.capture.height; clip:true
                function refreshBackground() { appLayer.scheduleUpdate(); }
                readonly property real shade: shell.home.centerShade
                Rectangle { anchors.fill: parent; color:"black" }
                ShaderEffectSource {
                    id: appLayer; live: false
                    anchors.fill: parent; sourceItem: shell.home.previewScene
                    sourceRect: Region.field; textureSize: Region.capture; smooth:true
                }
                OverlayProbe {
                    width:448; height:720
                    visible:stage.primed
                    sparseHud:output.sparseHud || output.fullFrame
                    phase:feed.capturePhase
                    source:output.frontTexture
                }
            }
            Component.onCompleted: feed.start(tap)
            Component.onDestruction: feed.stop()
        }
    }
}
