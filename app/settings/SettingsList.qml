import QtQuick 2.9
import "../audio"
import "../design/materials"
import "../design/focus"
import "../ui"
import QtQuick.Window 2.2
Item {
    id: panel
    anchors.fill: parent
    property var host
    property int slot
    property string pageId: ''
    property var page: ({title: '', rows: []})
    property int rowIndex: 0
    property bool departingFromPress: false
    readonly property bool current: slot === host.currentSlot
    readonly property bool focusVisible: !host.suspendFocus && (!current || (host.opened && !host.transitioning))
    readonly property bool interactive: current && focusVisible
    readonly property real position: current ? 1 - host.progress : -host.progress
    readonly property real offsetX: 200 * host.direction * position
    readonly property real listLeft: 1060
    readonly property real listWidth: 780
    // Contrast changes on its own clock. Keep the departing selection legible during the first half of the slide.
    readonly property real listOpacity: current ? Math.pow(host.titleMix, 0.61)
                                               : Math.pow(Math.max(0, 1 - host.titleMix / 0.50), 1.70)
    readonly property var selection: page.rows[rowIndex] || ({})
    SpeakerFocus {
        id: speakerFocus
        route: panel.selection.audioRoute || ""
        device: panel.selection.audioDevice
    }
    readonly property alias audioSlider: speakerFocus
    readonly property int rowHeight: page.twoLineRows ? 120 : 66
    function heightFor(index) {
        var entry=page.rows[index];
        if (entry && entry.audioGlyph) return entry.audioChoice ? 88 : 104;
        return entry && entry.twoLine ? 120 : rowHeight;
    }
    readonly property int rowGap: 14
    readonly property int listOrigin: 173
    readonly property real navigationHeight: panel.height - listOrigin - 37
    readonly property int topInset: 16
    property var reflowFrom: []
    property real reflow: 1
    readonly property var proportions: page.rows.map(function(row,index) {
        var target = row.hidden ? 0 : 1;
        var start = reflowFrom[index] === undefined ? target : reflowFrom[index];
        return start + (target - start) * reflow;
    })
    readonly property real contentHeight: Math.max(0, rowLayout.end - rowGap)
    readonly property var rowOffsets: rowLayout.offsets
    readonly property real maxScroll: Math.max(0, topInset + contentHeight + 18 - navigationHeight)
    property real scrollOffset: 0
    readonly property real scrollDestination: scroll.running ? scroll.to : scrollOffset
    visible: pageId !== ''
    // The dissolving selection stays above the incoming rows in either direction.
    z: current ? 0 : 1
    opacity: host.reveal

    function scrollFor(index, offset) {
        if (index < 0 || index >= rowOffsets.length) return 0;
        // At the lower stop, the second row below the focus is about 10% clipped. Mirror this at the top.
        var h = heightFor(index);
        var buffer = 2 * (h + rowGap) - 0.10 * h;
        var top = topInset + rowOffsets[index];
        var lowerStop = navigationHeight - h - buffer;
        var visibleOffset = Math.max(top - lowerStop, Math.min(offset, top - buffer));
        return Math.max(0, Math.min(maxScroll, visibleOffset));
    }
    function scrollReadOnly(step) {
        var target = Math.max(0, Math.min(maxScroll, scrollDestination + step * (rowHeight + rowGap)));
        if (target === scrollDestination) return;
        scroll.stop(); scroll.to = target; scroll.start();
    }
    function selectRow(index) {
        if (index === rowIndex) return;
        rowIndex = index;
        // A reversal uses the position currently on screen, even during a held-key scroll.
        var target = scrollFor(index, scrollOffset);
        if (scroll.running && scroll.to === target) return;
        scroll.stop();
        if (target !== scrollOffset) {
            scroll.to = target;
            scroll.start();
        }
    }
    NumberAnimation {
        id: scroll
        target: panel; property: "scrollOffset"
        duration: 250; easing.type: Easing.OutCubic
    }
    function populate(id, model, selected, savedOffset) {
        var samePage = pageId === id;
        var offset = samePage ? scrollDestination : (savedOffset || 0);
        var visibilityChanged = samePage && page.rows.length === model.rows.length &&
            page.rows.some(function(row,i) { return !!row.hidden !== !!model.rows[i].hidden; });
        if (visibilityChanged) {
            var proportionsOnScreen = proportions.slice();
            reflowMotion.stop();
            reflowFrom = proportionsOnScreen;
            reflow = 0;
        } else if (!samePage || page.rows.length !== model.rows.length) {
            reflowMotion.stop();
            reflow = 1;
            reflowFrom = [];
        }
        page = model;
        if (visibilityChanged) reflowMotion.start();
        rowIndex = selected;
        pageId = id;
        var target = selected < 0 ? Math.min(maxScroll, offset) : scrollFor(selected, offset);
        if (!samePage || target !== scrollDestination) {
            scroll.stop();
            scrollOffset = target;
        }
    }
    function clear() {
        departingFromPress = false;
        populate('', {title: '', rows: []}, -1);
    }
    SequentialAnimation {
        id: reflowMotion
        NumberAnimation { target: panel; property: "reflow"; to: 1; duration: 250; easing.type: Easing.OutCubic }
        ScriptAction { script: {
            var target = panel.rowIndex < 0 ? Math.min(panel.maxScroll,panel.scrollOffset) :
                panel.scrollFor(panel.rowIndex,panel.scrollOffset);
            if (target !== panel.scrollDestination) {
                scroll.stop();
                scroll.to = target;
                scroll.start();
            }
        } }
    }
    readonly property var rowLayout: {
        var offsets = [], y = 0;
        for (var i = 0; i < page.rows.length; ++i) {
            var shown = proportions[i];
            if (page.rows[i].group) y += (i === 0 ? 45 : 80) * shown;
            if (page.rows[i].speakerGap) y += 14 * shown;
            offsets.push(y);
            var route=page.rows[i].audioRoute;
            var extra=route && page.rows[i].audioDevice.showSlider(route) ? 76 : 0;
            y += (heightFor(i) + rowGap + extra) * shown;
        }
        return {offsets: offsets, end: y};
    }

    UiText {
        readonly property bool chinese: /[\u3400-\u9fff]/.test(text)
        // Optically center a single Chinese sentence with its closing punctuation.
        readonly property real punctuationOffset: lineCount === 1 && /[。！？]$/.test(text) ? font.pixelSize / 4 : 0
        x: panel.host.illustration.x + (panel.host.illustration.width - width) / 2 + punctuationOffset
        y: panel.host.illustration.y + panel.host.illustration.height + (chinese ? 58 : 57)
        width: 736
        opacity: panel.listOpacity
        horizontalAlignment: Text.AlignHCenter; wrapMode: panel.selection.pathNote ? Text.Wrap : Text.WordWrap
        text: panel.page.hideNotes ? '' : panel.selection.note || ''
        font.weight: Font.Medium; font.pixelSize: chinese ? 29 : 30
        maximumLineCount: 8; elide: Text.ElideRight
        lineHeight: 36; lineHeightMode: Text.FixedHeight
        color: panel.host.noteColor
    }
    UiText {
        readonly property bool chineseTitle: /[\u3400-\u9fff]/.test(text)
        anchors.horizontalCenter: panel.horizontalCenter
        horizontalAlignment: Text.AlignHCenter
        y: chineseTitle ? 59 : 56; width: panel.width - 160
        opacity: panel.current ? panel.host.titleMix : 1 - panel.host.titleMix
        elide: Text.ElideRight
        text: panel.page.title
        font.weight: Font.Bold; font.pixelSize: chineseTitle ? 54 : 58
        color: panel.host.titleColor
    }
    Item {
        x: panel.listLeft + panel.offsetX
        width: panel.listWidth; height: parent.height
        opacity: panel.listOpacity
        Item {
            id: listWindow
            // The visual fade extends above the navigation area and down to the screen edge.
            readonly property int sideBleed: 52
            x: -sideBleed; y: panel.listOrigin - 20; width: parent.width + 2 * sideBleed; height: parent.height - y
            clip: true
            // These positions are relative to the resting list edge, in 1080p pixels.
            // On push the fade advances into the parent; on pop it recedes to the left.
            readonly property real fadeCenter: panel.host.direction > 0
                ? -60 + 130 * Math.pow(panel.host.progress, 0.45)
                : -60 - 65 * panel.host.progress
            readonly property bool fadeLeft: panel.host.transitioning && panel.offsetX < 0
            layer.enabled: panel.maxScroll > 0 || fadeLeft
            layer.smooth: true
            // Keep the unfiltered rows sharp when the desktop preview scales the 1080p scene up.
            readonly property real renderScale: Window.window && panel.width > 0 && panel.height > 0 ? Math.max(1, Screen.devicePixelRatio *
                Math.min(Window.window.width / panel.width, Window.window.height / panel.height)) : 1
            layer.textureSize: Qt.size(Math.ceil(width * renderScale), Math.ceil(height * renderScale))
            layer.effect: SettingsListEdges {
                viewport: Qt.size(listWindow.width, listWindow.height)
                hiddenAbove: panel.scrollOffset
                hiddenBelow: panel.maxScroll - panel.scrollOffset
                fadeLeft: listWindow.fadeLeft
                leftCenter: listWindow.fadeCenter - panel.offsetX - listWindow.x
            }
            Item {
                id: track
                width: parent.width
                y: panel.listOrigin - listWindow.y + panel.topInset - panel.scrollOffset
                Repeater {
                    model: panel.page.rows.length
                    delegate: Loader {
                        property int modelIndex: index
                        x: listWindow.sideBleed; y: panel.rowOffsets[index] || 0
                        width: panel.listWidth; height: panel.heightFor(index)
                        opacity: {
                            var progress = Math.max(0, ((panel.proportions[index] || 0) - 0.35) / 0.65);
                            return progress * progress * (3 - 2 * progress);
                        }
                        z: item && item.highlighted ? 2 : item && item.focusFill > 0 ? 1 : (opacity < 1 ? -1 : 0)
                        // Keep one extra row on each side for the focus and scroll animations.
                        active: opacity > 0 && y + track.y < listWindow.height + height + 58 && y + track.y > -2 * height - 58
                        Behavior on y {
                            enabled: panel.pageId==="airplaySpeakers" && panel.interactive
                            SpeakerReflow {}
                        }
                        sourceComponent: settingsRow
                    }
                }
                Component {
                    id: settingsRow
                    Item {
                        id: row
                        readonly property int itemIndex: parent ? parent.modelIndex : -1
                        readonly property var info: panel.page.rows[itemIndex] || ({})
                        readonly property bool highlighted: !info.plain && !info.hidden && itemIndex === panel.rowIndex && panel.focusVisible && !speakerFocus.focused
                        Loader {
                            active: !!row.info.audioRoute
                            x: 16; y: row.height+6; width: row.width-32; height: 66
                            sourceComponent: SpeakerLevel {
                                route: row.info.audioRoute || ""
                                device: row.info.audioDevice
                                expanded: !!device && device.showSlider(route)
                                highlighted: row.itemIndex===panel.rowIndex && panel.focusVisible && speakerFocus.focused
                                pointerEnabled: panel.interactive && panel.host.pointerEnabled
                                onPointed: { panel.host.hovered(row.itemIndex); speakerFocus.enter(true); }
                                light: panel.host.light
                            }
                        }
                        readonly property color accessoryInk: highlighted ? panel.host.focusedSecondary : panel.host.secondaryColor
                        // tvOS dims disabled action text by appearance and focus. Plain rows report progress at normal contrast.
                        readonly property real labelOpacity: !info.busy || info.plain || info.audioChoice ? 1 :
                            panel.host.light ? 0.2 : highlighted ? 0.4 : 0.3
                        readonly property bool pressed: highlighted && (panel.current ?
                            pointer.pressed || panel.host.heldIndex === itemIndex : panel.departingFromPress)
                        readonly property real focusFill: rowMotion.fill
                        readonly property real outset: rowMotion.outset
                        SettingsRowMotion { id: rowMotion; highlighted: row.highlighted; pressed: row.pressed }
                        UiText {
                            visible: !!row.info.group
                            x: 32; y: -48; text: row.info.group || ''
                            font.weight: Font.Bold; font.pixelSize: 29; font.letterSpacing: 0.1
                            font.capitalization: Ui.language === 'en' || Ui.language === 'de' ? Font.AllUppercase : Font.MixedCase
                            color: panel.host.groupColor
                        }
                        Shadow {
                            opacity: row.focusFill; visible: !row.info.aerialStorage && opacity > 0
                            shapeW: row.width + 2 * row.outset; shapeH: row.height + 2 * row.outset
                            radius: row.info.audioGlyph ? 33 + row.outset : shapeH / 2; blur: 62; dy: 22.5; strength: 0.31
                            x: -row.outset - blur; y: -row.outset - blur + dy
                        }
                        Rectangle {
                            visible: !row.info.aerialStorage
                            x: -row.outset; y: -row.outset
                            width: row.width + 2 * row.outset; height: row.height + 2 * row.outset
                            radius: Math.min(33 + row.outset, height / 2); antialiasing: true
                            property real whiteLevel: row.pressed ? 252 / 255 : 1
                            Behavior on whiteLevel { NumberAnimation { duration: 82; easing.type: Easing.OutQuad } }
                            color: Qt.tint(row.info.plain ? "transparent" : panel.host.rowColor, Qt.rgba(whiteLevel, whiteLevel, whiteLevel, row.focusFill))
                        }
                        MarqueeMotion {
                            id: scrolling
                            distance: Math.max(titleLine.travel, valueText.travel)
                        }
                        Row {
                            id: contents
                            // tvOS reserves a third for a long value. Either short
                            // field yields its spare width to the other.
                            readonly property real trailing: arrow.visible ? 30 : spinner.active ? 16 : 0
                            readonly property real available: Math.max(0, width - leading.width - arrow.width -
                                check.width - spinner.width - (valueText.text ? trailing : 0))
                            readonly property real gap: valueText.text ? (row.highlighted ? 8 : 14) : 0
                            readonly property real valueLimit: Math.max(available / 3, available - gap - titleLine.implicitWidth)
                            readonly property bool scrollingFocus: row.highlighted && panel.current && panel.visible &&
                                !row.info.aerialStorage && !titleLine.twoLines
                            visible: !row.info.aerialStorage
                            x: 31 - row.outset * 0.75; width: row.width - 2 * x; height: row.height
                            Loader {
                                id: leading
                                anchors.verticalCenter: parent.verticalCenter
                                active: !!row.info.audioGlyph || !!row.info.symbol || !!row.info.imageMask || !!row.info.colorChip
                                width: !active ? 0 : row.info.audioGlyph ? 102 : row.info.imageMask ? 61 : 55
                                height: 44
                                sourceComponent: Item {
                                    SymbolIcon {
                                        profile: row.info.audioGlyph ? "outputs" : "camera"
                                        glyph: row.info.audioGlyph || ""
                                        visible: !!row.info.audioGlyph || !!row.info.symbol || !!row.info.imageMask
                                        imageMask: row.info.imageMask || ""
                                        symbol: row.info.symbol || ""
                                        ink: row.highlighted ? "#202020" : panel.host.labelColor
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: row.info.audioGlyph ? 68 : row.info.imageMask ? 46 : 32
                                        height: row.info.audioGlyph ? 52 : width
                                    }
                                    Rectangle {
                                        visible: !!row.info.colorChip && !row.info.symbol
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 26; height: 26; radius: 13
                                        color: row.info.colorChip || "transparent"
                                        border.width: row.info.colorChip === "#f4f3f5" ? 1 : 0
                                        border.color: row.highlighted ? "#35000000" : "#35ffffff"
                                    }
                                }
                            }
                            Column {
                                width: Math.max(0, contents.available - contents.gap - valueText.width)
                                anchors.verticalCenter: parent.verticalCenter
                                MarqueeText {
                                    id: titleLine
                                    width: parent.width; text: Ui.spaced(row.info.label)
                                    highlighted: contents.scrollingFocus; motion: scrolling
                                    readonly property bool twoLines: !!(panel.page.twoLineRows || row.info.twoLine)
                                    font.weight: twoLines ? Font.DemiBold : Font.Medium
                                    font.pixelSize: 38
                                    font.letterSpacing: twoLines ? 0 : panel.host.labelSpacing(text)
                                    color: row.info.destructive ? (row.highlighted || panel.host.light ? '#c42629' : '#ff4f53') : row.highlighted ? 'black' : panel.host.labelColor
                                    opacity: row.labelOpacity
                                }
                                UiText {
                                    width: parent.width; text: row.info.detail || ''; visible: !!text; elide: Text.ElideRight
                                    font.pixelSize: 30; font.weight: Font.Medium
                                    color: row.accessoryInk
                                }
                            }
                            Item {
                                visible: !!valueText.text
                                width: contents.gap + valueText.width + contents.trailing
                                height: parent.height
                                MarqueeText {
                                    id: valueText
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: contents.gap
                                    text: row.info.verbatim ? row.info.value : Ui.spaced(typeof row.info.value === 'function' ? row.info.value() : row.info.value)
                                    width: text ? Math.min(implicitWidth, contents.valueLimit) : 0
                                    highlighted: contents.scrollingFocus; motion: scrolling
                                    font.weight: Font.Normal; font.pixelSize: 38; font.letterSpacing: 0.5
                                    color: row.accessoryInk
                                }
                            }
                            SymbolIcon {
                                id: arrow; profile: "settings"
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !!(row.info.page || row.info.choices || row.info.input || row.info.disclosure)
                                width: visible ? 24 : 0; height: 33
                                symbol: visible ? "chevron.right" : ""
                                ink: row.accessoryInk
                            }
                            SymbolIcon {
                                id: check; profile: "settings"
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !row.info.busy && (row.info.checked === true || !!row.info.audioChoice)
                                width: !visible ? 0 : row.info.audioChoice ? 48 : 39
                                height: row.info.audioChoice ? 48 : 33
                                symbol: !visible ? "" : row.info.audioChoice ? (row.info.checked ? "checkmark.circle.fill" : "circle") : "checkmark"
                                mode: row.info.audioChoice ? "mono" : "auto"
                                ink: row.info.audioChoice ? (row.highlighted ? "#202020" : panel.host.labelColor) : row.accessoryInk
                            }
                            Loader {
                                id: spinner
                                anchors.verticalCenter: parent.verticalCenter
                                active: !!row.info.busy; visible: active
                                width: active ? (row.info.audioChoice ? 48 : 36) : 0; height: 36
                                sourceComponent: Item {
                                    ActivitySpinner {
                                        anchors.centerIn: parent; width: 36; height: 36
                                        ink: row.highlighted || panel.host.light ? 'black' : 'white'
                                    }
                                }
                            }
                        }
                        Loader {
                            anchors.fill: parent
                            active: !!row.info.aerialStorage
                            sourceComponent: SettingsStorageRow {
                                theme: panel.host; info: row.info
                                outset: row.outset; focusFill: row.focusFill
                            }
                        }
                        MouseArea {
                            id: pointer
                            anchors.fill: parent; enabled: panel.interactive && !row.info.plain && !row.info.hidden
                            hoverEnabled: panel.host.pointerEnabled
                            onPositionChanged: {
                                var p = mapToItem(null, mouse.x, mouse.y);
                                var last = panel.host.lastPointer;
                                if (Math.abs(p.x - last.x) < 0.5 && Math.abs(p.y - last.y) < 0.5) return;
                                panel.host.lastPointer = p;
                                speakerFocus.focused=false;
                                panel.host.hovered(row.itemIndex);
                            }
                            onPressed: { speakerFocus.focused=false; panel.host.hovered(row.itemIndex); }
                            onClicked: if (!row.info.readOnly) panel.host.clicked(row.itemIndex)
                        }
                    }
                }
            }
        }
    }
}
