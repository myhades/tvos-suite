import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials"
import "../home"
import "../ui"
import "FolderMotion.js" as Motion
import "FolderLayout.js" as Layout
import "../data/Catalog.js" as Catalog

Item {
    id: grid
    property Item backgroundItem
    property Item hiddenTile
    property real landingInk: 0
    property Item thumbnailBackdrop
    property size backdropSize: Qt.size(1920, 1080)
    property Item overlay
    property real homeLight: 0
    property bool glassEdges: true
    property bool reflowing: false
    property var fadingRemovals: ({})
    property string leavingId: ''
    property string arrivingId: ''
    readonly property Item panelItem: panel
    property bool shown: false
    property string menuMember: ''
    property bool inputBlocked: false
    property bool suspendFocus: false
    property bool holding: false
    property int holdInterval: 550
    property string editingId: ''
    readonly property bool editing: editingId !== ''
    property bool waitingForRelease: false
    property bool membersFocused: false
    property bool editNameOnOpen: false
    readonly property bool blocking: shown || waitingForRelease || motion.running || expansion > 0
    readonly property string folderId: folder && folder.id ? folder.id : ''
    property var folder
    readonly property var members: folder && folder.members ? folder.members : []
    readonly property var memberById: {
        var lookup = {};
        members.forEach(function (app) { lookup[app.id] = app; });
        return lookup;
    }
    readonly property int columns: 3
    readonly property int capacity: columns * 3
    readonly property int pageCount: Math.ceil(members.length / capacity)
    property int page: 0
    property int selected: 0
    property int headingReturn: 0
    readonly property real pagePosition: slide.value
    readonly property bool canNavigate: membersFocused && !slide.running
    // Closing from a later page resolves to the first nine items on the home tile.
    readonly property real thumbnailMix: !shown && page > 0 ? Math.max(0, Math.min(1, (0.40 - expansion) / 0.34)) : 0
    property real originScale: 1
    property point origin
    property Item homeTile
    // Distinguish a sustained press from a click that opens the fully focused thumbnail.
    readonly property bool heldOnHome: holdDelay.sustained
    Timer {
        id: holdDelay
        interval: 95
        readonly property bool pending: !!grid.homeTile && grid.homeTile.holding === true
        property bool sustained: false
        onPendingChanged: { sustained = false; if (pending) restart(); else stop(); }
        onTriggered: sustained = pending
    }
    readonly property real expansion: motion.value
    readonly property real startScale: blocking ? originScale : 1
    signal launchMember(var member)
    signal renameRequested()
    signal menuRequested()
    signal pointerHeld()
    signal pointerReleased()
    signal reorderRequested(string memberId, string targetId)

    readonly property bool previewReady: {
        if (slots.instantiated < Math.min(members.length, capacity)) return false;
        for (var i=0; i<Math.min(members.length,capacity); ++i) {
            var memberTile=tileAt(i);
            if (!memberTile || !memberTile.artReady) return false;
        }
        return true;
    }
    function hoverItem() { return selected<0 ? titlePill : tileAt(selected); }
    function tileAt(index) {
        var slot = slots.itemAt(index);
        return slot ? slot.item : null;
    }
    function startEditing() {
        if (!shown || !members[selected]) return;
        editingId = members[selected].id; editIdle.restart();
    }
    function finishEditing() { editingId = ''; editIdle.stop(); }
    Timer { id: editIdle; interval: 30000; onTriggered: grid.finishEditing() }
    function selectMember(index) {
        if (index < 0 || index >= members.length || index === selected) return;
        var target = members[index].id;
        selected = index;
        if (editing) { editIdle.restart(); reorderRequested(editingId, target); }
    }
    function syncSlots() {
        var displayed = blocking ? members : members.slice(0, capacity);
        Catalog.syncAppModel(slotModel, displayed.map(function (m) { return m.id; }));
    }
    ListModel { id: slotModel }
    onBlockingChanged: {
        if (!blocking) { slide.stop(); page = 0; slide.value = 0; }
        syncSlots();
    }

    function readHomeTile() {
        if (!homeTile) return;
        origin = homeTile.mapToItem(overlay || grid, homeTile.width / 2, homeTile.height / 2);
        originScale = homeTile.width * homeTile.scale / Layout.tileWidth;
    }
    function open(editName) {
        var target = overlay || grid;
        originScale = 1; origin = Qt.point(target.width / 2, target.height / 2);
        readHomeTile();
        slide.stop();
        editNameOnOpen = !!editName;
        page = 0; slide.value = 0; selected = editNameOnOpen ? -1 : 0; headingReturn = 0;
        shown = true;
    }
    function activate() {
        if (!canNavigate || inputBlocked) return;
        if (editing) { finishEditing(); return; }
        if (selected < 0) renameRequested();
        else if (members[selected]) launchMember(members[selected]);
    }
    function flip(target) {
        if (!canNavigate || target < 0 || target >= pageCount || target === page) return;
        var row = Math.floor(Math.max(0, selected % capacity) / columns);
        var first = target * capacity;
        var last = Math.min(capacity, members.length - first) - 1;
        var column = target > page ? 0 : columns - 1;
        row = Math.min(row, Math.floor(last / columns));
        selectMember(first + Math.min(last, row * columns + column));
        page = target;
        slide.travel(slide.value, target, Motion.paging, 0, 0);
    }
    function navigate(key) {
        if (!canNavigate || inputBlocked) return;
        var start = page * capacity;
        var count = Math.min(capacity, members.length - start);
        var local = selected - start;
        if (selected < 0) {
            if (key === Qt.Key_Down) selected = Math.min(start + count - 1, Math.max(start, headingReturn));
        } else if (key === Qt.Key_Up) {
            if (local < columns) { if (!editing) { headingReturn = selected; selected = -1; } }
            else selectMember(selected - columns);
        } else if (key === Qt.Key_Down) {
            if (Math.floor(local / columns) < Math.floor((count - 1) / columns))
                selectMember(start + Math.min(local + columns, count - 1));
        } else if (key === Qt.Key_Left) {
            if (local % columns) selectMember(selected - 1);
            else flip(page - 1);
        } else if (key === Qt.Key_Right) {
            if (local % columns < columns - 1 && local + 1 < count) selectMember(selected + 1);
            else flip(page + 1);
        }
    }
    function scroll(wheel) {
        if (Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y))
            flip(page + (wheel.angleDelta.x < 0 ? 1 : -1));
        else navigate(wheel.angleDelta.y < 0 ? Qt.Key_Down : Qt.Key_Up);
        wheel.accepted = true;
    }
    onMembersChanged: {
        syncSlots();
        if (editing && !members.some(function (a) { return a.id === editingId; })) finishEditing();
        if (!shown) return;
        if (!members.length) { shown = false; return; }
        if (selected >= members.length) selected = members.length - 1;
        var lastPage = Math.floor((members.length - 1) / capacity);
        if (page > lastPage) {
            slide.stop();
            page = lastPage; slide.value = page;
        }
    }
    function finishRelease() {
        if (shown || !waitingForRelease) return;
        var tile = tileAt(selected);
        if (tile && Math.abs(tile.scale - 1) > 0.00001) return;
        if (selected < 0 && titleLight.running) return;
        // The home tile may still have been gaining focus when the folder was opened.
        if (expansion === 1) readHomeTile();
        motion.animateFolder(0, Motion.closing, 0);
        waitingForRelease = false;
    }
    onShownChanged: {
        if (shown) {
            waitingForRelease = false;
            motion.animateFolder(1, Motion.opening, editNameOnOpen ? 350 : 175);
        } else {
            editNameOnOpen = false;
            finishEditing();
            motion.stop(); waitingForRelease = true; membersFocused = false;
            Qt.callLater(finishRelease);
        }
    }
    FolderTransition {
        id: motion
        property real initialCoverage: 0
        readonly property real coverage: {
            if (goal === initial) return goal;
            var t = Math.min(1, Math.max(0, (value - initial) / (goal - initial)));
            if (goal === 1) return 1 - (1 - initialCoverage) * Math.pow(1 - Math.sqrt(t), 8);
            return initialCoverage * (1 - Math.pow(t, 12));
        }
        function animateFolder(to, curve, hold) {
            initialCoverage = coverage;
            travel(value, to, curve, 0, hold);
        }
        onFinished: {
            if (grid.shown && grid.editNameOnOpen) {
                grid.renameRequested();
                grid.editNameOnOpen = false;
            }
            grid.membersFocused = grid.shown;
        }
    }
    FolderTransition { id: slide }
    TimedBlend { id: menuShade; active: grid.menuMember !== ""; inMs: 150; outMs: 180 }
    Item {
        id: stage
        // Move this visual subtree out of the tile's transform for the duration of the zoom.
        parent: grid.blocking && grid.overlay ? grid.overlay : grid
        anchors.fill: parent
        enabled: grid.blocking
    }
    Loader {
        id: frost
        parent: stage; z: -2
        anchors.fill: parent; active: grid.blocking
        // The mixer and both samplers must have the same lifetime. Otherwise
        // closing a folder detaches its textures from a still-live shader.
        sourceComponent: ShaderEffect {
            MaterialBlur {
                id: folderBlur
                anchors.fill: parent; visible: false
                scene: grid.backgroundItem
                BlurPass {
                    id: detailPass; up: true; inputTexture: folderBlur.coarseTexture
                    textureSize: folderBlur.level(8); spread: folderBlur.spread
                }
            }
            visible: opacity > 0
            // Lose the letter strokes early, then broaden and tint the blur with the panel's travel.
            opacity: Math.max(motion.coverage, grid.expansion)
            property real finish: opacity > 0 ? grid.expansion / opacity : 0
            property variant detail: detailPass
            property variant full: folderBlur.texture
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D detail;
                uniform sampler2D full;
                uniform lowp float finish;
                uniform lowp float qt_Opacity;
                void main() {
                    lowp vec4 color = texture2D(full, qt_TexCoord0);
                    if (finish < 1.0) color = mix(texture2D(detail, qt_TexCoord0), color, finish);
                    gl_FragColor = color * qt_Opacity;
                }"
        }
    }
    Rectangle { parent: stage; z: -1; anchors.fill: parent; color: 'black'; opacity: 0.24 * menuShade.progress }
    MouseArea {
        parent: stage
        anchors.fill: parent; onClicked: { if (grid.editing) grid.finishEditing(); else grid.shown = false; }
        onWheel: grid.scroll(wheel)
    }
    Rectangle {
        id: panel
        parent: stage; z: 1
        readonly property real openWidth: 1220
        readonly property real openHeight: 768
        width: Layout.between(Layout.tileWidth * grid.startScale, openWidth, grid.expansion)
        height: Layout.between(Layout.tileHeight * grid.startScale, openHeight, grid.expansion)
        radius: Layout.between(28 * grid.startScale, 42, grid.expansion)
        color: Qt.rgba(Styles.folder.panelTone, Styles.folder.panelTone, Styles.folder.panelTone, (Accessibility.opaque ? 1 : Accessibility.contrast ? .66 : Styles.folder.panelOpacity) * grid.expansion)
        antialiasing: true
        x: (grid.blocking ? Layout.between(grid.origin.x, stage.width / 2, grid.expansion) : stage.width / 2) - width / 2
        y: (grid.blocking ? Layout.between(grid.origin.y, stage.height / 2, grid.expansion) : stage.height / 2) - height / 2
        MouseArea { anchors.fill: parent }
        // Deep folders outlive the shared blur pass when returning to the Dock.
        // Release their sampler with its texture, even while the tile is offscreen.
        Loader {
            anchors.fill: parent
            active: !!grid.thumbnailBackdrop
            opacity: 1 - grid.expansion
            sourceComponent: ShaderEffect {
                property variant backdrop: grid.thumbnailBackdrop
                property size sceneSize: grid.backdropSize
                property size px: Qt.size(width, height)
                property point center: grid.blocking ? Qt.point(panel.x + width / 2, panel.y + height / 2)
                    : grid.homeTile ? Qt.point(grid.homeTile.x + grid.homeTile.width / 2, grid.homeTile.y + grid.homeTile.height / 2) : Qt.point(0, 0)
                property real tileScale: !grid.blocking && grid.homeTile ? grid.homeTile.scale : 1
                property real corner: panel.radius
                property real tint: Styles.folder.tileLift + Styles.folder.focusLift * grid.homeLight
                readonly property real tileAlpha: Styles.folder.tileOpacity
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D backdrop;
                    uniform highp vec2 sceneSize;
                    uniform highp vec2 px;
                    uniform highp vec2 center;
                    uniform highp float tileScale;
                    uniform highp float corner;
                    uniform lowp float tint;
                    uniform lowp float tileAlpha;
                    uniform lowp float qt_Opacity;
                    void main() {
                        highp vec2 p = (qt_TexCoord0 - 0.5) * px;
                        highp vec2 q = abs(p) - (px * 0.5 - corner);
                        highp float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
                        lowp vec3 base = texture2D(backdrop, (center + tileScale*p) / sceneSize).rgb;
                        lowp vec3 glass = mix(base, vec3(1.0), tint);
                        lowp float a = tileAlpha * clamp(0.5 - d, 0.0, 1.0) * qt_Opacity;
                        gl_FragColor = vec4(glass * a, a);
                    }"
            }
        }
        Loader {
            id: panelRim
            anchors.fill: parent; active: grid.glassEdges && !!frost.item && grid.expansion > 0
            opacity: grid.expansion
            sourceComponent: GlassRim {
                backdrop: frost.item ? frost.item.full : null
                sceneSize: Qt.size(stage.width, stage.height); origin: Qt.point(panel.x, panel.y)
                corner: panel.radius; fill: panel.color
            }
        }
        Rectangle {
            id: titlePill
            parent: grid.overlay || stage; z: 2
            readonly property bool highlighted: grid.membersFocused && grid.selected < 0 && !grid.suspendFocus
            onHighlightedChanged: titleLight.travel(titleLight.value, highlighted ? 1 : 0, highlighted ? Motion.titleGain : Motion.titleLoss, 0, 0)
            FolderTransition { id: titleLight; onFinished: grid.finishRelease() }
            anchors.horizontalCenter: parent.horizontalCenter
            y: (parent.height - panel.openHeight) / 2 - height - 26
            height: 101; width: Math.min(1110, heading.implicitWidth + 100)
            scale: 1 + 0.021 * titleLight.value
            radius: height / 2; antialiasing: true
            readonly property real tone: Styles.folderTitle.tone + Styles.folderTitle.focusGain * titleLight.value
            color: Qt.rgba(tone, tone, tone, Accessibility.opaque ? 1 : Styles.folderTitle.opacity + Styles.folderTitle.focusOpacityGain * titleLight.value)
            opacity: grid.expansion
            visible: grid.blocking && opacity > 0
            Loader {
                anchors.fill: parent; active: panelRim.active
                sourceComponent: GlassRim {
                    backdrop: frost.item ? frost.item.full : null
                    sceneSize: Qt.size(stage.width, stage.height); surfaceScale: titlePill.scale
                    origin: Qt.point(titlePill.x + width * (1 - surfaceScale) / 2,
                                     titlePill.y + height * (1 - surfaceScale) / 2)
                    corner: titlePill.radius; fill: titlePill.color
                }
            }
            UiText {
                id: heading; anchors.centerIn: parent; width: Math.min(980, implicitWidth)
                text: grid.folder ? grid.folder.name : ''; elide: Text.ElideRight
                color: Qt.rgba(0.95 - 0.84 * titleLight.value, 0.96 - 0.81 * titleLight.value, 0.98 - 0.78 * titleLight.value, 1)
                font: Style.face(49, Font.Bold)
            }
            MouseArea {
                anchors.fill: parent; enabled: grid.canNavigate && !grid.editing && !grid.inputBlocked
                onClicked: {
                    if (grid.selected >= 0) grid.headingReturn = grid.selected;
                    grid.selected = -1; grid.renameRequested();
                }
            }
        }
        MouseArea {
            id: viewport
            anchors.fill: parent; clip: true
            drag.target: grid.canNavigate && !grid.editing && !grid.inputBlocked && grid.pageCount > 1 ? swipe : null
            drag.filterChildren: true; drag.axis: Drag.XAxis
            drag.minimumX: grid.page < grid.pageCount - 1 ? -width : 0
            drag.maximumX: grid.page > 0 ? width : 0
            onWheel: grid.scroll(wheel)
            function endSwipe(cancelled) {
                if (!swipe.x) return;
                var fraction = swipe.x / width;
                slide.value = grid.page - fraction;
                swipe.x = 0;
                if (!cancelled && Math.abs(fraction) >= 0.10) grid.flip(grid.page + (fraction < 0 ? 1 : -1));
                else slide.travel(slide.value, grid.page, Motion.paging, 0, 0);
            }
            onReleased: endSwipe(false)
            onCanceled: endSwipe(true)
            Item { id: swipe }
            Item {
                x: -grid.pagePosition * viewport.width + swipe.x
                width: viewport.width * grid.pageCount; height: viewport.height
                Repeater {
                    id: slots
                    // During Welcome, count can already match the model while
                    // itemAt() is still null. Observe delegate creation as well.
                    property int instantiated: 0
                    onItemAdded: ++instantiated
                    onItemRemoved: --instantiated
                    model: slotModel
                    delegate: Loader {
                        id: slot
                        readonly property int sheet: Math.floor(index / grid.capacity)
                        readonly property int cell: index % grid.capacity
                        readonly property int memberIndex: index
                        readonly property var member: grid.memberById[aid] || ({id: aid})
                        active: sheet === 0 || ((grid.membersFocused || grid.page > 0) && Math.abs(sheet - grid.pagePosition) <= 1)
                        opacity: grid.thumbnailMix > 0 ? (sheet === 0 ? grid.thumbnailMix : 1 - grid.thumbnailMix) : 1
                        width: Layout.tileWidth; height: Layout.tileHeight
                        property real column: cell % grid.columns
                        property real row: Math.floor(cell / grid.columns)
                        property real layoutSheet: sheet
                        readonly property bool animateCells: grid.editing || grid.reflowing
                        Behavior on column { enabled: slot.animateCells; ReorderAnimation {} }
                        Behavior on row { enabled: slot.animateCells; ReorderAnimation {} }
                        Behavior on layoutSheet { enabled: slot.animateCells; ReorderAnimation {} }
                        scale: Layout.between(Layout.miniWidth / width * grid.startScale, 1, grid.expansion)
                        x: (sheet === 0 && grid.thumbnailMix > 0 ? grid.pagePosition : layoutSheet) * viewport.width - width / 2 + Layout.between(
                               (Layout.insetX + column * Layout.columnPitch + Layout.miniWidth / 2) * grid.startScale,
                               panel.openWidth / 2 + (column - 1) * 400, grid.expansion)
                        y: -height / 2 + Layout.between(
                               (Layout.insetY + row * Layout.rowPitch + Layout.miniHeight / 2) * grid.startScale,
                               122 + row * 241, grid.expansion)
                        z: grid.selected === index ? 1 : 0
                        sourceComponent: Tile {
                            id: memberTile
                            transitionOpacity: grid.hiddenTile === memberTile ? grid.landingInk : 1
                            app: slot.member; inGrid: true; labelWidth: 344
                            departing: !!grid.fadingRemovals[aid] || grid.leavingId === aid
                            enabled: !departing
                            appearOnInsert: grid.arrivingId === aid
                            focused: grid.canNavigate && !grid.suspendFocus && !viewport.drag.active && grid.selected === slot.memberIndex
                            editing: grid.editingId !== '' && grid.editingId === app.id
                            menuSelected: grid.menuMember === app.id
                            holding: focused && grid.holding && !grid.editing
                            onScaleChanged: if (grid.waitingForRelease) grid.finishRelease()
                            MouseArea {
                                anchors.fill: parent; enabled: grid.canNavigate && slot.sheet === grid.page
                                pressAndHoldInterval: grid.holdInterval
                                onPressed: grid.pointerHeld()
                                onReleased: grid.pointerReleased()
                                onCanceled: grid.pointerReleased()
                                hoverEnabled: enabled
                                property point last: Qt.point(-1, -1)
                                onEntered: last = mapToItem(null, mouseX, mouseY)
                                onPositionChanged: {
                                    var point = mapToItem(null, mouse.x, mouse.y);
                                    if (!grid.inputBlocked && !grid.editing && last.x >= 0 && (last.x !== point.x || last.y !== point.y)) grid.selected = slot.memberIndex;
                                    last = point;
                                }
                                onExited: last = Qt.point(-1, -1)
                                onClicked: if (!grid.inputBlocked) { grid.selectMember(slot.memberIndex); grid.activate(); }
                                onPressAndHold: if (!grid.editing && !grid.inputBlocked) { grid.selected = slot.memberIndex; grid.menuRequested(); }
                            }
                        }
                    }
                }
                Rectangle {
                    z: 0.5; x: grid.pagePosition * viewport.width
                    width: viewport.width; height: viewport.height; radius: panel.radius
                    color: 'black'; opacity: 0.26 * menuShade.progress
                }
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 2
            visible: grid.pageCount > 1; opacity: grid.expansion
            enabled: grid.canNavigate && !grid.inputBlocked
            Repeater {
                model: grid.pageCount
                Item {
                    width: 21; height: 36
                    Rectangle {
                        anchors.centerIn: parent; width: 10; height: width; radius: width / 2
                        color: 'white'; antialiasing: true
                        opacity: 0.45 + 0.55 * dotLight.progress
                        TimedBlend { id: dotLight; active: index === grid.page; inMs: 16; outMs: 235 }
                    }
                    MouseArea { anchors.fill: parent; onClicked: grid.flip(index) }
                }
            }
        }
        TileLight {
            anchors.fill: parent; radius: panel.radius
            lit: grid.homeLight
            opacity: 1 - grid.expansion
            visible: opacity > 0
        }
    }
}
