import QtQuick 2.9
import "../design/materials/MaterialStyles.js" as Styles
import "../design/materials/BackdropRegion.js" as Region
import "../design/materials"
import "../ui"
import "../design/motion/Curves.js" as Curves
import "CameraMotion.js" as Motion
import "../shelf/ShelfMotion.js" as ShelfMotion

Item {
    id: viewer
    property Item center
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
        onTriggered: {
            var timing = ShelfMotion.manualPage;
            viewer.turnProgress = Curves.progressAt(timing, (Date.now() - started)/timing.duration);
            if (viewer.turnProgress >= 1) {
                stop();
                viewer.turnDirection = 0;
                viewer.outgoingStill = null;
                viewer.outgoingSource = "";
            }
        }
    }
    readonly property rect tile: Qt.rect(tileOrigin.x,tileOrigin.y,tileWidth,tileWidth*9/16)
    readonly property rect destination: layout==="tile" ? tile : layout==="pip" ? Motion.pinRect(width,height,center.pinCorner) :
        layout==="grid" ? Qt.rect(width*.053,height*.043,width*.435,height*.435) : Qt.rect(0,0,width,height)
    readonly property rect surface: travel===1 ? destination : Qt.rect(
        Motion.mix(departure.x,destination.x,travel), Motion.mix(departure.y,destination.y,travel),
        Motion.mix(departure.width,destination.width,travel), Motion.mix(departure.height,destination.height,travel))
    readonly property real chrome: Motion.mix(initialChrome,layout==="full" ? 1 : 0,travel)
    readonly property real gridBackdrop: Motion.mix(initialGrid,layout==="grid" ? 1 : 0,travel)
    // Keep ownership through the final resize, including the frame that starts the return.
    readonly property bool expanded: mode!=="tile" || travel<1
    readonly property real panelVisibility: layout==="tile" ? (flight.running ? travel : 1) :
        layout==="full" && !returningFromPin && initialChrome===0 && initialGrid===0 && flight.running ? Math.max(0,1-travel*5) : 0
    readonly property var actions: [
        {name:"Nearby Accessories", glyph:"camera-accessories"},
        {name:"All Cameras", glyph:"camera-grid"}
    ].concat(center.canPinCamera ? [{name:"Picture in Picture", glyph:"camera-pip"}] : [])
    onActionsChanged: action = Math.min(action, actions.length - 1)
    function transition(target, path, requestedAt, origin) {
        var started=requestedAt || Date.now(), current=origin || surface, oldChrome=origin ? 0 : chrome, oldGrid=origin ? 0 : gridBackdrop;
        flight.stop();
        departure=current; initialChrome=oldChrome; initialGrid=oldGrid;
        returningFromPin=!!origin;
        travel=0; mode=target; layout=target;
        flight.path=path; flight.started=started; flight.start();
    }
    function open() {
        action=0; transition("full",Motion.expand);
        center.cameraOpened();
    }
    function openFromPin(origin) {
        action=0; transition("full",Motion.expand,0,origin);
        center.cameraOpened();
    }
    function close() {
        if (layout!=="tile" && mode!=="pinned") transition("tile",Motion.contract);
    }
    function selectAction(index) {
        if (flight.running || index < 0 || index >= actions.length) return;
        action=index;
        if (index===0) {
            accessoryList.currentIndex = 0;
            mode="accessories";
        }
        else if (index===1) transition("grid",Motion.contract);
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
            else if (mode==="grid") transition("full",Motion.enlargeGrid);
            else mode="full";
        } else if (okay && !repeat && !flight.running) {
            if (mode==="grid") transition("full",Motion.enlargeGrid);
            else if (mode==="accessories") {
                var accessory = center.cameraAccessories[accessoryList.currentIndex];
                if (accessory && typeof accessory.on === "boolean") center.accessoryRequested(accessory.id);
            }
            else selectAction(action);
        } else if (mode==="accessories") {
            if (key===Qt.Key_Up || key===Qt.Key_Left) accessoryList.decrementCurrentIndex();
            else if (key===Qt.Key_Down || key===Qt.Key_Right) accessoryList.incrementCurrentIndex();
        } else if (mode==="full" && !flight.running) {
            if (key===Qt.Key_Left) action=Math.max(0,action-1);
            else if (key===Qt.Key_Right) action=Math.min(actions.length-1,action+1);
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
        onTriggered: {
            var elapsed=Date.now()-started;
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
        readonly property bool fullGrid: viewer.layout==="grid" || (viewer.layout==="full" && viewer.initialGrid>0)
        x: fullGrid ? 0 : viewer.surface.x
        y: fullGrid ? 0 : viewer.surface.y
        width: fullGrid ? viewer.width : viewer.surface.width
        height: fullGrid ? viewer.height : viewer.surface.height
        clip: true
        opacity: Math.min(1,(viewer.chrome+viewer.gridBackdrop)*2)
        visible: opacity>0
        Loader {
            active: !!viewer.center.scene && (frostBounds.visible ||
                viewer.center.opened && viewer.center.page==="home" && viewer.center.row===0)
            x: -frostBounds.x; y: -frostBounds.y; width:viewer.width; height:viewer.height
            sourceComponent: viewer.center.sampledBackground ? sampledFrost : homeFrost
        }
        Component {
            id: homeFrost
            MaterialBlur { scene: viewer.center.scene; material: Styles.cameraBackdrop }
        }
        Rectangle { anchors.fill: parent; visible: !viewer.center.scene; color: "#bb333333" }
        Component {
            id: sampledFrost
            Item {
                ShaderEffectSource {
                    id: sampledArt
                    sourceItem: viewer.center.scene; sourceRect: Region.field
                    readonly property int columns: sourceItem && sourceItem.fieldColumns || Region.columns
                    textureSize: Region.grid(columns); smooth: true; visible: false
                }
                BlurPass {
                    id: reduced; inputTexture: sampledArt; spread: Styles.cameraBackdrop.spread
                    textureSize: Qt.size(sampledArt.textureSize.width / 2, sampledArt.textureSize.height / 2)
                }
                BlurPass {
                    anchors.fill: parent; visible: true; up: true
                    inputTexture: reduced; textureSize: sampledArt.textureSize
                    grade: Qt.vector3d(Styles.cameraBackdrop.contrast, Styles.cameraBackdrop.lift, Styles.cameraBackdrop.chroma)
                }
            }
        }
    }

    Shadow {
        x: viewer.surface.x - blur; y: viewer.surface.y - blur + dy
        shapeW: viewer.surface.width; shapeH: viewer.surface.height; radius: 40
        blur: 55; dy: 17; strength: .32
        opacity: Math.max(0, Math.min(1,(viewer.focusScale-1)/.035)) * viewer.panelVisibility
        visible: opacity > 0 && viewer.mode === "tile"
    }
    Item {
        id: card
        x:viewer.surface.x; y:viewer.surface.y; width:viewer.surface.width; height:viewer.surface.height
        clip: true
        CameraFrame {
            id: frame; anchors.fill:parent
            corner: viewer.layout==="pip" ? 22*viewer.travel :
                (viewer.returningFromPin ? 22 : 40)*(1-viewer.chrome)
            matte: viewer.layout==="pip" ? Qt.rgba(0,0,0,viewer.travel) : Qt.rgba(0,0,0,.18*(1-viewer.chrome))
            selected: !flight.running && viewer.mode==="grid"
            cameraName:viewer.center.cameraName; videoFeed:viewer.center.cameraFeed; imageSource:viewer.imageSource
            snapshotTime: viewer.center.snapshotTime
            cameraSymbol: viewer.center.cameraSymbol
            outlineStrength: .28
            turnDirection: viewer.turnDirection; turnProgress: viewer.turnProgress
            outgoingImage: viewer.outgoingStill ? viewer.outgoingStill.url : viewer.outgoingSource
            pageCount: viewer.mode === "tile" && !flight.running ? viewer.center.cameraChoices : 0
            pageIndex: viewer.turnProgress < .5 ? viewer.oldIndex : viewer.center.cameraIndex
            onPageRequested: viewer.step(direction)
            badgeOpacity: viewer.mode==="pip" ? 0 : 1-Math.min(1,viewer.chrome*5)
            bottomBadges: viewer.layout==="grid"
            MouseArea {
                anchors.fill:parent; hoverEnabled: viewer.center.pointerEnabled
                onPositionChanged: if (!viewer.expanded && viewer.center.page==="home") viewer.center.row=0
                onClicked: {
                    if (viewer.mode==="grid" && !flight.running) viewer.transition("full",Motion.enlargeGrid);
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
                gradient: Gradient { GradientStop { position:0; color:"transparent" } GradientStop { position:1; color:"#af000000" } }
            }
            // The content appears inside the expanding card, before focus settles.
            Item {
                id: identity
                anchors.left:parent.left; anchors.leftMargin:parent.width*.051
                anchors.bottom:parent.bottom; anchors.bottomMargin:parent.height*.052
                width:parent.width*.58; height:108
                transformOrigin:Item.BottomLeft; scale:.85+.15*viewer.chrome
                HomeSymbol {
                    id: identityIcon
                    anchors.left:parent.left; anchors.verticalCenter:parent.verticalCenter
                    width:65; height:81; symbol:frame.displaySymbol
                }
                UiText {
                    id: title
                    anchors.left:identityIcon.right; anchors.leftMargin:26; anchors.right:parent.right
                    height:68
                    text:frame.cameraName; font.pixelSize:54; font.weight:Font.Bold; color:"white"
                    verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
                }
                Row {
                    x:title.x; anchors.bottom:parent.bottom; spacing:18
                    UiText { height:38; verticalAlignment:Text.AlignVCenter; font.pixelSize:30; color:"#b3ffffff"
                        text:Ui.text(frame.streaming ? "Streaming" : frame.hasStill ? "Snapshot" : "Unavailable") }
                    Rectangle {
                        visible:frame.streaming; width:live.implicitWidth+25; height:38; radius:19; color:"#ff9500"
                        UiText { id:live; anchors.centerIn:parent; text:Ui.text("LIVE"); font.pixelSize:25; font.weight:Font.DemiBold; color:"white" }
                    }
                }
            }
            CameraButtons {
                visible: viewer.mode!=="accessories" && !footer.hidingForPin
                anchors.right:parent.right; anchors.rightMargin:parent.width*.045
                anchors.bottom:parent.bottom; anchors.bottomMargin:parent.height*.06
                transformOrigin:Item.BottomRight; scale:.85+.15*viewer.chrome; spacing:16
                picture:frame.picture
                pictureReady:frame.streaming || frame.hasStill
                motion:viewer.travel
                actions:viewer.actions
                selectedIndex:viewer.mode==="full" && !flight.running ? viewer.action : -1
                pointerEnabled:viewer.center.pointerEnabled && !flight.running
                onHovered: function(index) { viewer.action=index; }
                onActivated: function(index) { viewer.selectAction(index); }
            }
            Rectangle {
                visible:viewer.mode==="accessories"
                anchors.right:parent.right; anchors.bottom:parent.bottom; anchors.margins:55
                width:360; height:68 + 18 + Math.min(accessoryList.count, 5)*62; radius:36; color:"#e0303033"
                UiText {
                    x:24; y:19; width:parent.width-48; text:Ui.text("Nearby Accessories")
                    color:"white"; font.pixelSize:25; font.weight:Font.DemiBold; elide:Text.ElideRight
                }
                UiText {
                    visible:!accessoryList.count; x:24; y:51; text:Ui.text("None")
                    color:"#b3ffffff"; font.pixelSize:20
                }
                ListView {
                    id: accessoryList
                    x:12; y:62; width:parent.width-24; height:Math.min(count,5)*62
                    clip:true; model:viewer.center.cameraAccessories.length
                    boundsBehavior:Flickable.StopAtBounds
                    delegate: Item {
                        width:accessoryList.width; height:62
                        property var accessory:viewer.center.cameraAccessories[index] || ({})
                        readonly property bool powered:accessory.on === true
                        readonly property bool available:typeof accessory.on === "boolean"
                        readonly property bool selected:ListView.isCurrentItem
                        Rectangle {
                            anchors.fill:parent; anchors.margins:3; radius:26
                            color:selected ? (parent.powered ? accessory.fill : "#f3f4f4") :
                                (parent.powered ? "#8c444247" : "#5968676b")
                            opacity:!parent.available && !selected ? .6 : 1
                        }
                        Item {
                            id: accessoryIcon
                            x:17; anchors.verticalCenter:parent.verticalCenter; width:28; height:30
                            readonly property bool colored: parent.powered && !selected && !!accessory.hasNativeStates
                            HomeSymbol {
                                anchors.fill:parent; visible:!parent.colored
                                symbol:parent.parent.powered && accessory.hasNativeStates ?
                                    accessory.symbol + "-on-white" : accessory.symbol || ""
                                ink:selected ? (parent.parent.powered ? accessory.ink : "#151515") :
                                    (parent.parent.powered ? accessory.fill : "white")
                            }
                            Image {
                                anchors.fill:parent; visible:parent.colored; fillMode:Image.PreserveAspectFit
                                source:visible ? Qt.resolvedUrl("../../assets/ui/home-symbols/" + accessory.symbol + "-on.png") : ""
                                smooth:true
                            }
                        }
                        UiText {
                            x:accessoryIcon.x+accessoryIcon.width+14; width:parent.width-x-14
                            anchors.verticalCenter:parent.verticalCenter; text:accessory.title || ""; elide:Text.ElideRight
                            textFormat:Text.PlainText; font.pixelSize:25
                            color:selected ? (parent.powered ? accessory.ink : "#151515") : "white"
                        }
                        Accessible.role:Accessible.Button; Accessible.name:accessory.title || ""
                        MouseArea {
                            anchors.fill:parent; hoverEnabled:viewer.center.pointerEnabled
                            onPositionChanged:accessoryList.currentIndex=index
                            onClicked:if (parent.available) viewer.center.accessoryRequested(accessory.id)
                        }
                    }
                }
            }
        }
    }
}
