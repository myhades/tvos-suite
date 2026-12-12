import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
import "../ui"
import "../design/motion"
import "HomeMotion.js" as Motion
import "../design/materials/MenuBlur.js" as MenuBlur
import "../design/materials/Dither.js" as Dither
import "../design/materials/GlassLighting.js" as Lighting

/* The app menu (hold OK on an app), as on tvOS 26: a frosted glass panel beside the icon, one row per action with
   its SF Symbol; the focused row is a white pill. Delete is system red. Home places it (x, y) and handles the keys; this only draws. */
Item {
    id: menu
    property var rows: []          // [{ id, label, glyph, red }]
    property int index: 0
    property bool inactive: false
    property bool shown: false
    property Item sceneSource
    property point pivot
    property bool primary: false
    property real blurScale: Styles.menu.blur
    property real refraction: Styles.menu.bend
    property real zoom: 0.12
    property real reveal: 0
    // The submenu takes focus from its parent without restarting the parent's entrance.
    readonly property real depthScale: 1 - 0.01 * recess.progress
    TimedBlend { id: recess; active: menu.primary && menu.inactive; inMs: 150; outMs: 210 }
    readonly property real displayZoom: zoom * depthScale
    property real exposed: 1
    readonly property real surfaceHeight: height * exposed
    onShownChanged: {
        panelMotion.stop();
        if (shown && reveal < 0.001) {
            zoom = 0.12;
            exposed = 0.38;
        }
        panelMotion.fromZoom = zoom;
        panelMotion.fromReveal = reveal;
        panelMotion.fromHeight = exposed;
        panelMotion.play(shown ? (primary ? Motion.menuIn.duration : 270) : Motion.menuOut.duration);
    }
    MotionClock {
        id: panelMotion
        property real fromZoom: 0.12
        property real fromReveal: 0
        property real fromHeight: 0.38
        onElapsedChanged: {
            if (duration <= 0) return;
            var opening = menu.shown;
            var curve = opening ? Motion.menuIn : Motion.menuOut;
            var travel = Motion.sample(curve, elapsed * curve.duration / duration);
            menu.zoom = fromZoom + ((opening ? 1 : 0.12) - fromZoom) * travel;
            var fadeMs = opening ? (menu.primary ? 165 : 130) : (menu.primary ? 146 : 136);
            var fade = Motion.blend(0, fadeMs, elapsed);
            menu.reveal = fromReveal + ((opening ? 1 : 0) - fromReveal) * fade;
            var extent = Math.min(1, elapsed / (opening ? (menu.primary ? 172 : 150) : 165));
            var heightProgress = opening ? extent * (2 - extent) : Motion.blend(0, 1, extent);
            menu.exposed = fromHeight + ((opening || !menu.primary ? 1 : 0.38) - fromHeight) * heightProgress;
        }
    }
    property real restingY: 0
    // When the child is bottom-clamped, its first row starts beside Move to
    // and rises into place as the rest of the glass unfolds.
    readonly property real rise: primary ? 0 : Math.max(0, pivot.y - verticalPad - rowH/2)
                                              * (zoom - Math.pow(Math.min(1, zoom), 2.5))
    y: restingY + rise
    function place(left, top, startX, startY) {
        x = left; restingY = top; pivot = Qt.point(startX - left, startY - top);
        shown = true;
    }

    // Concentric corners: the panel's radius is the focus pill's (rowH / 2) plus the gap around it (pad), so the pill
    // sits in the panel with an even margin, as on tvOS.
    readonly property int rowH: 66
    readonly property int verticalPad: 19
    readonly property int pad: primary ? 22 : 16
    readonly property real radius: rowH / 2 + pad
    width: primary ? 472 : 438
    height: verticalPad * 2 + Math.min(rows.length, 10) * rowH

    signal activated(int row)
    signal hovered(int row)

    opacity: reveal
    transform: Scale { origin.x: menu.pivot.x; origin.y: menu.pivot.y; xScale: menu.displayZoom; yScale: menu.displayZoom }
    enabled: shown
    visible: opacity > 0

    Shadow { shapeW: menu.width; shapeH: menu.surfaceHeight; radius: menu.radius; blur: 50; dy: 15; strength: 0.14 }
    // Capture only the covered area. The submenu's source includes the parent menu.
    GlassSample {
        id: underlay
        blurScale: menu.blurScale
        kernel: MenuBlur.contextHorizontal
        // The horizontal pass integrates the full source width before decimation.
        // At half height each intermediate row bilinearly averages two source rows.
        textureSize: Qt.size(Math.ceil(captureRect.width / 2), Math.ceil(captureRect.height / 2))
        readonly property int bleed: Math.ceil(MenuBlur.contextRadius * blurScale + Math.abs(menu.refraction) + 14)
        readonly property real cropX: Math.min(0, menu.pivot.x) - bleed
        readonly property real cropY: Math.min(0, menu.pivot.y) - bleed
        sceneSource: menu.visible ? menu.sceneSource : null
        captureRect: Qt.rect(menu.x + cropX, menu.y + cropY,
                             Math.max(menu.width, menu.pivot.x) + bleed - cropX,
                             Math.max(menu.height, menu.pivot.y) + bleed - cropY)
    }
    ShaderEffect {
        width: menu.width; height: menu.surfaceHeight
        property variant source: underlay
        property variant sharp: underlay.sharp
        property real verticalStep: underlay.blurScale / underlay.textureSize.height
        readonly property real rimBand: Styles.menu.band
        readonly property vector3d tone: Styles.menu.tone
        property real bend: menu.refraction
        property size panel: Qt.size(width, height)
        property real corner: Math.min(menu.radius, height / 2)
        property point pivot: menu.pivot
        property real zoom: menu.displayZoom
        property point captureOffset: Qt.point(underlay.cropX, underlay.cropY)
        property size captureSize: Qt.size(underlay.captureRect.width, underlay.captureRect.height)
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform sampler2D sharp;
            uniform highp float verticalStep;
            uniform highp float bend;
            uniform highp float rimBand;
            uniform mediump vec3 tone;
            uniform lowp float qt_Opacity;
            uniform highp vec2 panel;
            uniform highp vec2 pivot;
            uniform highp float corner;
            uniform highp float zoom;
            uniform highp vec2 captureOffset;
            uniform highp vec2 captureSize;
            " + MenuBlur.contextVertical + Lighting.shader + Lighting.panelTone + Lighting.menuRim + Dither.shader + "
            void main() {
                highp vec2 p = qt_TexCoord0 * panel;
                highp vec2 q = abs(p - panel * 0.5) - (panel * 0.5 - corner);
                highp float d = roundDistance(q, corner);
                highp float alpha = clamp(0.5 - d, 0.0, 1.0) * qt_Opacity;
                if (alpha <= 0.0) { gl_FragColor = vec4(0.0); return; }
                highp vec2 pos = pivot + zoom * (p - pivot);
                highp float depth = max(-d, 0.0);
                highp vec2 normal = glassNormal(q, sign(p - panel * 0.5));
                highp vec2 uv = (pos - captureOffset - zoom * glassBend(depth, rimBand, bend) * normal) / captureSize;
                mediump vec3 ground = blurMenu(uv, vec2(0.0, verticalStep));
                mediump vec3 color = menuReflection(transmitPanel(ground, tone), ground, normal, depth);
                highp float outer = rimCoverage(depth, 1.0);
                if (outer > 0.0) {
                    mediump vec3 surface = texture2D(sharp, (pos - captureOffset) / captureSize).rgb;
                    color = mix(color, transmitPanel(surface, vec3(0.50, 0.55, 0.18)), outer);
                }
                color = clamp(color, 0.0, 1.0);
                gl_FragColor = ditherSdr(vec4(color * alpha, alpha));
            }"
    }

    Item {
        width: menu.width; height: menu.surfaceHeight
        clip: menu.exposed < 1
        Column {
            x: menu.pad
            y: menu.verticalPad
            width: menu.width - 2 * menu.pad
            Repeater {
                model: Math.min(10, menu.rows.length)
                delegate: Item {
                    id: rowItem
                    readonly property int absoluteIndex: index + Math.max(0, menu.index - 9)
                    readonly property var info: menu.rows[absoluteIndex] || ({})
                    readonly property bool selected: absoluteIndex === menu.index
                    readonly property bool focused: selected && !menu.inactive && (menu.primary || menu.shown)
                    width: parent.width
                    height: menu.rowH
                    property real lift: focused ? 1 : 0
                    Behavior on lift { NumberAnimation { duration: 135; easing.type: Easing.OutQuad } }
                    Item {
                        anchors.fill: parent
                        transformOrigin: Item.Center
                        scale: 1 + 0.019 * rowItem.lift
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width
                            height: menu.rowH + 6.5 * rowItem.lift
                            radius: height / 2
                            antialiasing: true
                            color: rowItem.info.red ? '#ff2039' : 'white'
                            opacity: rowItem.focused ? 1 : rowItem.selected && menu.shown ? 0.12 : 0
                        }
                        Row {
                            x: 14
                            height: parent.height
                            spacing: 12
                            // Reserve the parent menu icon column for Move to.
                            Item { visible: rowItem.info.id === 'move'; width: 40; height: 1 }
                            Glyph {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 40; height: 40
                                visible: !!rowItem.info.glyph && rowItem.info.glyph !== 'edit' && rowItem.info.glyph !== 'delete'
                                name: rowItem.info.glyph ? 'menu-' + rowItem.info.glyph : ''
                                color: rowItem.info.red ? (rowItem.focused ? 'white' : '#ff2039') : rowItem.focused ? '#1c1c1e' : 'white'
                            }
                            Item {
                                visible: rowItem.info.glyph === 'edit' || rowItem.info.glyph === 'delete' || rowItem.info.id === 'new'
                                width: 40; height: 40; anchors.verticalCenter: parent.verticalCenter
                                readonly property bool remove: rowItem.info.glyph === 'delete'
                                readonly property bool circle: remove || rowItem.info.id === 'new'
                                readonly property color ink: remove ? (rowItem.focused ? 'white' : '#ff2039') : rowItem.focused ? '#1c1c1e' : 'white'
                                Rectangle {
                                    anchors.centerIn: parent; width: parent.circle ? 29 : 34; height: parent.circle ? 29 : 23
                                    color: 'transparent'; radius: parent.circle ? 15 : 4
                                    border.width: 3; border.color: parent.ink
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.circle ? 19 : 34; width: parent.circle ? 14 : 19; height: 3; radius: 1
                                    color: parent.ink
                                }
                                Rectangle {
                                    anchors.centerIn: parent; width: 3; height: 14; radius: 1
                                    visible: rowItem.info.id === 'new'; color: parent.ink
                                }
                                Rectangle {
                                    anchors.centerIn: parent; width: 24; height: 13; radius: 1
                                    visible: rowItem.info.glyph === 'edit'; color: parent.ink
                                }
                            }
                            UiText {
                                width: rowItem.width - 116; elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                text: rowItem.info.label || ''
                                font.weight: Font.Medium; font.pixelSize: 25
                                color: rowItem.info.red ? (rowItem.focused ? 'white' : '#ff2039') : rowItem.focused ? '#1c1c1e' : 'white'
                            }
                        }
                        Item {
                            id: disclosure
                            anchors.right: parent.right; anchors.rightMargin: 13
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: 0.5
                            width: 12; height: 22
                            visible: rowItem.info.id === 'move'
                            Repeater {
                                model: disclosure.visible ? 2 : 0
                                Rectangle {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: index === 0 ? -4.5 : 4.5
                                    width: 15.6; height: 2.9; radius: height / 2
                                    rotation: index === 0 ? 45 : -45
                                    antialiasing: true
                                    color: rowItem.focused ? '#030303' : '#f4f4f4'
                                }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onPositionChanged: menu.hovered(rowItem.absoluteIndex)
                        onClicked: menu.activated(rowItem.absoluteIndex)
                    }
                }
            }
        }
    }
}
