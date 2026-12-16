import QtQuick 2.9
import QtGraphicalEffects 1.0
import "Curves.js" as Curves

Item {
    id: card
    property real elapsedFraction: 0
    readonly property real exitProgress: Curves.progressAt(Curves.blurRemoval,elapsedFraction)
    readonly property bool closing: removal.running
    signal dismissed()
    function dismiss() { if (!closing) removal.start(); }
    function resetDismissal() { removal.stop(); elapsedFraction=0; }

    NumberAnimation {
        id: removal
        target: card; property: "elapsedFraction"; from: 0; to: 1
        duration: Curves.blurRemoval.duration
        onStopped: if (card.exitProgress>=1) card.dismissed()
    }
    // The half-intensity contour contracts by 10% as alpha falls to zero.
    // 16–84% edge width is ~13 logical pixels at full blur before scaling.
    transformOrigin: Item.Center
    scale: 1-.10*exitProgress
    opacity: 1-exitProgress
    enabled: !closing
    property Item content
    ShaderEffectSource {
        id: capture
        sourceItem: card.closing || card.exitProgress>0 ? card.content : null
        visible: false; hideSource: true; smooth: true
        sourceRect: Qt.rect(-24,-24,card.width+48,card.height+48)
        textureSize: Qt.size(card.width+48,card.height+48)
    }
    GaussianBlur {
        z: 1
        anchors.fill: parent; anchors.margins: -24
        source: capture; visible: !!capture.sourceItem
        samples: 33; radius: 16*card.exitProgress
        deviation: 7
    }
}
