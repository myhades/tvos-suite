import QtQuick 2.9
import "../ui"
import "HomeMotion.js" as Motion

// Full-screen app handoff. The caller supplies the page and transforms the
// backdrop, which can be a local scene or a captured surface from another app.
Item {
    id: effect
    property bool opening: false
    property bool closing: false
    property real elapsed: 0
    property var surface
    property var interruptedEntry: null

    readonly property int openingDuration: Motion.entryPageZoom.duration
    readonly property int closingDuration: Motion.untargetedHome.duration
    readonly property real pageInk: opening ? Motion.sample(Motion.entryPageInk, elapsed) :
        closing ? (interruptedEntry ? interruptedEntry.pageInk : 1) * (1-Motion.sample(Motion.untargetedFade, elapsed)) : 1
    readonly property real pageScale: Accessibility.reduced ? 1 : opening ? .64 + .36 * Motion.sample(Motion.entryPageZoom, elapsed) :
        closing ? (interruptedEntry ? interruptedEntry.pageScale : 1) * (1-.22*Motion.sample(Motion.untargetedPage, elapsed)) : 1
    readonly property real backdropScale: Accessibility.reduced ? 1 : opening ? 1 + .20 * Motion.sample(Motion.entryHomeZoom, elapsed) :
        closing ? Motion.returnScale(elapsed, interruptedEntry ? interruptedEntry.backdropScale : undefined) : 1
    readonly property real backdropLight: opening ? 1-Motion.sample(Motion.entryHomeDim, elapsed) :
        closing ? 1 - (interruptedEntry ? 1-interruptedEntry.backdropLight : .32) *
            (1-Motion.sample(Motion.untargetedFade, elapsed)) : 1

    function currentPose() {
        return {pageInk: pageInk, pageScale: pageScale, backdropScale: backdropScale, backdropLight: backdropLight};
    }

    visible: !!surface && (opening || closing)
    Rectangle {
        anchors.fill: parent
        color: 'black'
        opacity: 1-effect.backdropLight
    }
    Loader {
        anchors.fill: parent
        active: effect.visible
        sourceComponent: TransitionCard {
            viewport: Qt.size(effect.width, effect.height)
            origin: Qt.rect(0, 0, effect.width, effect.height)
            opacity: effect.pageInk
            pageScale: effect.pageScale
            // The shader has no icon ink in this mode.
            icon: effect.surface
            surface: effect.surface
        }
    }
}
