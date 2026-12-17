import QtQuick 2.9
import QtGraphicalEffects 1.0
import "../ui"
import "HomeMotion.js" as Motion

AppTransitionSession {
    id: motion
    property Item homeScene
    property Item homeBackdropLayer
    property bool lightAppearance: false
    readonly property bool targeted: drawsCard && !untargeted
    readonly property real statusInk: !targeted ? 1 :
        phase === "opening" ? 1 - Motion.sample(Motion.launchStatusInk, elapsed) :
        phase === "closing" ? Motion.sample(Motion.returnStatusInk, elapsed) : 0
    readonly property real statusScale: !targeted ? 1 :
        .8 + .2 * (phase === "opening" ? 1 - Motion.sample(Motion.launchStatusScale, elapsed) :
                   phase === "closing" ? Motion.sample(Motion.returnStatusScale, elapsed) : 0)
    readonly property real homeZoom: freeMotion.backdropScale
    readonly property bool localCard: !!destination && moving
    readonly property real travel: phase === "opening" ? Motion.sample(Motion.openCard, elapsed) :
                                   phase === "closing" ? 1 - Motion.sample(Motion.closeCard, elapsed) : 1
    readonly property real iconInk: moving && !untargeted ? Motion.targetedIconOpacity(travel) : 0
    // Reveal the real shadow and glow under the approaching card. Its face is
    // still owned by iconTexture, so the two copies never overlap.
    readonly property real landingInk: phase === "closing" ? 1 - Motion.blend(.015, .26, travel) : 0
    visible: drawsCard

    function acknowledge() {
        if (phase === 'failed' && noticeLoader.item && noticeLoader.item.shown) noticeLoader.item.dismiss(true);
    }
    Loader {
        id: backdrop
        parent: motion.homeBackdropLayer
        // While the frozen, opaque backdrop covers Home, avoid drawing the
        // live poster wall underneath every frame. Keep the card and status
        // at native resolution. Restore live Home before the blur fades out.
        readonly property real frost: motion.phase === "opening" ? Motion.sample(Motion.launchBackdrop, motion.elapsed)
                                                  : 1 - Motion.sample(Motion.returnBackdrop, motion.elapsed)
        readonly property int downsample: motion.phase === "closing" ? 2 : 1
        width: motion.width / downsample; height: motion.height / downsample
        transformOrigin: Item.TopLeft
        scale: downsample
        active: motion.moving && motion.targeted && (motion.phase !== "closing" || frost > 0)
        sourceComponent: FastBlur {
            id: blur
            source: ShaderEffectSource {
                width: blur.width; height: blur.height
                sourceItem: motion.homeScene
                textureSize: Qt.size(960, 540)
                hideSource: motion.phase === "closing" && backdrop.frost >= .12
                visible: false; live: false; smooth: true
            }
            radius: 44 * backdrop.frost / backdrop.downsample
            opacity: Motion.blend(0, .10, backdrop.frost)
        }
    }
    Loader {
        anchors.fill: parent
        id: cardLayer
        active: motion.drawsCard
        sourceComponent: Item {
            id: layers
            Rectangle {
                anchors.fill: parent
                visible: !motion.moving
                color: 'black'
            }
            readonly property var entry: motion.app || ({})
            readonly property var pageTexture: !motion.destination && motion.resumeFrame && activePicture.status === Image.Ready ?
                    activePicture : !motion.destination && recentPicture.status === Image.Ready ? recentPicture : contentTexture
            ShaderEffectSource {
                id: iconTexture
                visible: false; smooth: true
                // Sample the already displayed face, including layered art and the
                // current highlight, without decoding a second copy during the transition.
                sourceItem: motion.originTile ? motion.originTile.transitionArtwork : null
                hideSource: motion.targeted
                textureSize: motion.posterTarget ? Qt.size(Math.ceil(motion.origin.width*1.5), Math.ceil(motion.origin.height*1.5)) : Qt.size(800, 480)
            }
            Item {
                id: splash; width: motion.width; height: motion.height; visible: !motion.destination
                readonly property var frames: motion.previewFrames[layers.entry.id] || ({})
                Rectangle { anchors.fill: parent; color: 'black' }
                Image {
                    id: recentPicture; anchors.fill: parent; source: motion.recentImage
                    cache: false; fillMode: Image.PreserveAspectCrop
                    visible: false
                }
                Image {
                    id: activePicture; anchors.fill: parent; source: splash.frames.active || ''
                    asynchronous: true; fillMode: Image.PreserveAspectCrop
                    visible: false
                }
            }
            ShaderEffectSource {
                id: contentTexture; visible: false; hideSource: !motion.destination
                sourceItem: motion.destination || splash
                textureSize: Qt.size(1920, 1080); smooth: true
            }
            TransitionCard {
                poster: motion.posterTarget
                originRadius: motion.posterTarget ? 34 * motion.origin.width / motion.originTile.width : motion.origin.height * 28/150
                origin: motion.origin
                viewport: Qt.size(motion.width, motion.height)
                visible: !freeMotion.visible
                travel: motion.travel
                iconInk: motion.iconInk
                openingIcon: motion.phase === "opening" && !motion.posterTarget
                emptyPage: layers.pageTexture === contentTexture && !motion.destination
                iconShrink: motion.phase === "closing" ? .075 : .16
                icon: iconTexture
                surface: layers.pageTexture
            }
        }
    }
    UntargetedTransition {
        id: freeMotion
        anchors.fill: parent
        opening: motion.untargeted && motion.phase === 'opening'
        closing: motion.untargeted && motion.phase === 'closing'
        elapsed: motion.elapsed
        surface: cardLayer.item ? cardLayer.item.pageTexture : null
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: motion.tapped() }
    Loader {
        id: noticeLoader
        anchors.fill: parent
        active: motion.showingFailure
        onLoaded: {
            item.prepare(motion.failureTitle, motion.failureDetail, Ui.text('OK'), 'notice', null);
            item.present(false);
        }
        sourceComponent: ConfirmDialog {
            lightAppearance: motion.lightAppearance
            sceneSource: cardLayer.item
            onDismissed: if (motion.phase === 'failed') motion.returnHome()
        }
    }
    signal tapped()
}
