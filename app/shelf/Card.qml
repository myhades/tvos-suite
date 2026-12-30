import QtQuick 2.9
import "../design/materials"
import "../design/focus"
import "../ui"
// Poster, section heading and caption follow the same animated edges.
Item {
    id: card
    width: 840
    height: 472
    property var item: ({})
    readonly property string posterKey: JSON.stringify([item.groupId, item.id || item.artworkKey || item.card])
    readonly property alias transitionArtwork: faceArt
    property var readyTexture: null
    property bool loadArtwork: true
    property bool focused: false
    property bool pressed: false
    property bool lightGround: false
    signal artworkFailed(url address)
    z: focused ? 2 : 0

    PosterFocusMotion {
        id: motion
        focused: card.focused
        pressed: card.pressed
        portrait: card.item.shape === 'poster'
        posterHeight: card.height
    }
    readonly property real focusAmount: motion.amount
    readonly property real topOffset: motion.topOffset
    transform: Translate { y: motion.lift }
    scale: motion.zoom

    Shadow {
        shapeW: card.width
        shapeH: card.height
        radius: 34
        blur: 70
        dy: 26
        strength: 0.5
        opacity: card.focusAmount
        visible: opacity > 0
    }

    Item {
        id: faceArt
        anchors.fill: parent
        Rectangle { anchors.fill: parent; radius: 34; antialiasing: true; color: '#26262c'; visible: !card.readyTexture && art.status !== Image.Ready }
        RoundedImage {
            id: art
            anchors.fill: parent
            radius: 34
            alternateTexture: card.readyTexture
            source: card.loadArtwork && !card.readyTexture ? card.item.card || '' : ''
            onStatusChanged: if (status === Image.Error && card.item.fallbackCard) card.artworkFailed(source)
            poster: true
            lit: card.focusAmount
        }
        Rectangle {
            readonly property real progress: typeof card.item.playbackProgress === 'number' ? card.item.playbackProgress : -1
            visible: progress >= 0 && progress <= 1
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 24 }
            height: 5; radius: height / 2; color: '#80000000'
            Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.progress)); height: parent.height; radius: parent.radius; color: 'white' }
        }
    }

    Loader {
        anchors.fill: parent; anchors.margins: -6
        active: Accessibility.focus && card.focusAmount > 0
        opacity: card.focusAmount
        sourceComponent: FocusOutline { corner: 40 }
    }
    UiText {
        transformOrigin: Item.Top
        scale: 1 / card.scale
        y: card.height + 19 / card.scale
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: Ui.spaced(card.item.name)
        font: Style.face(30 + Accessibility.size, Font.Medium)
        color: card.lightGround ? '#343438' : 'white'
        TimedBlend { id: captionFade; active: card.focused; inMs: 105; outMs: 180 }
        opacity: captionFade.progress
        visible: card.item.shape !== 'inset' && opacity > 0
    }
}
