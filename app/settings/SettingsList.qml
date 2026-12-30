import QtQuick 2.9
import "../audio"
import "../design/materials"
import "../design/focus"
import "../design/motion"
import "../design/motion/Curves.js" as Curves
import "../ui"
import QtQuick.Window 2.2
Item {
    id: panel
    function hoverItem() { return capacity ? liveRows.itemAt(rowIndex % capacity) : null; }
    anchors.fill: parent
    property var host
    property int slot
    property string pageId: ''
    property var page: ({title: '', rows: []})
    property int rowIndex: 0
    property bool departingFromPress: false
    readonly property bool current: slot === host.currentSlot
    readonly property bool focusVisible: !host.suspendFocus && (!current || host.preparingRoot || (host.opened && !host.transitioning))
    readonly property bool interactive: current && focusVisible
    readonly property real position: current ? 1 - host.progress : -host.progress
    readonly property real offsetX: Accessibility.reduced || host.adjusting ? 0 : 200 * host.direction * position
    readonly property real listLeft: 1060
    readonly property real listWidth: 780
    // Contrast changes on its own clock. Keep the departing selection legible during the first half of the slide.
    readonly property real listOpacity: host.adjusting ? 1 : current ? Math.pow(host.titleMix, 0.61)
                                               : Math.pow(Math.max(0, 1 - host.titleMix / 0.50), 1.70)
    readonly property var selection: page.rows[rowIndex] || ({})
    // Keep the last displayed hint through rapid focus changes, including
    // rows without a hint. Freeze it while this page slides out.
    Timer {
        id: noteDelay
        interval: 100
        property var row: ({})
        onTriggered: row = panel.selection
    }
    onCurrentChanged: if (!current) noteDelay.stop()
    SpeakerFocus {
        id: speakerFocus
        route: panel.selection.audioRoute || ""
        device: panel.selection.audioDevice
    }
    readonly property alias audioSlider: speakerFocus
    readonly property int rowHeight: Accessibility.large ? 120 + 12 * Accessibility.size :
                                     page.twoLineRows ? 120 + Accessibility.size*6 : 66 + Accessibility.size*4
    function heightFor(index) {
        var entry=page.rows[index];
        if (page.fontList) return Math.max(88,rowHeight);
        if (entry && entry.audioGlyph) return entry.audioChoice ? 88 : 104;
        return entry && entry.twoLine ? Math.max(120, rowHeight) : rowHeight;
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
    readonly property var rowOffsets: rowLayout.offsets
    readonly property real maxScroll: rowLayout.limit
    // Navigation uses the final geometry, even when a newly revealed row
    // receives focus before its neighbours have finished moving.
    readonly property bool reflowing: reflow < 1
    readonly property var destinationLayout: reflowing ? layout(null) : rowLayout
    property real scrollOffset: 0
    readonly property real scrollDestination: scroll.running ? scroll.to : scrollOffset
    visible: pageId !== '' && !page.adjustment
    // The dissolving selection stays above the incoming rows in either direction.
    z: current ? 0 : 1
    opacity: host.reveal

    function scrollFor(index, offset) {
        var bounds = destinationLayout;
        if (index < 0 || index >= bounds.offsets.length) return 0;
        var h = heightFor(index);
        // General settles with the single-line focus centred at y=366/867
        // on a 1080p canvas. Keep the two-row allowance for taller cells.
        var buffer = Math.min(Accessibility.large ? 160 : navigationHeight, 2 * (h + rowGap) - 0.10 * h);
        var top = topInset + bounds.offsets[index];
        var upperStop = h === 66 ? 160 : buffer;
        var lowerStop = navigationHeight - h - (h === 66 ? 143 : buffer);
        var visibleOffset = Math.max(top - lowerStop, Math.min(offset, top - upperStop));
        return Math.max(0, Math.min(bounds.limit, visibleOffset));
    }
    function scrollTo(target) {
        if (target === scrollDestination) return;
        scroll.stop();
        if (target !== scrollOffset) {
            if (Accessibility.reduced) { scrollOffset = target; return; }
            scroll.to = target;
            scroll.start();
        }
    }
    function scrollReadOnly(step) {
        scrollTo(Math.max(0, Math.min(destinationLayout.limit, scrollDestination + step * (rowHeight + rowGap))));
    }
    function selectRow(index) {
        if (index === rowIndex) return;
        rowIndex = index;
        noteDelay.restart();
        // Reversing focus within the safe area lets the last step settle.
        // Crossing either stop retargets from the current frame.
        scrollTo(scrollFor(index, scrollDestination));
    }
    FocusScroll {
        id: scroll
        accelerated: host.fastVerticalHold
        target: panel; property: "scrollOffset"
    }
    // Keep the Repeater stable across slides. Recycle offscreen slots in a
    // ring so scrolling one row doesn't rebind every label in the viewport.
    readonly property int retainedRows: Math.ceil(navigationHeight / (66 + rowGap)) + 1
    property bool reserved: false
    // Include the clip margins, focus shadows and overscan for 120px rows.
    readonly property int capacity: retainedRows + 7
    readonly property int firstRow: {
        var lo = 0, hi = rowOffsets.length - capacity;
        if (hi <= 0 || scrollOffset < 340) return 0;
        while (lo < hi) {
            var mid = (lo + hi) >> 1;
            if (rowOffsets[mid] < scrollOffset - 340) lo = mid + 1;
            else hi = mid;
        }
        return lo;
    }
    function populate(id, model, selected, savedOffset) {
        if (id) reserved = true;
        var samePage = pageId === id;
        if (!samePage || selected !== rowIndex) noteDelay.stop();
        var offset = samePage ? scrollDestination : (savedOffset || 0);
        var visibilityChanged = samePage && page.rows.length === model.rows.length &&
            page.rows.some(function(row,i) { return !!row.hidden !== !!model.rows[i].hidden; });
        if (visibilityChanged && !Accessibility.reduced) {
            var proportionsOnScreen = proportions.slice();
            reflowMotion.stop();
            reflowMotion.timing = model.rows.some(function(row,i) {
                return !row.hidden && panel.page.rows[i].hidden;
            }) ? Curves.rowReveal : Curves.rowCollapse;
            reflowFrom = proportionsOnScreen;
            reflow = 0;
        } else if (!samePage || page.rows.length !== model.rows.length) {
            reflowMotion.stop();
            reflow = 1;
            reflowFrom = [];
        }
        page = model;
        if (visibilityChanged && !Accessibility.reduced) reflowMotion.start();
        rowIndex = selected;
        pageId = id;
        if (!noteDelay.running) noteDelay.row = selection;
        var target = selected < 0 ? Math.min(destinationLayout.limit, offset) : scrollFor(selected, offset);
        if (samePage && reflowing) {
            scrollTo(target);
        } else if (!samePage || target !== scrollDestination) {
            scroll.stop();
            scrollOffset = target;
        }
    }
    function clear() {
        departingFromPress = false;
        populate('', {title: '', rows: []}, -1);
    }
    FocusScroll {
        id: reflowMotion
        target: panel; property: "reflow"; to: 1
        timing: Curves.rowCollapse
    }
    readonly property var rowLayout: layout(proportions)
    function layout(fractions) {
        var offsets = [], y = 0;
        for (var i = 0; i < page.rows.length; ++i) {
            var shown = fractions ? fractions[i] : (page.rows[i].hidden ? 0 : 1);
            if (page.rows[i].group) y += ((i === 0 ? 45 : 80) + Accessibility.size * 4) * shown;
            if (page.rows[i].speakerGap) y += 14 * shown;
            offsets.push(y);
            var route=page.rows[i].audioRoute;
            var extra=route && page.rows[i].audioDevice.showSlider(route) ? 76 : 0;
            y += (heightFor(i) + rowGap + extra) * shown;
        }
        var height = Math.max(0, y - rowGap);
        return {offsets: offsets, limit: Math.max(0, topInset + height + 18 - navigationHeight)};
    }

    UiText {
        id: hint
        readonly property var updateFlow: noteDelay.row.updateProgress || null
        readonly property bool cjk: Style.settingsCjk(text)
        // Optically center a single CJK sentence with its closing punctuation.
        readonly property real punctuationOffset: lineCount === 1 && /[。！？]$/.test(text) ? font.pixelSize / 4 : 0
        x: panel.host.illustration.x + (panel.host.illustration.width - width) / 2 + punctuationOffset
        y: panel.host.illustration.y + panel.host.illustration.height + (cjk ? 56 : 57)
        fontSizeMode: Text.Fit; minimumPixelSize: 26; height: Math.max(80, panel.height - y - 25)
        width: 736
        // tvOS 27.2: hint contrast follows page travel (10–90% in ~350 ms).
        opacity: panel.host.adjusting ? 1 : panel.current ? panel.host.progress : 1 - panel.host.progress
        horizontalAlignment: Text.AlignHCenter; wrapMode: panel.page.directory || noteDelay.row.pathNote ? Text.Wrap : Text.WordWrap
        text: panel.page.directory ? panel.page.directory.replace(/([\\/])/g, "$1\u200b") :
              panel.page.hideNotes ? '' : updateFlow ? updateFlow.caption() : noteDelay.row.note || ""
        font: Style.pageHint(text)
        maximumLineCount: 8; elide: Text.ElideRight
        lineHeight: Math.round(font.pixelSize * 1.24); lineHeightMode: Text.FixedHeight
        color: panel.host.noteColor
    }
    Loader {
        active: !!hint.updateFlow && !panel.page.hideNotes
        anchors.horizontalCenter: hint.horizontalCenter
        y: hint.y + Math.max(36, hint.contentHeight) + 18
        opacity: hint.opacity
        sourceComponent: ProgressTrack {
            fraction: hint.updateFlow ? hint.updateFlow.progress / 100 : 0
            light: panel.host.light
        }
    }
    UiText {
        readonly property bool cjkTitle: Style.settingsCjk(text)
        anchors.horizontalCenter: panel.horizontalCenter
        horizontalAlignment: Text.AlignHCenter
        y: !cjkTitle ? 56 : Style.japaneseUI ? 55 : 58; width: panel.width - 160
        opacity: panel.host.adjusting ? 1 : panel.current ? panel.host.titleMix : 1 - panel.host.titleMix
        elide: Text.ElideRight
        text: panel.page.title
        font: Style.pageTitle(text)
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
                    id: liveRows
                    model: panel.reserved ? panel.capacity : 0
                    delegate: Loader {
                        asynchronous: panel.host.preparingRoot || !inRange
                        readonly property int modelIndex: index + panel.capacity * Math.ceil((panel.firstRow - index) / panel.capacity)
                        readonly property real rowTop: panel.rowOffsets[modelIndex] === undefined ? -1 : panel.rowOffsets[modelIndex]
                        x: listWindow.sideBleed; y: rowTop
                        width: panel.listWidth; height: panel.heightFor(modelIndex)
                        opacity: panel.proportions[modelIndex] || 0
                        z: item && item.highlighted ? 2 : item && item.focusFill > 0 ? 1 : (opacity < 1 ? -1 : 0)
                        // Keep one extra row on each side for the focus and scroll animations.
                        // Opacity can change before layout. A missing offset must
                        // not instantiate every offscreen row at y=0 for one tick.
                        readonly property bool inRange: opacity > 0 && rowTop >= 0 &&
                            rowTop + track.y < listWindow.height + height + 58 && rowTop + track.y > -2 * height - 58
                        active: index < panel.retainedRows || inRange
                        visible: inRange
                        Behavior on y {
                            enabled: panel.pageId==="airplaySpeakers" && panel.interactive && !scroll.running && rowTop >= 0 && y >= 0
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
                        readonly property var info: parent && parent.inRange && panel.page.rows[itemIndex] || ({})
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
                        readonly property real labelOpacity: (!info.busy && !info.dimmed) || info.plain || info.audioChoice || info.updateProgress ? 1 :
                            panel.host.light ? 0.2 : highlighted ? 0.4 : 0.3
                        readonly property bool pressed: highlighted && (panel.current ?
                            pointer.pressed || panel.host.heldIndex === itemIndex : panel.departingFromPress)
                        readonly property real focusFill: rowMotion.fill
                        readonly property bool stacked: Accessibility.large && !info.audioGlyph && !info.aerialStorage
                        readonly property real outset: rowMotion.outset
                        SettingsRowMotion { id: rowMotion; highlighted: row.highlighted; pressed: row.pressed }
                        UiText {
                            visible: !!row.info.group
                            width: row.width - 64; elide: Text.ElideRight
                            x: 32; y: -48 - Accessibility.size * 3; text: row.info.group || ''
                            font: Style.settingsSection
                            color: panel.host.groupColor
                        }
                        Shadow {
                            opacity: row.focusFill; visible: !row.info.aerialStorage && opacity > 0
                            shapeW: row.width + 2 * row.outset; shapeH: row.height + 2 * row.outset
                            radius: row.stacked ? 28 : row.info.audioGlyph ? 33 + row.outset : shapeH / 2; blur: 62; dy: 22.5; strength: 0.31
                            x: -row.outset - extent; y: -row.outset - extent + dy
                        }
                        Rectangle {
                            visible: !row.info.aerialStorage
                            x: -row.outset; y: -row.outset
                            width: row.width + 2 * row.outset; height: row.height + 2 * row.outset
                            radius: row.stacked ? 28 : Math.min(33 + row.outset, height / 2); antialiasing: true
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
                                width: !active ? 0 : row.info.audioGlyph ? 102 : row.info.imageMask ? 61 : row.info.largeChip ? 72 : 55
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
                                        width: row.info.largeChip ? 48 : 26; height: width; radius: width/2
                                        color: row.info.colorChip || "transparent"
                                        border.width: row.info.colorChip === "#f4f3f5" ? 1 : 0
                                        border.color: row.highlighted ? "#35000000" : "#35ffffff"
                                    }
                                }
                            }
                            Item {
                                width: contents.available + (valueText.text ? contents.trailing : 0)
                                height: parent.height
                                Column {
                                    id: labels
                                    width: Math.max(0, row.stacked ? contents.available : contents.available - contents.gap - valueText.width)
                                    y: (parent.height-height-(row.stacked && valueText.text ? valueText.height : 0))/2
                                    MarqueeText {
                                        id: titleLine
                                        width: parent.width; text: Ui.spaced(row.info.label)
                                        highlighted: contents.scrollingFocus; motion: scrolling
                                        readonly property bool twoLines: !!(panel.page.twoLineRows || row.info.twoLine)
                                        font: row.info.family ? Accessibility.hoverFace(row.info.family,Style.readingSize) :
                                              row.info.audioGlyph ? Style.face(38, Font.Medium) : Style.rowLabel(text, twoLines)
                                        color: row.info.destructive ? (row.highlighted || panel.host.light ? '#c42629' : '#ff4f53') : row.highlighted ? 'black' : panel.host.labelColor
                                        opacity: row.labelOpacity
                                    }
                                    UiText {
                                        width: parent.width; text: row.info.detail || ''; visible: !!text; elide: Text.ElideRight
                                        font: Style.settingsDetail
                                        color: row.accessoryInk
                                    }
                                }
                                MarqueeText {
                                    id: valueText
                                    x: row.stacked ? 0 : labels.width + contents.gap
                                    y: row.stacked ? labels.y + labels.height : (parent.height-height)/2
                                    text: row.info.verbatim ? row.info.value : Ui.spaced(typeof row.info.value === 'function' ? row.info.value() : row.info.value)
                                    width: !text ? 0 : row.stacked ? contents.available : Math.min(implicitWidth, contents.valueLimit)
                                    highlighted: contents.scrollingFocus; motion: scrolling
                                    font: row.info.audioGlyph ? Style.face(38, Font.Normal) : Style.rowValue(text)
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
