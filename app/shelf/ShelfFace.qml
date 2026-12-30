import QtQuick 2.9
import "../design/focus"
import "../home"
import "../ui"
import "ShelfMotion.js" as Motion
import "../data/TopShelf.js" as TopShelf
import "../design/materials/Dither.js" as Dither

PosterViewport {
    id: face
    property var homeView
    property Item hiddenPoster
    property real landingInk: 0
    function focusedPoster() {
        if (followedCard < 0) return null;
        var slot = cards.itemAt(followedCard + (loopBanners ? 1 : 0));
        return slot ? slot.item : null;
    }
    property var scene: null
    readonly property bool brandLoaded: markImage.status===Image.Ready || markImage.status===Image.Error
    property bool active: false
    readonly property bool wall: !!scene && scene.style === 'row'
    readonly property bool heading: !!scene && scene.style === 'carousel'
    y: wall ? homeView.dockShift : 0
    height: wall ? 760 : 1080
    property bool groupWithPicture: false
    property bool immediateAppearance: false
    z: groupWithPicture ? 2 : active ? 1 : 0
    readonly property bool hasContent: wall || heading || !!(scene && scene.mark)
    property real faceOpacity: active && hasContent ? 1 : 0
    opacity: (paging || groupWithPicture) && hasContent ? 1 : faceOpacity
    visible: opacity > 0 && !!pictureLayer && pictureLayer.visible
    enabled: active
    Behavior on faceOpacity { enabled: !face.immediateAppearance; NumberAnimation { duration: Motion.fadeMs; easing.type: Easing.Bezier; easing.bezierCurve: Motion.fadeCurve } }
    function cardAt(area, x, y) {
        for (var i = 0; i < cards.count; ++i) {
            var slot = cards.itemAt(i);
            var card = slot && slot.item;
            if (!card) continue;
            var point = card.mapFromItem(area, x, y);
            if (card.contains(point)) return slot.itemIndex;
        }
        return -1;
    }

    readonly property int followedCard: active && wall && homeView.selected === homeView.shelfApp &&
        homeView.apps[homeView.shelfApp] && homeView.apps[homeView.shelfApp].id === scene.appId ?
        Math.min(homeView.card, scene.items.length - 1) : -1

    property real scrollOffset: 0
    readonly property int firstVisibleCard: TopShelf.firstFullCard(scrollOffset, offsets, wall ? scene.items : [])
    readonly property real wallViewport: homeView.width - 2 * homeView.marginX
    readonly property int wallCount: wall ? scene.items.length : 0
    readonly property var offsets: TopShelf.wallLayout(wall ? scene.items : [], homeView.cardGap)
    readonly property bool inset: wall && wallCount > 0 && scene.items[0].shape === 'inset'
    readonly property bool loopBanners: inset && wallCount > 1
    readonly property var sections: wall && !inset ? TopShelf.wallGroups(scene.items) : []
    function followCard() {
        if (followedCard < 0 || !wallCount) { scroll.stop(); return; }
        var before = firstVisibleCard;
        scrollOffset = TopShelf.wallScroll(scrollOffset, followedCard, offsets, scene.items, wallViewport);
        var target = -scrollOffset;
        if (scroll.running && scroll.to === target) return;
        scroll.stop();
        if (loopBanners && Math.abs(before - firstVisibleCard) > 1 &&
                Math.abs(before - firstVisibleCard) === wallCount - 1) {
            strip.x += before > firstVisibleCard ? offsets[wallCount] : -offsets[wallCount];
        }
        if (strip.x !== target) {
            scroll.to = target;
            scroll.start();
        }
    }
    onFollowedCardChanged: followCard()
    onOffsetsChanged: followCard()
    onWallViewportChanged: followCard()
    // Spread the seven leading cards across the remaining dwell frames.
    // Entering early immediately lifts the limit, including on a looping row.
    property int stagedCards: 0
    Timer {
        interval: 12; repeat: true
        running: !face.pictureLayer && face.stagedCards < Math.min(7, face.wallCount)
        onTriggered: ++face.stagedCards
    }
    function prepare(next) {
        if (!pictureLayer && scene && scene.appId === next.appId && scene.items === next.items) return;
        scroll.stop();
        // Construct the slots, shape the group headings, then start the
        // first artwork on separate ticks. A live face bypasses staging.
        stagedCards = -1;
        pictureLayer = null;
        scrollOffset = 0;
        strip.x = 0;
        scene = next;
    }
    function enter(next, layer) {
        scroll.stop();
        scene = next;
        scrollOffset = next.style === 'row' ? TopShelf.wallScroll(0, homeView.card, offsets, next.items, wallViewport) : 0;
        strip.x = -scrollOffset;
        pictureLayer = layer;
        active = true;
    }

    // Blur the title/mark with its underlying image; the wall moves as a separate strip.
    readonly property real brandFrost: !wall && hasContent ? homeView.gridFrost : 0
    Item {
        id: branding
        width: 1920; height: face.height
        Item {
            id: shelfMark
            readonly property bool flat: !!(face.scene && face.scene.flatMark)
            anchors.horizontalCenter: parent.horizontalCenter; y: 375 - height / 2
            height: flat ? 480 : 400; width: flat ? height * 5 / 3 : 780
            Image {
                id: markImage
                anchors.fill: parent
                source: face.scene && face.scene.mark || ''
                asynchronous: true; smooth: true; fillMode: Image.PreserveAspectFit
                visible: !shelfMark.flat
            }
            ShaderEffect {
                anchors.fill: parent
                visible: shelfMark.flat && markImage.status === Image.Ready
                property variant source: markImage
                // Separate the matte first so softening the metal does not erode the tooth edges.
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform lowp float qt_Opacity;
                    void main() {
                        highp vec3 pixel = texture2D(source, qt_TexCoord0).rgb;
                        highp vec3 matte = texture2D(source, vec2(0.01, qt_TexCoord0.y)).rgb;
                        highp vec3 diff = abs(pixel - matte);
                        highp float alpha = smoothstep(0.012, 0.085, max(diff.r, max(diff.g, diff.b)));
                        highp vec3 rgb = clamp(pixel - matte * (1.0 - alpha), vec3(0.0), vec3(alpha));
                        highp vec3 metal = rgb / max(alpha, 0.001);
                        highp float luminance = dot(metal, vec3(0.2126, 0.7152, 0.0722));
                        highp float gain = 0.85 * luminance + 0.10 * smoothstep(0.96, 1.0, luminance);
                        gl_FragColor = qt_Opacity * vec4(rgb * gain, alpha);
                    }"
            }
        }
        TitleMark {
            // Keep the same title on the artwork as the Dock moves out and the pager appears.
            readonly property bool needsClearance: !!scene && scene.pageIndex > 0 && y + height - inkHeight < 590
            x: 90 + (needsClearance ? 105 : 0)
            y: 500; width: 680; height: 220
            maxW: width; maxH: height
            visible: face.heading
            scene: visible ? face.scene : null
        }
    }
    // Capture the premultiplied mark before applying the drawer radius and dimming.
    readonly property bool hasBrand: !!scene && (!!scene.mark || scene.style === 'carousel')
    ShaderEffectSource {
        id: sharpBrand
        sourceItem: face.hasBrand ? branding : null
        hideSource: true; visible: false; smooth: true
    }
    Loader {
        id: diffuseBrand
        width: branding.width; height: branding.height
        active: face.hasBrand && face.visible && face.brandFrost > 0
        visible: false
        sourceComponent: DrawerBlur { scene: branding; original: sharpBrand; amount: face.brandFrost }
    }
    ShaderEffect {
        width: branding.width; height: branding.height
        visible: face.hasBrand
        property variant source: diffuseBrand.item ? diffuseBrand.item.currentTexture : sharpBrand
        property real shade: !face.wall && face.hasContent ? homeView.gridShade : 0
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform mediump sampler2D source;
            uniform highp float shade;
            uniform lowp float qt_Opacity;
            " + Dither.shader + "
            void main() {
                highp vec4 col = texture2D(source, qt_TexCoord0) * qt_Opacity;
                if (shade > 0.0 && col.a > 0.0) {
                    col.rgb *= 1.0 - 0.48 * shade;
                    col = ditherSdr(col);
                }
                gl_FragColor = col;
            }"
    }
    Repeater {
        model: face.pictureLayer || face.stagedCards >= 0 ? face.sections.length : 0
        UiText {
            id: headingLabel
            objectName: "wallHeading"
            readonly property var group: face.sections[index]
            readonly property bool placed: !!group && face.wall && group.end < face.scene.items.length &&
                                           group.end + 1 < face.offsets.length
            visible: placed
            readonly property bool portrait: placed && group.item.shape === 'poster'
            readonly property real start: placed ? face.offsets[group.start] : 0
            readonly property real end: placed ? face.offsets[group.end] + TopShelf.cardWidth(face.scene.items[group.end].shape) : 0
            readonly property int baseSize: naturalTitle.font.pixelSize
            TextMetrics {
                id: naturalTitle
                font: Style.face(headingLabel.portrait ? 50 : 44, Font.DemiBold)
                text: headingLabel.text
            }
            TextMetrics { id: fittedTitle; font: headingLabel.font; text: headingLabel.text }
            width: Math.min(end - start, Math.ceil(fittedTitle.advanceWidth))
            x: homeView.marginX + TopShelf.headingOrigin(-strip.x, start, end, width) + strip.x
            // Align every group to the same baseline, including groups with fitted or mixed-script titles.
            // The 1080p references place wide title ink 17–22 px above the poster and portrait descenders 13 px above it.
            y: (portrait ? 169 : 155) - baselineOffset + headingMotion.topOffset
            elide: Text.ElideRight
            maximumLineCount: 1
            text: !group ? '' : group.item.sectionTitleKey ? Ui.text(group.item.sectionTitleKey) :
                  group.item.sectionTitle === undefined ? Ui.text('Top Shows') : Ui.spaced(group.item.sectionTitle)
            font.weight: naturalTitle.font.weight
            font.pixelSize: Math.max(Math.round(baseSize * 0.8),
                                     Math.floor(baseSize * Math.min(1, (end - start) / Math.max(1, naturalTitle.advanceWidth))))
            color: homeView.lightWall ? '#8c000000' : '#5cffffff'
            PosterFocusMotion {
                id: headingMotion
                portrait: headingLabel.portrait
                posterHeight: portrait ? 450 : 472
                readonly property real labelStart: TopShelf.headingOrigin(face.scrollOffset, headingLabel.start, headingLabel.end, headingLabel.width)
                readonly property int cardIndex: face.followedCard
                focused: headingLabel.placed && homeView.mode === 'shelf' && cardIndex >= group.start && cardIndex <= group.end &&
                         face.offsets[cardIndex] < labelStart + headingLabel.width &&
                         face.offsets[cardIndex] + TopShelf.cardWidth(face.scene.items[cardIndex].shape) > labelStart
                pressed: focused && homeView.pressTarget === 'card'
            }
        }
    }
    Item {
        id: strip
        NumberAnimation {
            id: scroll
            readonly property bool portrait: face.wall && face.followedCard >= 0 && face.followedCard < face.scene.items.length &&
                                             face.scene.items[face.followedCard].shape === 'poster'
            target: strip; property: "x"
            duration: portrait ? Motion.portraitWall.duration : 400
            easing.type: Easing.Bezier
            easing.bezierCurve: portrait ? Motion.portraitWall.curve : [1/3, 1, 2/3, 1, 1, 1]
        }
        Repeater {
            id: cards
            model: face.wallCount + (face.loopBanners ? 2 : 0)
            Loader {
                id: holder
                // Neighbours outside the viewport needn't delay the first
                // visible row. Crossing its margin promotes a pending card.
                asynchronous: !face.pictureLayer || (itemIndex !== face.followedCard &&
                    x + strip.x > homeView.width + homeView.marginX)
                readonly property int slot: face.loopBanners ? index - 1 : index
                readonly property int itemIndex: face.loopBanners ? (slot + face.wallCount) % face.wallCount : slot
                readonly property bool nearTarget: (face.loopBanners && (itemIndex === 0 || itemIndex === face.wallCount - 1)) ||
                    (slot >= face.firstVisibleCard - 2 && slot <= face.firstVisibleCard + 6)
                // The scroll target can outrun the visible strip during key repeats.
                // Keep both the destination and the outgoing cards until they clear it.
                x: homeView.marginX + (slot < 0 ? -face.offsets[1] : face.offsets[slot])
                active: face.wall && (face.pictureLayer || slot < face.stagedCards) &&
                        (nearTarget || itemIndex === face.followedCard ||
                        (x+strip.x > -homeView.width && x+strip.x < homeView.width+homeView.marginX))
                z: item && item.focused ? 2 : 0
                sourceComponent: Card {
                    id: posterTile
                    opacity: face.hiddenPoster === posterTile ? face.landingInk : 1
                    y: face.inset ? 105 : item.shape === 'poster' ? 192 : 176
                    width: TopShelf.cardWidth(item.shape)
                    height: face.inset ? 560 : item.shape === 'poster' ? 450 : 472
                    item: face.scene.items[holder.itemIndex]
                    lightGround: !!homeView.lightWall
                    onArtworkFailed: face.homeView.shelfImageFailed(item, address)
                    loadArtwork: !face.pictureLayer || face.active || face.opacity > 0
                    readyTexture: !item.shape || item.shape === 'hdtv' ? face.homeView.wallTexture(face.scene.slot, holder.itemIndex, item.card) : null
                    focused: homeView.mode === 'shelf' && holder.itemIndex === face.followedCard
                    pressed: focused && homeView.pressTarget === 'card'
                }
            }
        }
    }
}
