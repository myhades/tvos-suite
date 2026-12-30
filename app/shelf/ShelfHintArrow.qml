import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
Glass {
    width: 54; height: 21
    property var background
    frostA: background.back.frost; frostB: background.front.frost
    lightA: background.back.brightness; lightB: background.front.brightness
    shiftA: background.back.pictureShift; shiftB: background.front.pictureShift
    fade: background.mix; pageEdge: background.pageEdge; pageDirection: background.pageDirection
    // A narrow stroke picks up nearby detail as well as the pager's broader tint.
    sharpA: background.back.thumbnail
    sharpB: background.front.thumbnail
    material: Styles.swipeHint
    radius: 0
    opacity: 0.95

    // Shade the same glass as the pager first, then cut the chevron out of that result.
    layer.enabled: true
    layer.effect: GlassChevronMask {}
}
