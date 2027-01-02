import QtQuick 2.9
import QtQuick.Window 2.3
import "../design/motion"
import "../home/HomeMotion.js" as Motion
import Qt.labs.folderlistmodel 2.11
import "../ui"
import "../screensaver"
import "../design/focus"
import "../design/motion/Curves.js" as Curves
import "../design/materials"
import "../design/materials/MaterialStyles.js" as Styles
import "Profiles.js" as Profiles

FocusScope {
    id: sheet
    property var host
    readonly property alias sheetDialog: photoHelp
    property Item backdrop
    property string page: ""
    readonly property real pickerMix:alpha("picker")
    property int chosen:-1
    property string previous: ""
    property int oldCursor
    property real mix: 1
    function alpha(id) { return page===id ? mix : previous===id ? 1-mix : 0; }
    NumberAnimation {
        id: dissolve; target:sheet; property:"mix"; from:0; to:1
        duration:350; easing.type:Easing.InOutSine
        onStopped:sheet.previous=""
    }
    property int owner: -1
    property int cursor: 0
    function hoverItem() {
        if (photoHelp.active) return photoHelp.hoverItem();
        if (page==="picker") return avatars.itemAt(cursor);
        if (page==="finish") return reviewRows.itemAt(cursor);
        return null;
    }
    function hoverLabel() {
        if (photoHelp.active) return photoHelp.selectedLabel;
        if (page==="finish") return (choices[cursor] || "") + (!cursor ? "   "+draftName : "");
        if (page!=="picker") return "";
        return host.profiles[cursor] ? host.profiles[cursor].name : Ui.text("Add Profile");
    }
    property bool fromPicker: false
    readonly property Item pickerBackground: fromPicker && !Accessibility.opaque ? host.saverTexture : null
    property bool defaultProfile: false
    property bool held: false
    property bool returning: false
    property string draftName
    property string draftImage
    readonly property bool editing:owner>=0
    readonly property var choices:[Ui.text("Name"),Ui.text("Image")].concat([Ui.text("Done")])
    signal finished()
    function start(pick,index,field,cold) {
        if (cold) {
            enter.stop();
            opacity=1;
            coldStart=true;
        }
        fromPicker=pick;
        forceActiveFocus();
        if (pick) show("picker",host.activeProfile);
        else edit(index,field);
    }
    function edit(index,field) {
        owner=index;
        var p=host.profiles[index];
        draftName=p ? p.name : "";
        draftImage=p ? p.image || "" : "";
        returning=false;
        if (field==="image") show("image",gallery.indexOf(draftImage));
        else show("name",0);
    }
    function show(next,index) {
        held=false;
        dissolve.stop();
        reviewDelay.stop();
        if (next==="finish" && page==="image" && !returning) reviewDelay.play(525);
        previous=page;
        oldCursor=cursor;
        mix=previous ? 0 : 1;
        page=next;
        cursor=index;
        if (previous) dissolve.start();
        if (next!=="name") forceActiveFocus();
    }
    property bool releasing: false
    readonly property bool readyToLeave: releasing && !host.arrivalWaiting
    onReadyToLeaveChanged: if (readyToLeave) {
        if (page!=="picker") fadeOut.start();
    }
    function leave() {
        if (releasing || fadeOut.running) return;
        Qt.inputMethod.hide();
        held=false;
        enter.stop();
        if (!fromPicker) { fadeOut.start(); return; }
        if (coldStart) host.preparePickerHome();
        if (chosen>=0) host.switchProfile(chosen,true);
        releasing=true;
    }
    function commitField() {
        if (host.saveProfile(owner,draftName,draftImage) !== -1) leave();
    }
    function cancel() {
        if (editing) { leave(); return; }
        if (page==="picker") { leave(); return; }
        if (page==="name" || page==="image") {
            if (returning) { show("finish",page==="name" ? 0 : 1); return; }
            if (page==="image") { show("name",0); return; }
        }
        if (page==="finish" && !editing) {
            returning=false;
            show("image",gallery.indexOf(draftImage)); return;
        }
        if (fromPicker) show("picker",host.profiles.length);
        else leave();
    }
    function activate() {
        if (releasing || fadeOut.running || dissolve.running) return;
        if (page==="picker") {
            if (cursor===host.profiles.length) {
                host.access.guard("profiles",function(){sheet.edit(-1);});
                return;
            }
            chosen=cursor;
            leave();
        } else if (page==="image") {
            if (cursor===0) {
                photoHelp.alert(Ui.text("Add Photos"),Ui.text("Use File Sharing to add photos to the “profiles” folder."));
                return;
            }
            draftImage=gallery.items[cursor];
            if (editing || defaultProfile) commitField();
            else show("finish",returning ? 1 : 0);
        } else if (page==="finish") {
            if (cursor<2) {
                returning=true;
                show(cursor ? "image" : "name",cursor ? gallery.indexOf(draftImage) : 0);
            } else {
                var index=host.saveProfile(owner,draftName,draftImage);
                if (index < 0) return;
                if (fromPicker) host.switchProfile(index,true);
                leave();
            }
        }
    }
    function key(k,repeat,released) {
        if (!inputReady) return true;
        if (photoHelp.active) {
            if (photoHelp.shown && !repeat && ((released && host.isOk(k)) || (!released && host.isBack(k))))
                photoHelp.dismiss(true);
            return true;
        }
        if (releasing || fadeOut.running || page==="name" || dissolve.running) return true;
        if (released) {
            if (host.isOk(k) && held && !repeat) { held=false; activate(); }
            return true;
        }
        if (host.isBack(k)) { if (!repeat) cancel(); return true; }
        if (reviewDelay.running && (host.isOk(k) || k===Qt.Key_Up || k===Qt.Key_Down)) reviewDelay.stop();
        if (host.isOk(k)) { if (!repeat) held=true; return true; }
        if (held) return true;
        if (page==="image") {
            gallery.move(k);
            return true;
        }
        var columns=page==="picker" ? host.profiles.length+1 : 1;
        var count=page==="picker" ? columns : choices.length;
        var next=cursor;
        if (k===Qt.Key_Left && cursor%columns) next--;
        if (k===Qt.Key_Right && cursor%columns<columns-1) next++;
        if (k===Qt.Key_Up) next-=columns;
        if (k===Qt.Key_Down) next+=columns;
        if (next>=0 && next<count) cursor=next;
        return true;
    }
    Keys.onPressed:event.accepted=defaultProfile && key(event.key,event.isAutoRepeat,false)
    Keys.onReleased:event.accepted=defaultProfile && key(event.key,event.isAutoRepeat,true)
    // Paint the avatars and blur under black before starting the return zoom.
    property bool coldStart:false
    readonly property bool inputReady: !coldStart || zoom.elapsed>=Motion.untargetedFade.duration
    readonly property bool canReveal: coldStart && !zoom.started &&
        (Accessibility.opaque || !host.pickerNeedsStill || (host.settingsTexture && host.settingsTexture.hasFrame) || stillLimit.expired)
    onCanRevealChanged: if (canReveal && Window.window) Window.window.update()
    Timer {
        id:stillLimit
        property bool expired:false
        running:sheet.coldStart && !zoom.started
        interval:300
        onTriggered:expired=true
    }
    Connections {
        target:sheet.Window.window
        enabled:sheet.canReveal
        onFrameSwapped: if (sheet.canReveal) zoom.play(Motion.untargetedHome.duration)
    }
    MotionClock { id:zoom }
    onInputReadyChanged: if (coldStart && inputReady) host.preparePickerHome()
    scale:coldStart && !Accessibility.reduced ? Motion.returnScale(zoom.elapsed) : 1
    Rectangle {
        anchors.fill:parent; z:10000; color:"black"
        visible:!sheet.inputReady
        opacity:1-Motion.sample(Motion.untargetedFade,zoom.elapsed)
    }
    opacity:0
    NumberAnimation { id:enter; target:sheet; property:"opacity"; to:1; duration:fromPicker ? 420 : 280; running:true; easing.type:Easing.OutCubic }
    QtObject {
        id: exitPicker
        readonly property bool running: sheet.readyToLeave && sheet.page==="picker"
        readonly property real ms: running ? sheet.host.arrivalMs : 0
        // 01, 30 fps from frame 118. Background luminance settles before
        // the title and Dock edges reach full contrast at frame 137.
        readonly property var blend: Curves.timingForSamples(
            [0,100,167,200,233,267,300,367,467,567,633],
            [0,.05,.21,.36,.52,.67,.77,.83,.91,.97,1])
        readonly property var detail: Curves.timingForSamples(
            [0,133,167,200,233,267,300,367,467,567,633],
            [0,0,.01,.06,.14,.24,.34,.50,.73,.91,1])
        readonly property real home: Curves.progressAt(blend,ms/blend.duration)
        readonly property real sharp: Curves.progressAt(detail,ms/detail.duration)
        readonly property real faces: .5+.5*Math.cos(Math.PI*Math.min(1,ms/165))
        onMsChanged: if (ms>=detail.duration) Qt.callLater(sheet.finished)
    }
    NumberAnimation {
        id:fadeOut; target:sheet; property:"opacity"; to:0; duration:380; easing.type:Easing.InOutSine
        onStopped:sheet.finished()
    }
    Item {
        id:photoScene
        anchors.fill:parent
        Rectangle {
            anchors.fill:parent
            visible:sheet.fromPicker || Accessibility.opaque
            opacity:sheet.fromPicker ? 1-exitPicker.home : 1
            color:sheet.pickerBackground ? "transparent" : Accessibility.opaque ? Style.opaqueBackdrop(0) : "#1c1c1e"
            SaverWallpaper { source:sheet.pickerBackground; pickerMix:sheet.pickerMix }
        }
        MaterialBlur {
            id:profileBackdrop
            z:-1
            anchors.fill:parent
            scene:visible ? sheet.backdrop : null
            visible:!Accessibility.opaque && (!sheet.fromPicker || exitPicker.running)
            // The wallpaper above already attenuates both Home layers.
            opacity:sheet.fromPicker ? 1-exitPicker.sharp/Math.max(.001,exitPicker.home) : 1
            material:Styles.darkEditor
            spread:sheet.fromPicker ? 1.65*(1-exitPicker.home) : 1.12
            contrast:sheet.fromPicker ? 1 : material.contrast
            lift:sheet.fromPicker ? 0 : material.lift
            chroma:sheet.fromPicker ? 1 : material.chroma
        }
        MouseArea { anchors.fill:parent; acceptedButtons:Qt.AllButtons; onClicked:if(mouse.button===Qt.RightButton) sheet.cancel() }
        Loader {
            anchors.fill:parent
            active:sheet.page==="name" || sheet.previous==="name"
            opacity:sheet.alpha("name")
            enabled:sheet.page==="name" && !fadeOut.running
            focus:enabled
            onLoaded:Qt.callLater(function(){ if (item && enabled) item.begin(sheet.draftName,32); })
            sourceComponent: TextInputOverlay {
                launcher: sheet.defaultProfile ? null : sheet.host
                drawBackdrop:false
                headingY:210
                backKeys:sheet.host.backKeys
                requireName:true
                heading:Ui.text("Choose a Name")
                onAccepted:{
                    sheet.draftName=value.trim();
                    Qt.inputMethod.hide();
                    if (sheet.editing) sheet.commitField();
                    else sheet.show(sheet.returning ? "finish" : "image",gallery.indexOf(sheet.draftImage));
                }
                onCancelled:{Qt.inputMethod.hide(); sheet.cancel();}
            }
        }
        Item {
            id:picker
            readonly property int focusIndex:sheet.page==="picker" ? sheet.cursor : sheet.oldCursor
            opacity:sheet.pickerMix*exitPicker.faces; visible:opacity>0
            enabled:sheet.page==="picker" && !exitPicker.running && !dissolve.running
            width:(sheet.host.profiles.length+1)*196
            x:width<1800 ? (1920-width)/2 : Math.max(60+1800-width,Math.min(60,862-picker.focusIndex*196))
            y:434
            Behavior on x { enabled:!Accessibility.reduced; NumberAnimation { duration:240; easing.type:Easing.OutCubic } }
            Repeater {
                id: avatars
                model:sheet.page==="picker" || sheet.previous==="picker" ? sheet.host.profiles.length+1 : 0
                ProfileAvatar {
                    x:196*index+12; width:172
                    person:sheet.host.profiles[index] || null
                    selected:picker.focusIndex===index; pressed:selected && sheet.held
                    z:selected ? 1 : 0
                    PosterFocusMotion {
                        id:focusLift
                        focused:picker.focusIndex===index
                        pressed:focused && sheet.held
                        zoomGain:.125; focusLift:0
                    }
                    pickerZoom:focusLift.zoom
                    pickerTexture:sheet.pickerBackground
                    pickerOrigin:Qt.point(picker.x+x+width*(1-scale)/2,picker.y+y+height*(1-scale)/2)
                    elevation:focusLift.amount
                    MouseArea { anchors.fill:parent; onClicked:{sheet.cursor=index; sheet.activate();} }
                }
            }
        }
        Item {
            id: gallery
            anchors.fill:parent
            opacity:sheet.alpha("image"); visible:opacity>0
            enabled:sheet.page==="image"
            readonly property int focusIndex:enabled ? sheet.cursor : sheet.oldCursor
            property var items: ["+"].concat(Profiles.images)
            readonly property int emoji:items.length-Profiles.images.length
            readonly property int animals:emoji+Profiles.animalsStart
            readonly property int focusGroup: focusIndex < emoji ? 0 : focusIndex < animals ? 1 : 2
            function indexOf(image) { return Math.max(0,items.indexOf(image)); }
            function rowStart(i) {
                var start=i<emoji ? 0 : emoji;
                return start+6*Math.floor((i-start)/6);
            }
            function rowTop(i) {
                if (i<emoji) return 382+320*Math.floor(i/6);
                return 458+320*(Math.ceil(emoji/6)+Math.floor((i-emoji)/6))+(i>=animals ? 76 : 0);
            }
            function move(key) {
                var i=sheet.cursor, start=rowStart(i), col=i-start;
                var end=Math.min(start+6,start<emoji ? emoji : items.length);
                if (key===Qt.Key_Left && col) sheet.cursor--;
                if (key===Qt.Key_Right && i+1<end) sheet.cursor++;
                if (key===Qt.Key_Up && start) sheet.cursor=Math.min(start-1,rowStart(start-1)+col);
                if (key===Qt.Key_Down && end<items.length) sheet.cursor=Math.min(end+col,items.length-1);
            }
            Loader {
                active:gallery.enabled || sheet.previous==="image"
                sourceComponent:FolderListModel {
                    folder:Ui.profileFolder
                    showDirs:false
                    sortField:FolderListModel.Name
                    function refresh() {
                        if (status!==FolderListModel.Ready) return;
                        var selected=gallery.items[sheet.cursor], list=["+"];
                        for (var i=0;i<count;i++) {
                            var value="photo:"+get(i,"fileName");
                            if (Profiles.photoName(value)) list.push(value);
                        }
                        if (!gallery.scanned && Profiles.photoName(sheet.draftImage)) selected=sheet.draftImage;
                        gallery.scanned=true;
                        gallery.items=list.concat(Profiles.images);
                        if (gallery.enabled) sheet.cursor=gallery.indexOf(selected);
                    }
                    onStatusChanged:Qt.callLater(refresh)
                    onCountChanged:Qt.callLater(refresh)
                    onDataChanged:Qt.callLater(refresh)
                }
            }
            property bool scanned:false
            Item {
                id: scroll
                width:parent.width
                y:gallery.rowTop(gallery.focusIndex)<=778 ? 0 : 366-gallery.rowTop(gallery.focusIndex)
                Behavior on y {
                    enabled: !Accessibility.reduced && gallery.enabled && sheet.mix === 1 && !sheet.previous
                    FocusScroll { timing: Curves.gridScroll }
                }
                UiText { y:122; anchors.horizontalCenter:parent.horizontalCenter; text:Ui.text("Choose an Image"); font:Style.profileTitle; color:"white" }
                UiText { y:194; anchors.horizontalCenter:parent.horizontalCenter; text:Ui.text("Choose an image for your profile."); font:Style.tvHeadline; color:"#99ffffff" }
                Repeater {
                    model:[0,gallery.emoji,gallery.animals]
                    UiText {
                        x:92; y:gallery.rowTop(modelData)-74
                        text:[Ui.text("Photos"),Ui.text("Emoji"),Ui.text("Animals")][index]
                        font:Style.tvHeadline; color:"white"
                        opacity: gallery.focusGroup === index ? 1 : .6
                        Behavior on opacity { enabled:gallery.enabled && sheet.mix === 1; NumberAnimation { duration:120 } }
                    }
                }
                Repeater {
                    model:sheet.page==="image" || sheet.previous==="image" ? gallery.items : []
                    Loader {
                        id:cell
                        x:92+(index-gallery.rowStart(index))*296; y:gallery.rowTop(index)
                        width:256; height:width
                        active:y+scroll.y > -600 && y+scroll.y < 1440
                        readonly property bool chosen:gallery.focusIndex===index && (sheet.previous==="image" || sheet.mix>.86) && !photoHelp.active
                        z:chosen ? 1 : 0
                        sourceComponent:ProfileAvatar {
                            caption:false
                            person:index===0 ? null : ({name:sheet.draftName,image:modelData})
                            selected:cell.chosen
                            pressed:selected && sheet.held
                            Rectangle {
                                anchors.fill:parent; radius:width/2; z:-1; visible:index===0
                                color:cell.chosen ? "white" : "#32ffffff"
                            }
                            MouseArea { anchors.fill:parent; enabled:!photoHelp.active; onClicked:{sheet.cursor=index; sheet.activate();} }
                        }
                    }
                }
            }
        }
    }
    ConfirmDialog {
        id:photoHelp
        anchors.fill:parent; z:10
        sceneSource:photoScene
        lightAppearance: !sheet.defaultProfile && sheet.host.lightWall
    }
    // Let Finish Profile settle before focusing Name. Navigation can take over immediately.
    MotionClock { id:reviewDelay }
    Item {
        id: review
        anchors.fill:parent
        opacity:sheet.alpha("finish"); visible:opacity>0
        enabled:sheet.page==="finish"
        UiText {
            x:150; y:304; width:700; horizontalAlignment:Text.AlignHCenter
            text:Ui.text("Finish Profile")
            font:Style.profileTitle; color:"white"
        }
        Repeater {
            id: reviewRows
            model:sheet.page==="finish" || sheet.previous==="finish" ? sheet.choices : []
            Item {
                id: row
                readonly property bool done:index===sheet.choices.length-1
                readonly property color ink:Qt.rgba(1-focusMotion.fill,1-focusMotion.fill,1-focusMotion.fill,.58)
                width:done ? Math.max(130,label.implicitWidth+56) : 584
                height:66; x:500-width/2; y:418+index*84+(done ? 44 : 0)
                SettingsRowMotion {
                    id:focusMotion
                    highlighted:review.enabled && !reviewDelay.running && sheet.mix>=.99 && sheet.cursor===index && !fadeOut.running
                    pressed:highlighted && sheet.held
                }
                Item {
                    anchors.centerIn:parent
                    width:row.width+2*focusMotion.outset; height:row.height+2*focusMotion.outset
                    Shadow {
                        visible:opacity>0; opacity:focusMotion.fill
                        shapeW:parent.width; shapeH:parent.height
                        radius:shapeH/2; blur:62; dy:22.5; strength:.31
                    }
                    Rectangle {
                        anchors.fill:parent; radius:height/2; antialiasing:true
                        color:Qt.tint(Styles.listFill.dark,Qt.rgba(1,1,1,focusMotion.fill))
                    }
                }
                UiText {
                    id:label
                    anchors.verticalCenter:parent.verticalCenter
                    x:row.done ? (parent.width-width)/2 : 29
                    text:modelData; font:Style.face(row.done ? 29 : 36, Font.Medium)
                    color:Qt.rgba(1-focusMotion.fill,1-focusMotion.fill,1-focusMotion.fill,1)
                }
                UiText {
                    anchors.right:parent.right; anchors.rightMargin:66; anchors.verticalCenter:parent.verticalCenter
                    width:parent.width-label.width-110; horizontalAlignment:Text.AlignRight; elide:Text.ElideRight
                    text:index===0 ? sheet.draftName : ""
                    color:row.ink; font: Style.face(36, Font.Normal)
                }
                SymbolIcon {
                    visible:!row.done; profile:"settings"; symbol:visible ? "chevron.right" : ""
                    anchors.right:parent.right; anchors.rightMargin:28; anchors.verticalCenter:parent.verticalCenter
                    width:24; height:33; ink:row.ink
                }
                MouseArea { anchors.fill:parent; onClicked:{sheet.cursor=index;sheet.activate();} }
            }
        }
        Rectangle {
            x:1058; y:194; width:660; height:692; radius:48; color:"#20ffffff"; antialiasing:true
            ProfileAvatar {
                anchors.horizontalCenter:parent.horizontalCenter; y:84; width:152; caption:false
                person:({name:sheet.draftName,image:sheet.draftImage})
            }
            UiText {
                y:270; width:540; x:60; text:sheet.draftName; elide:Text.ElideRight
                horizontalAlignment:Text.AlignHCenter; color:"white"; font: Style.face(34, Font.DemiBold)
            }
            UiText {
                x:76; width:508; y:352; wrapMode:Text.WordWrap; horizontalAlignment:Text.AlignHCenter
                text:Ui.text("You can arrange apps and folders on your Home Screen without changing anyone else’s layout.")
                color:"#aaffffff"; font: Style.face(26, Font.Normal)
            }
        }
    }
}
