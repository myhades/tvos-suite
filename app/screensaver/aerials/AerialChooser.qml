import QtQuick 2.9
import "../../design/materials"
import "../../design/focus"
import "../../ui"
import "../../design/motion/Curves.js" as Motion

Item {
    id: chooser
    property var library
    property var theme
    property bool opened: false
    readonly property bool blocking: opened || phase > 0
    property bool inGrid: false
    property int category: 0
    property int cardIndex: 0
    property int heldCard: -1
    property real phase: opened ? 1 : 0
    // Photo landmarks and grid edges during Choose Aerials on the 27.2 simulator.
    readonly property var photoTravel: Motion.timingForSamples(
        [0, 30, 70, 110, 150, 190, 280, 360, 440, 480], [0, .02, .08, .20, .30, .46, .75, .90, .98, 1])
    readonly property var photoFade: Motion.timingForSamples(
        [0, 30, 70, 110, 150, 190, 300, 480], [0, .04, .15, .35, .49, .65, .96, 1])
    readonly property var gridTravel: Motion.timingForSamples(
        [0, 80, 160, 270, 350, 430, 480], [0, .12, .50, .87, .96, .998, 1])
    readonly property real departure: Motion.progressAt(photoFade, phase)
    readonly property real travel: Motion.progressAt(photoTravel, phase)
    readonly property real reveal: Motion.progressAt(gridTravel, phase)
    readonly property var categories: ['', 'Cities', 'Space', 'Landscapes', 'Underwater']
    readonly property var labels: ['Downloaded Aerials', 'Cityscape', 'Earth', 'Landscape', 'Underwater']
    property var assets: []
    // Measured third-row scroll on the 1080p simulator. About two thirds of a row in 0.2 s.
    readonly property var scrollTiming: Motion.timingForSamples(
        [0, 44, 95, 149, 215, 283, 397, 500, 630, 790, 920],
        [0, .16, .39, .56, .71, .81, .91, .952, .979, .994, 1])
    signal dismissed()
    visible: blocking
    opacity: reveal
    layer.enabled: reveal > 0 && reveal < 1
    Behavior on phase { NumberAnimation { duration: 480; easing.type: Easing.Linear } }

    function show() {
        category = Object.keys(library.installed).length || library.downloads.length ? 0 : 1;
        inGrid = false;
        opened = true;
        library.requestedGroups = {};
        library.loadCatalog();
        refreshAssets(true);
    }
    function close() {
        if (!opened) return;
        heldCard = -1;
        opened = false;
        dismissed();
    }
    function resetGrid() {
        scrolling.stop();
        grid.cancelFlick();
        cardIndex = 0;
        heldCard = -1;
        grid.positionViewAtBeginning();
    }
    function changeCategory(index) {
        if (index < 0 || index >= categories.length || category === index) return;
        category = index;
        refreshAssets(true);
    }
    function refreshAssets(reset) {
        if (!opened) return;
        var group = categories[category];
        var entries = library.catalog.filter(function(item) {
            return group ? item.group === group && !library.installed[item.id] :
                           !!library.installed[item.id] || library.downloads.indexOf(item.id) >= 0;
        });
        if (group) library.thumbnails(group);
        else entries.forEach(function(item) { library.thumbnails(item.group); });
        if (reset) {
            assets = entries;
            resetGrid();
            return;
        }
        // Starting a download changes the badges in place. Only a completed
        // download moves a card out of its catalogue category.
        if (entries.length === assets.length && entries.every(function(item, index) {
            return item.id === assets[index].id;
        })) return;
        var focused = assets[cardIndex];
        var next = focused ? entries.indexOf(focused) : -1;
        var offset = grid.contentY - grid.originY;
        scrolling.stop();
        heldCard = -1;
        assets = entries;
        cardIndex = next >= 0 ? next : Math.max(0, Math.min(cardIndex, entries.length - 1));
        if (!entries.length) inGrid = false;
        grid.forceLayout();
        grid.contentY = grid.originY + Math.max(0, Math.min(grid.contentHeight - grid.height, offset));
        if (inGrid) focusCard(cardIndex, true);
    }
    Connections { target: chooser.library; onChanged: chooser.refreshAssets(false) }
    function focusCard(index, follow) {
        if (index < 0 || index >= assets.length) return;
        if (index !== cardIndex) heldCard = -1;
        inGrid = true;
        cardIndex = index;
        if (!follow) return;
        var rowY = Math.floor(index / 3) * grid.cellHeight;
        // On reversal, let focus move through the visible rows before scrolling again.
        var offset = grid.contentY - grid.originY;
        var goal = Math.max(rowY - grid.cellHeight, Math.min(offset, rowY - 110));
        goal = grid.originY + Math.max(0, Math.min(Math.max(0, grid.contentHeight - grid.height), goal));
        if (scrolling.running && scrolling.to === goal) return;
        scrolling.stop();
        grid.cancelFlick();
        if (Math.abs(grid.contentY - goal) > 0.5) { scrolling.to = goal; scrolling.start(); }
    }
    function activate(index) {
        var item = assets[index];
        if (!item) return;
        if (library.installed[item.id]) library.toggleIncluded(item.id);
        else if (library.downloads.indexOf(item.id) >= 0) library.cancel(item.id);
        else library.fetch(item.id);
    }
    function release() {
        var index = heldCard;
        heldCard = -1;
        if (opened && inGrid && index >= 0 && index === cardIndex) activate(index);
    }
    function key(code, back, okay, repeat) {
        if (!opened) return;
        if (back) { if (!repeat) close(); return; }
        if (!inGrid) {
            if (code === Qt.Key_Down || code === Qt.Key_Up) changeCategory(category + (code === Qt.Key_Down ? 1 : -1));
            else if ((code === Qt.Key_Right || okay) && assets.length) focusCard(cardIndex, true);
            return;
        }
        if (okay) { if (!repeat) heldCard = cardIndex; return; }
        var col = cardIndex % 3;
        if (code === Qt.Key_Left && !col) { heldCard = -1; inGrid = false; return; }
        var next = cardIndex;
        if (code === Qt.Key_Left) next--;
        else if (code === Qt.Key_Right && col < 2) next++;
        else if (code === Qt.Key_Up) next -= 3;
        else if (code === Qt.Key_Down && Math.floor(cardIndex / 3) + 1 < Math.ceil(assets.length / 3))
            next = Math.min(assets.length - 1, cardIndex + 3);
        if (next !== cardIndex) focusCard(next, true);
    }
    function pointerMoved(area, mouse) {
        var point = area.mapToItem(null, mouse.x, mouse.y);
        var last = theme.lastPointer;
        if (Math.abs(point.x - last.x) < 0.5 && Math.abs(point.y - last.y) < 0.5) return false;
        theme.lastPointer = point;
        return opened;
    }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: if (mouse.button === Qt.RightButton) chooser.close() }
    Item {
        anchors.fill: parent
        transform: Translate { x: 200 * (1 - chooser.reveal) }
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter; y: 56
            text: Ui.text('Choose Aerials')
            font.pixelSize: 58; font.weight: Font.Bold; color: chooser.theme.titleColor
        }
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter; y: 141; width: 950
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: Ui.text('The screen saver rotates through the aerials you include.')
            font.pixelSize: 29; font.weight: Font.Medium; color: chooser.theme.noteColor
        }
        Column {
            x: 75; y: 285; spacing: 6
            Repeater {
                model: chooser.labels
                Item {
                    id: tab
                    width: 300; height: 66
                    readonly property bool selected: index === chooser.category
                    readonly property bool highlighted: selected && !chooser.inGrid
                    z: highlighted ? 2 : shadowLevel > 0 ? 1 : 0
                    property real shadowLevel: highlighted ? 1 : selected ? .72 : 0
                    Behavior on shadowLevel { NumberAnimation { duration:105; easing.type:Easing.OutQuad } }
                    readonly property real fill: tabMotion.fill
                    readonly property real outset: tabMotion.outset
                    SettingsRowMotion { id: tabMotion; highlighted: tab.highlighted }
                    Shadow {
                        x: -tab.outset - blur; y: -tab.outset - blur + dy
                        shapeW: tab.width + 2 * tab.outset; shapeH: tab.height + 2 * tab.outset
                        radius: shapeH / 2; blur: 62; dy: 22.5; strength: 0.31
                        opacity: tab.shadowLevel; visible: opacity > 0
                    }
                    Rectangle {
                        x: -tab.outset; y: -tab.outset; width: tab.width + 2*tab.outset; height: tab.height + 2*tab.outset
                        radius: height/2; antialiasing: true
                        color: Qt.tint(tab.selected ? Qt.tint(chooser.theme.baseColor,
                            chooser.theme.light ? '#99ffffff' : '#36ffffff') : 'transparent', Qt.rgba(1,1,1,tab.fill))
                    }
                    UiText {
                        anchors.verticalCenter: parent.verticalCenter; x: 27 - tab.outset * 0.75
                        width: tab.width - 2 * x; elide: Text.ElideRight
                        font.pixelSize: 25; font.weight: Font.DemiBold
                        color: tab.highlighted ? 'black' : chooser.theme.labelColor
                        text: Ui.text(modelData)
                    }
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: chooser.theme.pointerEnabled
                        onPositionChanged: if (chooser.pointerMoved(this,mouse)) { chooser.inGrid=false; chooser.changeCategory(index); }
                        onClicked: { chooser.inGrid=false; chooser.changeCategory(index); }
                    }
                }
            }
        }
        GridView {
            id: grid
            readonly property int shadowBleed: 90
            x: 452 - shadowBleed; y: 220; width: 1438 + shadowBleed; height: parent.height - y
            clip: true
            cellWidth: 475; cellHeight: 364
            currentIndex: -1; keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            onMovementStarted: scrolling.stop()
            model: chooser.blocking ? chooser.assets : 0
            NumberAnimation {
                id: scrolling; target: grid; property: 'contentY'
                duration: chooser.scrollTiming.duration
                easing.type: Easing.Bezier; easing.bezierCurve: chooser.scrollTiming.curve
            }
            delegate: Item {
                width: grid.cellWidth; height: grid.cellHeight
                z: card.focused ? 1 : 0
                AerialCard {
                    id: card
                    x: 28 + grid.shadowBleed; y: 65
                    theme: chooser.theme
                    focused: chooser.inGrid && index === chooser.cardIndex
                    pressed: focused && (chooser.heldCard === index || pointer.pressed)
                    thumbnail: chooser.library.thumbnail(modelData.id)
                    caption: chooser.library.title(modelData)
                    omitted: !!chooser.library.installed[modelData.id] && !chooser.library.isIncluded(modelData.id)
                    downloading: !chooser.library.installed[modelData.id] &&
                                 chooser.library.downloads.indexOf(modelData.id) >= 0
                    MouseArea {
                        id: pointer
                        anchors.fill: parent; anchors.bottomMargin: -55
                        hoverEnabled: chooser.theme.pointerEnabled
                        onPositionChanged: if (chooser.pointerMoved(this, mouse)) chooser.focusCard(index, false)
                        onPressed: chooser.focusCard(index, false)
                        onClicked: chooser.activate(index)
                    }
                }
            }
        }
        UiText {
            anchors.centerIn: grid
            visible: !chooser.category && !chooser.assets.length
            text: Ui.text('No Downloaded Aerials')
            font.pixelSize: 32
            color: chooser.theme.noteColor
        }
        // Fade into the same solid settings surface without rasterizing the cards and their text into a second layer.
        Repeater {
            model: 2
            Rectangle {
                readonly property bool topEdge: index === 0
                readonly property real hidden: topEdge ? grid.contentY - grid.originY :
                    grid.contentHeight - grid.height - grid.contentY + grid.originY
                x: grid.x; width: grid.width; height: Math.max(0, Math.min(topEdge ? 90 : 56, hidden))
                y: topEdge ? grid.y : grid.y + grid.height - height
                // The third row remains visible all the way to the screen edge at the initial scroll position.
                opacity: topEdge ? 1 : Math.max(0, Math.min(1, (grid.contentY - grid.originY) / 90)) * 0.55
                visible: height > 0
                readonly property color clear: Qt.rgba(chooser.theme.baseColor.r, chooser.theme.baseColor.g, chooser.theme.baseColor.b, 0)
                gradient: Gradient {
                    GradientStop { position: 0; color: topEdge ? chooser.theme.baseColor : clear }
                    GradientStop { position: 1; color: topEdge ? clear : chooser.theme.baseColor }
                }
            }
        }
    }
}
