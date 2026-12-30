import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/BackdropRegion.js" as Region
import "../design/materials"
import "../ui"
import "../design/focus"
import "../design/motion/Curves.js" as Curves
import "CameraMotion.js" as Motion
import "../shelf/ShelfMotion.js" as ShelfMotion

Item {
    id: viewer
    property Item center
    property Item preparedStill
    property bool fromDoorbell: false
    property real focusScale: 1
    property point tileOrigin
    property real tileWidth
    property real tileOpacity
    property url imageSource
    property string mode: "tile"
    property string layout: "tile"
    property int action: 0
    property real travel: 1
    property rect departure
    property bool returningFromPin: false
    property real initialChrome: 0
    property real initialGrid: 0
    property var pinStill: null
    property var outgoingStill: null
    property string outgoingSource: ""
    property int oldIndex: 0
    property int waitingStep: 0
    property int snapshotTicket: 0
    property int turnDirection: 0
    property real turnProgress: 1
    property real turnBadgeOpacity: 1
    property var outgoingBadges: null
    function step(direction) {
        if (expanded || turn.running && turnProgress < .82 || waitingStep || center.cameraChoices < 2) return;
        waitingStep = direction;
        var ticket = ++snapshotTicket;
        stillDeadline.restart();
        if (!frame.snapshot(function(still) {
            if (viewer.waitingStep && viewer.snapshotTicket === ticket) viewer.beginTurn(still);
        })) beginTurn(null);
    }
    function beginTurn(still) {
        stillDeadline.stop();
        var direction = waitingStep;
        waitingStep = 0;
        if (!direction || !center.opened || center.page !== "home") return;
        oldIndex = center.cameraIndex;
        turn.initialOpacity = turnBadgeOpacity;
        outgoingBadges = turnBadgeOpacity > 0 ? frame.currentBadges() : null;
        outgoingStill = still;
        outgoingSource = imageSource.toString();
        turnDirection = direction;
        turnProgress = 0;
        center.cameraStep(direction);
        turn.started = Date.now();
        turn.restart();
    }
    Timer { id: stillDeadline; interval: 180; onTriggered: viewer.beginTurn(null) }
    Timer {
        id: turn; interval: 8; repeat: true
        property double started: 0
        property real initialOpacity: 1
        onTriggered: {
            var timing = ShelfMotion.manualPage;
            var elapsed = Date.now() - started;
            viewer.turnProgress = Curves.progressAt(timing, elapsed/timing.duration);
            viewer.turnBadgeOpacity = Motion.badgeVisibility(elapsed, initialOpacity);
            if (viewer.outgoingBadges && elapsed >= Motion.badgeExit.duration) viewer.outgoingBadges = null;
            if (viewer.turnProgress >= 1) {
                stop();
                viewer.turnDirection = 0;
                viewer.outgoingStill = null;
                viewer.outgoingSource = "";
            }
        }
    }
    readonly property int cameraCount: center ? center.cameraChoices : 0
    readonly property int columns: cameraCount > 4 ? 3 : 2
    property int gridIndex: 0
    onCameraCountChanged: gridIndex=Math.min(gridIndex,Math.max(0,cameraCount-1))
    readonly property var host: center.cameraHost
    readonly property bool inGrid: layout==="grid" || gridBackdrop>0
    readonly property Item currentSlot: center.cameraIndex < slots.count ? slots.itemAt(center.cameraIndex) : null
    readonly property rect gridTarget: currentSlot ? currentSlot.bounds :
        Motion.gridRect(width,height,center.cameraIndex,columns,1)
    function highlight(index) {
        if (index < 0 || index >= center.cameraChoices || flight.running) return;
        if (gridIndex !== index && host) host.cameraFocusSound((index % columns + .5)/columns);
        gridIndex = index;
    }
    function offlineAt(index) {
        var feed = center.gridFeed(index);
        return !!feed && feed.offline === true;
    }
    function choose(index) {
        if (flight.running || mode!=="grid" || index >= center.cameraChoices) return;
        highlight(index);
        if (offlineAt(index)) return;
        if (index !== center.cameraIndex) center.cameraStep(index-center.cameraIndex);
        // A camera with no nearby accessories has one fewer button.
        action=hasAccessories ? 1 : 0;
        transition("full",Motion.enlargeGrid);
    }
    function focusButton(index) {
        if (index === action || mode !== "full" || flight.running) return;
        action=index;
        if (host) host.cameraFocusSound(.84);
    }
    readonly property rect tile: Qt.rect(tileOrigin.x,tileOrigin.y,tileWidth,tileWidth*9/16)
    readonly property rect destination: layout==="tile" ? tile : layout==="pip" ? Motion.pinRect(width,height,center.pinCorner) :
        layout==="grid" ? gridTarget : Qt.rect(0,0,width,height)
    readonly property rect surface: travel===1 ? destination : Qt.rect(
        Motion.mix(departure.x,destination.x,travel), Motion.mix(departure.y,destination.y,travel),
        Motion.mix(departure.width,destination.width,travel), Motion.mix(departure.height,destination.height,travel))
    readonly property real chrome: Motion.mix(initialChrome,layout==="full" ? 1 : 0,travel)
    readonly property real gridBackdrop: Motion.mix(initialGrid,layout==="grid" ? 1 : 0,travel)
    // Keep ownership through the final resize, including the frame that starts the return.
    readonly property bool expanded: mode!=="tile" || travel<1
    readonly property real panelVisibility: layout==="tile" ? (flight.running ? travel : 1) :
        layout==="full" && !returningFromPin && initialChrome===0 && initialGrid===0 && flight.running ? Math.max(0,1-travel*5) : 0
    readonly property bool hasAccessories: center.cameraAccessories.length > 0
    readonly property var actions: {
        var items = [];
        if (hasAccessories) items.push({name:"Nearby Accessories", glyph:"camera-accessories"});
        items.push({name:"All Cameras", glyph:"camera-grid"});
        if (center.canPinCamera) items.push({name:"Picture in Picture", glyph:"camera-pip"});
        return items;
    }
    onActionsChanged: {
        action = Math.min(action, actions.length - 1);
        if (!hasAccessories && mode === "accessories") mode = "full";
    }
    function transition(target, path, requestedAt, origin) {
        var started=requestedAt || Date.now(), current=origin || surface, oldChrome=origin ? 0 : chrome, oldGrid=origin ? 0 : gridBackdrop;
        flight.stop();
        departure=current; initialChrome=oldChrome; initialGrid=oldGrid;
        returningFromPin=!!origin;
        travel=0; mode=target; layout=target;
        flight.path=path; flight.started=started; flight.elapsed=0; flight.start();
    }
    function open() {
        if (frame.offline || waitingStep) return;
        action=0; transition("full",Motion.expand);
        center.cameraOpened();
    }
    function openFromPin(origin) {
        action=0; transition("full",Motion.expand,0,origin);
        center.cameraOpened();
    }
    function close() {
        pinLeadIn.stop();
        if (layout!=="tile" && mode!=="pinned") transition("tile",Motion.contract);
    }
    // The pinned view owns its copy of the still after the handoff.
    function resetSession() {
        ++snapshotTicket;
        stillDeadline.stop(); turn.stop(); pinLeadIn.stop(); flight.stop();
        waitingStep=0; turnDirection=0; turnProgress=1; turnBadgeOpacity=1;
        outgoingStill=null; outgoingSource=""; outgoingBadges=null; pinStill=null;
        returningFromPin=false; action=0; gridIndex=0;
        mode="tile"; layout="tile"; travel=1; initialChrome=0; initialGrid=0;
    }
    function selectAction(index) {
        if (flight.running || index < 0 || index >= actions.length) return;
        action=index;
        if (actions[index].glyph === "camera-accessories") {
            accessories.reset();
            mode="accessories";
        }
        else if (actions[index].glyph === "camera-grid") {
            gridIndex=center.cameraIndex;
            transition("grid",Motion.shrinkGrid);
        }
        else {
            pinLeadIn.due=Date.now()+417;
            mode="pinHandoff"; pinStill=null;
            if (frame.streaming && viewer.center.sampledBackground) frame.snapshot(function(still) {
                if (viewer.mode==="pinHandoff" || viewer.mode==="pip") viewer.pinStill=still;
            });
            pinLeadIn.restart();
        }
    }
    function navigate(key, back, okay, repeat) {
        if (mode==="pinHandoff") {
            if (back && !repeat) { pinLeadIn.stop(); mode="full"; }
            return;
        }
        if (mode==="tile" || mode==="pip" || mode==="pinned") return;
        if (back && !repeat) {
            if (mode==="full") close();
            else if (mode==="grid") {
                if (frame.offline) close();
                else transition("full",Motion.enlargeGrid);
            }
            else mode="full";
        } else if (okay && !repeat && !flight.running) {
            if (mode==="grid") choose(gridIndex);
            else if (mode==="accessories") {
                accessories.activate();
            }
            else selectAction(action);
        } else if (mode==="grid") {
            if (key===Qt.Key_Left && gridIndex%columns) highlight(gridIndex-1);
            else if (key===Qt.Key_Right && gridIndex%columns < columns-1) highlight(gridIndex+1);
            else if (key===Qt.Key_Up) highlight(gridIndex-columns);
            else if (key===Qt.Key_Down && (Math.floor(gridIndex/columns)+1)*columns < center.cameraChoices)
                highlight(Math.min(gridIndex+columns,center.cameraChoices-1));
        } else if (mode==="accessories") {
            if (key===Qt.Key_Left) accessories.move(-1);
            else if (key===Qt.Key_Right) accessories.move(1);
            else if (key===Qt.Key_Down) mode="full";
        } else if (mode==="full" && !flight.running) {
            if (key===Qt.Key_Left) focusButton(Math.max(0,action-1));
            else if (key===Qt.Key_Right) focusButton(Math.min(actions.length-1,action+1));
        }
    }
    Timer {
        // The buttons clear at 7:02.54; the camera holds its geometry until
        // 7:02.96. Decoder playback continues throughout the handoff.
        id: pinLeadIn; interval:8; repeat:true
        property double due:0
        onTriggered: {
            if (viewer.mode!=="pinHandoff") { stop(); return; }
            if (Date.now()>=due) {
                stop(); viewer.transition("pip",Motion.pin,due);
            }
        }
    }
    Timer {
        id: flight
        interval:8; repeat:true
        property var path: Motion.expand
        property double started:0
        property real elapsed:0
        onTriggered: {
            elapsed=Date.now()-started;
            viewer.travel=Curves.progressAt(path, elapsed / path.duration);
            if (elapsed>=path.duration) {
                stop();
                if (viewer.mode==="pip") {
                    viewer.mode="pinned"; viewer.center.pinRequested(viewer.pinStill);
                }
            }
        }
    }
    opacity: expanded ? 1 : tileOpacity
    visible: opacity>0 && mode!=="pinned"
    MouseArea { anchors.fill: parent; enabled: viewer.expanded }

    // Keep the Home image fixed behind the moving viewport. Portrait feeds let
    // it show through on either side; the same material backs the camera grid.
    Item {
        id: frostBounds
        readonly property bool fullGrid: viewer.inGrid
        x: fullGrid ? 0 : viewer.surface.x
        y: fullGrid ? 0 : viewer.surface.y
        width: fullGrid ? viewer.width : viewer.surface.width
        height: fullGrid ? viewer.height : viewer.surface.height
        clip: true
        opacity: fullGrid && viewer.layout==="tile" ? viewer.gridBackdrop : Math.min(1,(viewer.chrome+viewer.gridBackdrop)*2)
        // Avoid exposing a rectangular backdrop around an opaque, rounded frame.
        visible: opacity > 0 && (fullGrid || frame.needsBackdrop)
        Loader {
            active: !Accessibility.opaque && (!!viewer.center.cameraBackground || !!viewer.center.scene) && frostBounds.visible
            x: -frostBounds.x; y: -frostBounds.y; width:viewer.width; height:viewer.height
            sourceComponent: viewer.center.cameraBackground || !viewer.center.sampledBackground ? homeFrost : sampledFrost
        }
        Component {
            id: homeFrost
            MaterialBlur { scene: viewer.center.cameraBackground || viewer.center.scene; material: Styles.cameraBackdrop }
        }
        Rectangle { anchors.fill: parent; visible: Accessibility.opaque || (!viewer.center.scene && !viewer.center.cameraBackground); color: "#29292b" }
        Rectangle { anchors.fill: parent; color: "black"; opacity: frostBounds.fullGrid ? .35 : 0 }
        Component {
            id: sampledFrost
            Item {
                ShaderEffectSource {
                    id: sampledArt
                    sourceItem: viewer.center.scene
                    // The external probe only covers the upper-right field. Crop to
                    // the screen aspect before blurring instead of stretching it.
                    sourceRect: Qt.rect(Region.field.x,Region.field.y+(Region.compactHeight-Region.field.width*9/16)/2,
                                        Region.field.width,Region.field.width*9/16)
                    readonly property int columns: sourceItem && sourceItem.fieldColumns || Region.columns
                    textureSize: Qt.size(columns,Math.round(columns*9/16)); smooth: true; visible: false
                }
                BlurPass {
                    id: reduced; inputTexture: sampledArt; spread: Styles.cameraBackdrop.spread
                    textureSize: Qt.size(sampledArt.textureSize.width / 2, sampledArt.textureSize.height / 2)
                }
                BlurPass {
                    anchors.fill: parent; visible: true; up: true
                    inputTexture: reduced; textureSize: sampledArt.textureSize
                    grade: Qt.vector3d(Styles.cameraBackdrop.contrast, Styles.cameraBackdrop.chroma, Styles.cameraBackdrop.lift)
                }
            }
        }
    }

    // Both strips share a single creation budget. Keep delegates across
    // camera changes only during this visit. A direct selection never waits
    // for the next tick, and only the visible grid can request other feeds.
    Timer {
        id: prepare
        property ListModel previews: ListModel {}
        property ListModel cards: ListModel {}
        readonly property bool inSession: viewer.inGrid || viewer.layout==="full"
        readonly property int cameras: inSession ? viewer.cameraCount : 0
        readonly property int devices: inSession ? viewer.center.cameraAccessories.length : 0
        readonly property int firstRow: Math.min(9,devices)
        interval: 16; repeat: true
        running: viewer.mode==="full" && !flight.running && !accessories.visible &&
                 (cards.count<firstRow || previews.count<cameras)
        onTriggered: {
            if (cards.count<firstRow) cards.append({ordinal:cards.count});
            else if (previews.count<cameras) previews.append({ordinal:previews.count});
        }
        function resize(rows, count, immediate) {
            if (rows.count>count) rows.remove(count,rows.count-count);
            if (immediate) while (rows.count<count) rows.append({ordinal:rows.count});
        }
        onCamerasChanged: resize(previews,cameras,viewer.inGrid)
        onDevicesChanged: resize(cards,devices,viewer.mode==="accessories")
    }
    onInGridChanged: if (inGrid) prepare.resize(prepare.previews,cameraCount,true)
    onModeChanged: if (mode==="accessories") prepare.resize(prepare.cards,center.cameraAccessories.length,true)
    Item {
        id: peers
        anchors.fill: parent
        visible: viewer.inGrid
        readonly property real defocus: viewer.layout==="full" && viewer.initialGrid>0 ?
                                         Curves.progressAt(Motion.peerBlur,flight.elapsed/Motion.peerBlur.duration) : 0
        opacity: viewer.gridBackdrop * (1-defocus)
        Repeater {
            id: slots
            model: prepare.previews
            delegate: Item {
                id: slot
                readonly property var device: viewer.center.cameraDevices[index] || null
                readonly property var snapshot: !device ? ({}) : device.snapshot || viewer.host.cameraSnapshots[device.id] || ({})
                readonly property rect bounds: Motion.gridRect(viewer.width,viewer.height,index,viewer.columns,lift.amount)
                x: bounds.x; y: bounds.y; width: bounds.width; height: bounds.height
                z: lift.amount
                scale: viewer.offlineAt(index) && (peerMouse.pressed || (viewer.gridIndex===index && viewer.center.confirmHeld)) ? .96 : 1
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                PosterFocusMotion {
                    id: lift
                    focused: (viewer.inGrid ? viewer.gridIndex : viewer.center.cameraIndex)===index
                    Component.onCompleted: { stop(); amount=focused ? 1 : 0; }
                }
                Shadow {
                    shapeW: slot.width; shapeH: slot.height; radius: 32
                    blur: 55; dy: 17; strength: .32; opacity: lift.amount
                }
                CameraFrame {
                    anchors.fill: parent; corner: 32; gridBadge: true
                    visible: index !== viewer.center.cameraIndex
                    videoFeed: viewer.inGrid && visible ? viewer.center.gridFeed(index) : null
                    cameraName: slot.device ? slot.device.title : ""
                    cameraSymbol: slot.device ? slot.device.symbol || "" : ""
                    imageSource: viewer.inGrid ? slot.snapshot.url || "" : ""
                    snapshotTime: Number(slot.snapshot.timestamp || 0)
                    matte: "#30000000"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: viewer.center.pointerEnabled
                    id: peerMouse
                    onPositionChanged: viewer.highlight(index)
                    onClicked: viewer.choose(index)
                }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: viewer.gridBackdrop > 0 && peers.defocus > 0
        opacity: viewer.gridBackdrop * peers.defocus
        sourceComponent: Item {
            ShaderEffectSource {
                id: peerArt
                sourceItem: peers; visible: false; smooth: true
                textureSize: Qt.size(480,270)
            }
            BlurPass {
                id: soft
                inputTexture: peerArt; textureSize: Qt.size(240,135)
                spread: 1.5 * peers.defocus
            }
            BlurPass {
                anchors.fill: parent; visible: true; up: true
                inputTexture: soft; textureSize: peerArt.textureSize; spread: 1.5 * peers.defocus
            }
        }
    }
    Shadow {
        x: viewer.surface.x - extent; y: viewer.surface.y - extent + dy
        shapeW: viewer.surface.width; shapeH: viewer.surface.height; radius: 40
        blur: 55; dy: 17; strength: .32
        opacity: Math.max(0, Math.min(1,(viewer.focusScale-1)/.035)) * viewer.panelVisibility
        visible: opacity > 0 && viewer.mode === "tile"
    }
    Item {
        id: card
        scale: frame.offline && (viewer.mode==="grid" ? viewer.gridIndex===viewer.center.cameraIndex :
               viewer.mode==="tile" && viewer.center.row===0 && viewer.center.page==="home") &&
               (cardMouse.pressed || viewer.center.confirmHeld) ? .96 : 1
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        z: 2
        x:viewer.surface.x; y:viewer.surface.y; width:viewer.surface.width; height:viewer.surface.height
        clip: true
        CameraFrame {
            id: frame; anchors.fill:parent
            preparedStill: viewer.preparedStill
            bottomCorner: viewer.fromDoorbell && !viewer.inGrid && viewer.layout!=="pip" ? 0 : corner
            corner: viewer.layout==="pip" ? 22*viewer.travel :
                (viewer.inGrid ? 32 : viewer.returningFromPin ? 22 : viewer.fromDoorbell ? viewer.tileWidth * .1 : 40)*(1-viewer.chrome)
            matte: viewer.layout==="pip" ? Qt.rgba(0,0,0,viewer.travel) : Qt.rgba(0,0,0,.18*(1-viewer.chrome))
            cameraName:viewer.center.cameraName; videoFeed:viewer.center.cameraFeed; imageSource:viewer.imageSource
            snapshotTime: viewer.center.snapshotTime
            cameraSymbol: viewer.center.cameraSymbol
            turnDirection: viewer.turnDirection; turnProgress: viewer.turnProgress
            outgoingBadges: viewer.outgoingBadges
            turnBadgeOpacity: viewer.turnBadgeOpacity
            outgoingImage: viewer.outgoingStill ? viewer.outgoingStill.url : viewer.outgoingSource
            pageCount: viewer.mode === "tile" && !flight.running ? viewer.center.cameraChoices : 0
            pageIndex: viewer.turnProgress < .5 ? viewer.oldIndex : viewer.center.cameraIndex
            onPageRequested: viewer.step(direction)
            badgeOpacity: viewer.mode==="pip" || (viewer.fromDoorbell && !viewer.inGrid) ? 0 : 1-Math.min(1,viewer.chrome*5)
            gridBadge: viewer.inGrid && viewer.layout!=="tile"
            MouseArea {
                anchors.fill:parent; hoverEnabled: viewer.center.pointerEnabled
                id: cardMouse
                onPositionChanged: {
                    if (viewer.mode==="grid") viewer.highlight(viewer.center.cameraIndex);
                    else if (!viewer.expanded && viewer.center.page==="home") viewer.center.row=0;
                }
                onClicked: {
                    if (viewer.mode==="grid") viewer.choose(viewer.center.cameraIndex);
                    else if (!viewer.expanded) { viewer.center.row=0; viewer.open(); }
                }
            }
        }
        Item {
            id: footer; anchors.fill:parent
            readonly property bool hidingForPin: viewer.mode==="pinHandoff" || viewer.layout==="pip"
            property real pinOpacity: hidingForPin ? 0 : 1
            Behavior on pinOpacity { NumberAnimation { duration:65 } }
            opacity: pinOpacity*Math.min(1,viewer.chrome*1.35)
            visible: opacity>0
            Rectangle {
                anchors.bottom:parent.bottom; width:parent.width; height:parent.height*.29
                radius: frame.corner; opacity: accessories.identityOpacity
                gradient: Gradient { GradientStop { position:0; color:"transparent" } GradientStop { position:1; color:"#af000000" } }
            }
            // The content appears inside the expanding card, before focus settles.
            Item {
                id: identity
                visible: opacity>0
                opacity: accessories.identityOpacity
                anchors.left:parent.left; anchors.leftMargin:parent.width*.051
                anchors.bottom:parent.bottom; anchors.bottomMargin:parent.height*.052
                width:parent.width*.58; height:108
                transformOrigin:Item.BottomLeft; scale:.85+.15*viewer.chrome
                SymbolIcon {
                    id: identityIcon
                    anchors.left:parent.left; anchors.verticalCenter:parent.verticalCenter
                    profile:"camera"; width:62; height:77; symbol:frame.displaySymbol
                }
                UiText {
                    id: title
                    anchors.left:identityIcon.right; anchors.leftMargin:26; anchors.right:parent.right
                    height:68
                    text:frame.cameraName; font: Style.face(54, Font.Bold); color:"white"
                    verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
                }
                Row {
                    x:title.x; anchors.bottom:parent.bottom; spacing:18
                    UiText { height:38; verticalAlignment:Text.AlignVCenter; font: Style.face(30, Font.Normal); color:"#b3ffffff"
                        text:frame.streaming ? Ui.text("Streaming") : frame.hasStill ? Ui.text("Snapshot") : "" }
                    Rectangle {
                        visible:frame.streaming; width:live.implicitWidth+25; height:38; radius:19; color:"#ff9500"
                        UiText { id:live; anchors.centerIn:parent; text:Ui.text("LIVE"); font: Style.face(25, Font.DemiBold); color:"white" }
                    }
                }
            }
            CameraButtons {
                opacity: accessories.buttonsOpacity
                visible: opacity>0 && !footer.hidingForPin
                interactive: viewer.mode==="full" && !flight.running && opacity>0
                anchors.right:parent.right; anchors.rightMargin:parent.width*.045
                anchors.bottom:parent.bottom; anchors.bottomMargin:parent.height*.06
                transformOrigin:Item.BottomRight; scale:.85+.15*viewer.chrome; spacing:16
                picture:frame.picture
                pictureReady:frame.streaming || frame.hasStill
                motion:viewer.travel
                actions:viewer.actions
                selectedIndex:viewer.mode==="full" && !flight.running ? viewer.action : -1
                pointerEnabled:viewer.center.pointerEnabled && !flight.running
                onHovered: function(index) { viewer.focusButton(index); }
                onActivated: function(index) { viewer.selectAction(index); }
            }
            CameraAccessories {
                id: accessories
                rows: prepare.cards
                anchors.fill: parent
                cameraView: viewer
                picture: frame.picture
                pictureReady: frame.streaming || frame.hasStill
            }
        }
    }
}
