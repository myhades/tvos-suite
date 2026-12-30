import QtQuick 2.9
import "../screensaver"
import "../ui"
import "../design/materials/MaterialStyles.js" as Styles
import "../design/motion/Curves.js" as Motion

// The settings surface covers the launcher immediately. Its controls can fade independently.
Item {
    id: view
    width: 1920
    height: 1080

    property bool opened: false
    property bool suspendFocus: false
    property bool fastVerticalHold: false
    property real reveal: 0
    property string appearance: 'Automatic'
    property bool daylight: new Date().getHours() >= 7 && new Date().getHours() < 19
    readonly property bool light: appearance === 'Light' || (appearance === 'Automatic' && daylight)
    readonly property real lightMix: appearanceFade.running ? appearanceFade.mix : (light ? 1 : 0)
    property Item saverTexture
    readonly property color baseColor: Accessibility.opaque ? Style.opaqueBackdrop(lightMix) : Qt.tint('#1c1c1c', Qt.rgba(178/255, 177/255, 179/255, lightMix))
    property bool appearanceReady: false
    Component.onCompleted: appearanceReady = true
    onLightChanged: if (appearanceReady && opened && reveal > 0 && appearanceFade) appearanceFade.begin(light)
    readonly property color illustrationColor: light ? '#4d000000' : '#40ffffff'
    readonly property color titleColor: Accessibility.contrast ? (light ? '#b3000000' : '#ccffffff') : light ? '#66000000' : '#40ffffff'
    readonly property color groupColor: Accessibility.contrast ? (light ? '#ad000000' : '#ccffffff') : light ? '#66000000' : '#4dffffff'
    readonly property color noteColor: Accessibility.contrast ? (light ? 'black' : 'white') : light ? '#99000000' : '#82ffffff'
    readonly property color rowColor: light ? Styles.listFill.light : Styles.listFill.dark
    readonly property color labelColor: light ? 'black' : 'white'
    // Light rows already draw their fill. tvOS applies 40% black to both value and chevron.
    readonly property color secondaryColor: Accessibility.contrast ? (light ? '#a6000000' : '#caffffff') : light ? '#66000000' : Qt.tint(rowColor, '#4dffffff')
    readonly property color focusedSecondary: Accessibility.contrast ? '#707070' : '#999999'
    visible: opened || reveal > 0
    enabled: opened
    property bool pointerEnabled: true
    property point lastPointer: Qt.point(-1, -1)
    property int currentSlot: 0
    property int direction: 1
    property real titleMix: 1
    // Elapsed ms to the observed travel on both push and pop, in the 200 px slide.
    readonly property var travelTiming: Motion.timingForSamples(
        [0, 28, 78, 117, 192, 297, 412, 478, 528, 578, 650],
        [0, .03, .13, .25, .50, .75, .90, .95, .975, .99, 1])
    readonly property real progress: Motion.progressAt(travelTiming, titleMix)
    property int heldIndex: -1
    readonly property bool transitioning: slide.running
    property int pendingKey: 0
    signal deferredKeyReady(int key)
    readonly property var currentPanel: currentSlot === 0 ? first : second
    readonly property var otherPanel: currentSlot === 0 ? second : first
    readonly property var page: currentPanel.page
    // Text adjustment is a depth change. Both pages stay centered, with
    // the outgoing device mark growing from x=255 to x=0 in the first 300 ms.
    readonly property bool adjusting: !!page.adjustment || !!otherPanel.page.adjustment
    property real passcodeMix: 0
    readonly property var adjustmentTiming: Motion.settingsDepth
    readonly property real adjustmentMix: !adjusting ? 0 :
        Motion.progressAt(adjustmentTiming, page.adjustment ? titleMix : 1-titleMix)
    readonly property real adjustmentZoom: Accessibility.reduced ? 0 : adjustmentMix
    Loader {
        anchors.fill: parent; z: 2
        active: view.adjustmentMix > 0
        opacity: view.reveal * view.adjustmentMix
        scale: Accessibility.reduced ? 1 : .80 + .20 * view.adjustmentZoom
        sourceComponent: TextAdjustment {
            light: view.light
            model: view.page.adjustment ? view.page : view.otherPanel.page
        }
    }
    readonly property bool showGlobe: page.illustration === 'globe' || currentPanel.selection.illustration === 'globe'
    readonly property string artworkName: currentPanel.selection.illustration || page.illustration || ''
    property real chooserShift: 0
    property real chooserObscure: 0
    readonly property string outgoingArt: otherPanel.selection.illustration || otherPanel.page.illustration || ''
    readonly property real artMix: transitioning && outgoingArt !== artworkName ? progress : 1
    readonly property real saverPresence: (artworkName.indexOf('saver:') === 0 ? artMix : 0) +
                                          (outgoingArt.indexOf('saver:') === 0 ? 1 - artMix : 0)
    readonly property alias illustration: deviceBox
    readonly property int index: currentPanel.rowIndex
    signal hovered(int row)
    signal clicked(int row)

    property bool preparingRoot: false
    property var catalog
    property bool canPrefetch: false
    // Let Qt decode the full-resolution illustration off the navigation
    // path. The page uses the same URL and stays synchronous on a cold jump.
    Image {
        visible: false
        asynchronous: true
        source: nextPage.request === 'saver' ? '../../assets/ui/screen-saver/landscape.png' : ''
    }
    GlyphWarmup {
        id: nextPage
        request: {
            if (!view.canPrefetch || !view.catalog || view.transitioning || view.suspendFocus) return ''
            var selected = view.currentPanel.selection
            if (view.currentPanel.pageId === 'preferences' && selected.choices) return 'choice:' + view.index
            return /^(preferences|accounts|av|saver|airplay-home|remote|apps|system|about|audioOutput|airplaySpeakers)$/.test(selected.page)
                ? selected.page : ''
        }
        onPrepare: {
            // Only static or already cached data. Always rebuild the actual
            // page on activation so pending actions and device values are fresh.
            var selected = view.currentPanel.selection
            var next = request.indexOf('choice:') === 0
                ? view.catalog.choicePage(selected, selected.choices.slice(0, view.currentPanel.retainedRows))
                : view.catalog.pageFor(request)
            var labels = '', twoLines = '', values = '', groups = ''
            for (var i = 0; i < Math.min(next.rows.length, view.currentPanel.retainedRows); ++i) {
                var row = next.rows[i]
                if (row.hidden) continue
                if (next.twoLineRows || row.twoLine) twoLines += row.label || ''
                else labels += row.label || ''
                groups += row.group || ''
                if (typeof row.value === 'string') values += row.value
            }
            add(next.title, Style.pageTitle(next.title))
            add(groups, Style.settingsSection)
            add(labels, Style.rowLabel(labels, false))
            add(twoLines, Style.settingsTwoLineLabel)
            add(values, Style.rowValue(values))
            var note = next.rows.length && next.rows[0].note
            if (typeof note === 'string') add(note, Style.pageHint(note))
            begin()
        }
    }
    function prepareRoot(model) {
        if (opened || reveal > 0 || currentSlot !== 0 || first.pageId) return;
        preparingRoot = true;
        first.populate('top', model, 0);
        second.reserved = true;
    }
    function reset(nextId) {
        slide.stop();
        heldIndex = -1;
        pendingKey = 0;
        currentSlot = 0;
        titleMix = 1;
        // present() still refreshes labels, actions and device-specific rows.
        if (nextId !== 'top' || first.pageId !== 'top' || first.rowIndex !== 0 || first.scrollOffset !== 0) {
            preparingRoot = false;
            first.clear();
        }
        second.clear();
    }
    function present(id, model, selected, dir, savedOffset) {
        if (id === currentPanel.pageId || !dir || !currentPanel.pageId) {
            currentPanel.populate(id, model, selected, savedOffset);
            return;
        }
        heldIndex = -1;
        slide.stop();
        pendingKey = 0;
        var nextSlot = 1 - currentSlot;
        currentPanel.departingFromPress = dir > 0;
        otherPanel.departingFromPress = false;
        direction = dir;
        titleMix = 0;
        slide.startedAt = Date.now();
        otherPanel.populate(id, model, selected, savedOffset);
        currentSlot = nextSlot;
        slide.start();
    }
    function selectRow(n) {
        if (index !== n) heldIndex = -1;
        currentPanel.selectRow(n);
    }
    function holdRow() {
        if (opened && !transitioning && !currentPanel.selection.plain && !currentPanel.selection.hidden) heldIndex = index;
    }
    function iconSourceFor(id) {
        var shown = appArt.shown;
        return shown.app && shown.app.id === id ? shown.iconSource : '';
    }
    function releaseRow() {
        var activate = opened && heldIndex >= 0 && heldIndex === index && !currentPanel.selection.readOnly;
        heldIndex = -1;
        return activate;
    }
    onOpenedChanged: {
        if (opened) preparingRoot = false;
        else { heldIndex = -1; pendingKey = 0; appearanceFade.stop(); }
    }

    // The ink switches on selection. Drive the surface by elapsed time even if the TV skips a frame.
    Timer {
        id: appearanceFade
        interval: 1; repeat: true
        property real mix: 0
        property real fromMix: 0
        property double startedAt: 0
        readonly property var timing: Motion.timingForSamples(
            [0, 35, 74, 111, 167, 246, 329, 381, 440, 500],
            [0, .01, .10, .25, .50, .75, .90, .95, .99, 1])
        function begin(toLight) {
            fromMix = running ? mix : (toLight ? 0 : 1);
            mix = fromMix;
            startedAt = Date.now();
            start();
        }
        onTriggered: {
            var t = (Date.now() - startedAt) / timing.duration;
            if (t >= 1 || t < 0) { stop(); return; }
            mix = fromMix + ((view.light ? 1 : 0) - fromMix) * Motion.progressAt(timing, t);
        }
    }

    Timer {
        id: slide
        interval: 1; repeat: true
        property double startedAt: 0
        onTriggered: {
            var elapsed = Date.now() - startedAt;
            var timing = view.adjusting ? view.adjustmentTiming : view.travelTiming;
            view.titleMix = elapsed < 0 ? 1 : Math.min(1, elapsed / timing.duration);
            if (view.titleMix === 1) {
                stop();
                view.otherPanel.clear();
                var key = view.pendingKey;
                view.pendingKey = 0;
                if (key && view.opened) view.deferredKeyReady(key);
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        opacity: view.opened ? 1 : view.reveal
        color: view.baseColor
        SaverWallpaper {
            id: wallpaper
            source: view.saverTexture
            visible: !Accessibility.opaque && !!source && source.hasFrame
            base: view.baseColor
        }
    }
    Item {
        id: controlsLayer
        anchors.fill: parent
        opacity: (1 - view.chooserObscure) * (1 - view.adjustmentMix) * (1-view.passcodeMix)
        scale: 1 + .34 * Math.max(view.adjustmentZoom, Accessibility.reduced ? 0 : view.passcodeMix)
        visible: opacity > 0
        transform: Translate { x: -200 * view.chooserShift }
    }
    Rectangle {
        id: deviceBox
        parent: controlsLayer
        readonly property bool compact: Accessibility.large && !view.showGlobe && view.artworkName === "" && !appArt.presence
        width: compact ? 296 : 540; height: width; radius: width * 115 / 540
        x: 525 - width/2; y: compact ? 182 : 237
        visible: !view.showGlobe && opacity > 0
        antialiasing: true; opacity: view.reveal * (1 - appArt.presence) * (1 - view.saverPresence)
        color: view.illustrationColor
        Image {
            id: deviceMark
            visible: false
            source: "../../assets/ui/settings-device-mark.png"
            smooth: true
        }
        ShaderEffect {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -1; anchors.verticalCenterOffset: -8
            width: parent.width * 129 / 540; height: parent.width * 140 / 540
            property size sampleStep: Qt.size(0.225 / width, 0.225 / height)
            property variant source: deviceMark
            property color tint: view.baseColor
            property variant wall: view.saverTexture
            property bool textured: !Accessibility.opaque && !!wall && wall.hasFrame
            property rect region: Qt.rect((deviceBox.x+x)/view.width,(deviceBox.y+y)/view.height,width/view.width,height/view.height)
            // Integrate the original mask directly, without a small intermediate layer.
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform highp vec2 sampleStep;
                uniform lowp vec4 tint;
                uniform sampler2D wall;
                uniform highp vec4 region;
                uniform bool textured;
                " + wallpaper.grade + "
                uniform lowp float qt_Opacity;
                void main() {
                    highp float coverage = 0.0;
                    for (int y = 0; y < 4; ++y) {
                        for (int x = 0; x < 4; ++x) {
                            highp vec2 delta = (vec2(float(x), float(y)) - 1.5) * sampleStep;
                            coverage += texture2D(source, qt_TexCoord0 + delta).a;
                        }
                    }
                    highp vec2 uv = region.xy + qt_TexCoord0 * region.zw;
                    lowp vec4 ink = textured ? vec4(settingsColor(texture2D(wall, uv).rgb, tint.rgb), 1.) : tint;
                    gl_FragColor = ink * (coverage / 16.0) * qt_Opacity;
                }"
        }
    }
    Repeater {
        parent: controlsLayer
        model: 2
        delegate: Loader {
            id: artLayer
            readonly property string name: index === 0 ? view.artworkName : view.outgoingArt
            anchors.centerIn: deviceBox
            opacity: view.reveal * (index === 0 ? view.artMix : 1 - view.artMix)
            active: view.visible && opacity > 0 && name.indexOf('saver:') === 0
            sourceComponent: ScreenSaverIllustration { art: artLayer.name.slice(6); theme: view }
        }
    }
    SettingsAppArtwork {
        id: appArt
        parent: controlsLayer
        anchors.centerIn: deviceBox
        width: view.currentPanel.selection.aerialStorage ? 800 : 400
        height: view.currentPanel.selection.aerialStorage ? 450 : 240
        cornerRadius: view.currentPanel.selection.aerialStorage ? 30 : 42
        opacity: view.reveal * presence
        requested: {
            if (!view.opened) return null;
            var row = view.currentPanel.selection;
            var photo = row.thumbnail && row.thumbnail();
            if (photo) return {id: row.artworkId, tile: photo};
            return view.page.appArtwork || row.appArtwork || null;
        }
    }
    Canvas {
        parent: controlsLayer
        visible: view.showGlobe; opacity: view.reveal
        property color ink: view.illustrationColor
        onInkChanged: requestPaint()
        x: 279; y: 262; width: 492; height: 492
        // Meridians and parallels share the same circular boundary.
        onPaint: {
            var ctx = getContext('2d');
            ctx.clearRect(0, 0, width, height);
            ctx.save(); ctx.scale(width / 100, height / 100);
            ctx.strokeStyle = ink; ctx.lineWidth = 3.15; ctx.lineCap = 'round';
            ctx.beginPath(); ctx.arc(50, 50, 48, 0, 2 * Math.PI); ctx.stroke();
            ctx.beginPath(); ctx.ellipse(27.5, 2, 45, 96); ctx.stroke();
            ctx.beginPath(); ctx.moveTo(50, 2); ctx.lineTo(50, 98);
            ctx.moveTo(2, 50); ctx.lineTo(98, 50);
            ctx.moveTo(16, 16); ctx.bezierCurveTo(34, 30, 66, 30, 84, 16);
            ctx.moveTo(16, 84); ctx.bezierCurveTo(34, 70, 66, 70, 84, 84);
            ctx.stroke(); ctx.restore();
        }
    }
    SettingsList { id: first; parent: controlsLayer; host: view; slot: 0 }
    SettingsList { id: second; parent: controlsLayer; host: view; slot: 1 }
}
