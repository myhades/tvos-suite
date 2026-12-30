import QtQuick 2.9
import "../home"
import "../ui"
import "ShelfMotion.js" as Motion
import "../design/materials/SceneSampling.js" as SceneSampling
import "../design/materials/Dither.js" as Dither

// Sharp art is decoded once. Blur a small GPU copy and share both textures with Glass.
Item {
    id: picture
    width: 1920
    height: 1080

    property var scene: null
    property real progress: 1
    property int direction: 0
    property var backdrop
    property real dockOffset: 0
    readonly property bool compositeWall: backdrop.wallDissolve && entering
    layer.enabled: compositeWall
    opacity: compositeWall ? progress : 1
    readonly property bool paging: backdrop.pageDirection !== 0
    readonly property bool entering: backdrop.front === picture
    readonly property real offset: paging ? backdrop.pageOffset(entering) : dockOffset
    readonly property bool onRight: (backdrop.pageDirection > 0) === entering
    readonly property real clipLeft: paging && onRight ? width * backdrop.pageEdge : 0
    readonly property real clipRight: paging && !onRight ? width * backdrop.pageEdge : width
    readonly property real pictureShift: gradient ? 0 : offset / width
    function beginEntry(dir) {
        slide.stop();
        direction = dir;
        dockOffset = Motion.travel * dir;
        if (dir) slide.start();
    }
    NumberAnimation { id: slide; target: picture; property: "dockOffset"; to: 0; duration: Motion.slideMs; easing.type: Easing.OutExpo }
    property string src: ''
    property string shelfIcon: ''
    property color iconColor: '#3a3c46'
    // Publish one composed frame to the screen, Dock refraction and every blur pass.
    readonly property string clip: scene && scene.appId === 'com.apple.appletv' &&
                                   scene.style === 'carousel' && scene.item && scene.item.preview || ''
    readonly property bool playingPreview: !!movie.item && movie.item.playing
    Loader {
        id: movie
        anchors.fill: parent
        visible: false
        active: !!picture.clip && picture.entering && picture.backdrop.canPlay &&
                !picture.paging && picture.progress >= 1 && sharpImg.status === Image.Ready
        source: active ? picture.backdrop.player : ''
        asynchronous: true
        onLoaded: {
            item.sound = Qt.binding(function() { return picture.entering && picture.backdrop.previewSound && !picture.paging })
            item.prepare(picture.clip, sharpImg, picture.scene.item.id)
        }
    }
    onClipChanged: if (movie.item && clip) movie.item.prepare(clip, sharpImg, scene.item.id)
    readonly property Item artwork: movie.item && movie.item.playing ? movie.item : backdrop.fitPhotos ? photoBackdrop.item :
                                    shelfIcon && iconBackdrop.item ? iconBackdrop.item : sharpImg
    property bool wallGround: false
    readonly property bool needsScrim: !wallGround && !(scene && scene.darkSystemShelf)
    property var sceneGradient: null
    readonly property var gradient: wallGround ? backdrop.appearanceGround : sceneGradient
    property color topColor: gradient ? gradient[0] : '#000'
    property color bottomColor: gradient ? gradient[1] : '#000'
    // Settings applies its own overlay on the current drawer appearance.
    property real frostLevel: 0
    // Decoded size of the art (test: 3840x2160).
    property size artSize: Qt.size(1920, 1080)

    readonly property bool ready: backdrop.fitPhotos ? !!photoBackdrop.item && photoBackdrop.item.status === Image.Ready :
                                  shelfIcon ? !!iconBackdrop.item && (iconBackdrop.item.status === Image.Ready ||
                                               iconBackdrop.item.status === Image.Error) : !!gradient || sharpImg.status === Image.Ready
    readonly property bool failed: backdrop.fitPhotos ? !!photoBackdrop.item && photoBackdrop.item.status === Image.Error :
                                   !shelfIcon && !gradient && sharpImg.status === Image.Error
    // The wall keeps its neutral ground as focus moves between cards.
    readonly property bool wall: !!scene && scene.style === 'row'
    readonly property real drawerFrost: wall ? 0 : backdrop.gridFrost
    readonly property real brightness: wallGround ? 1 : 1 - (gradient ? 0.48 : 0.36) * backdrop.gridShade
    readonly property variant sharp: gradient ? gradTex : posterFrost.item ? posterFrost.item.currentTexture : artwork
    readonly property variant frost: gradient ? gradTex : posterFrost.item ? posterFrost.item.texture : artwork
    readonly property variant localFrost: posterFrost.item ? posterFrost.item.coarseTexture : frost
    readonly property variant thumbnail: gradient ? gradTex : smallTex

    // Sharp art.
    Loader {
        id: photoBackdrop
        anchors.fill: parent; visible: false
        active: picture.backdrop.fitPhotos
        sourceComponent: PhotoSlide { source: picture.src; sourceSize: picture.artSize }
    }
    Loader {
        id: iconBackdrop
        anchors.fill: parent; visible: false
        active: !!picture.shelfIcon
        sourceComponent: IconTile {
            source: picture.shelfIcon; color: picture.iconColor; decorate: false
            iconHeight: 400; iconCenterY: 375
            layer.enabled: true
        }
    }
    Image {
        id: sharpImg
        anchors.fill: parent
        source: picture.gradient || picture.backdrop.fitPhotos ? '' : picture.src
        sourceSize: picture.artSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        // Only the compositor below paints the photo, including during a dissolve.
        visible: false
    }

    // Interpolate the gradient coordinate, not an already quantized colour. The
    // wall's gently curved field needs only a few hundred vertex evaluations.
    readonly property size groundMesh: wallGround ? Qt.size(24, 14) : Qt.size(1, 1)
    readonly property string groundVertex: "
        uniform highp mat4 qt_Matrix;
        uniform bool wallGround;
        attribute highp vec4 qt_Vertex;
        attribute highp vec2 qt_MultiTexCoord0;
        varying highp vec2 qt_TexCoord0;
        varying highp float groundT;
        void main() {
            highp vec2 p = qt_MultiTexCoord0;
            qt_TexCoord0 = p;
            groundT = wallGround ? 0.12 + 0.64*p.y + 0.22*p.x - 0.11*sin(4.2*p.x + 2.4*p.y) : p.y / 0.78;
            gl_Position = qt_Matrix * qt_Vertex;
        }"
    // Glass and hint sampling still use a cheap thumbnail. Never magnify its noise.
    ShaderEffect {
        id: gradSmall
        width: 192; height: 108; visible: false
        property bool wallGround: picture.wallGround
        property color upper: picture.topColor
        property color lower: picture.bottomColor
        mesh: picture.groundMesh
        vertexShader: picture.groundVertex
        fragmentShader: "
            varying highp float groundT;
            uniform highp vec4 upper;
            uniform highp vec4 lower;
            uniform lowp float qt_Opacity;
            void main() { gl_FragColor = mix(upper, lower, clamp(groundT, 0.0, 1.0)) * qt_Opacity; }"
    }
    ShaderEffectSource { id: gradTex; sourceItem: picture.gradient ? gradSmall : null; visible: false; smooth: true }

    // The hint samples a thumbnail; full-screen poster frost starts from the original art.
    ShaderEffectSource {
        id: smallTex
        sourceItem: picture.backdrop.fitPhotos ? null : picture.artwork
        textureSize: picture.wall ? Qt.size(192, 108) : Qt.size(128, 72)
        hideSource: true
        visible: false
        smooth: true
    }
    Loader {
        id: posterFrost
        anchors.fill: parent; visible: false
        active: (!!picture.src || !!picture.shelfIcon) && !picture.gradient && !picture.wall && !picture.backdrop.fitPhotos
        sourceComponent: DrawerBlur { scene: picture.artwork; original: picture.artwork; amount: picture.drawerFrost }
    }


    ShaderEffect {
        anchors.fill: parent
        property bool generated: !!picture.gradient
        property bool wallGround: picture.wallGround
        property color upper: picture.topColor
        property color lower: picture.bottomColor
        property variant sharpTex: picture.sharp
        property variant frostTex: picture.frost
        property real blurMix: picture.frostLevel
        property real light: picture.brightness
        property real scrim: picture.backdrop.wallDissolve ? (picture.needsScrim ? 1 : 0) : picture.backdrop.shelfScrim
        property real detail: picture.backdrop.detailShade
        property real dx: picture.pictureShift
        property real zoom: picture.backdrop.arrivalZoom
        property real progress: picture.compositeWall ? 1 : picture.progress
        property real wipeDirection: picture.entering ? picture.backdrop.pageDirection : 0
        property real wipeEdge: picture.backdrop.pageEdge
        mesh: picture.groundMesh
        vertexShader: picture.groundVertex
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            varying highp float groundT;
            uniform lowp float qt_Opacity;
            uniform bool generated;
            uniform highp vec4 upper;
            uniform highp vec4 lower;
            uniform mediump sampler2D sharpTex;
            uniform mediump sampler2D frostTex;
            uniform highp float blurMix;
            uniform highp float light;
            uniform highp float scrim;
            uniform highp float detail;
            uniform highp float dx;
            uniform highp float zoom;
            uniform lowp float progress;
            uniform highp float wipeDirection;
            uniform highp float wipeEdge;
            " + SceneSampling.shader + SceneSampling.detailScrim + Dither.shader + "
            void main() {
                highp vec4 col;
                if (generated) {
                    col = mix(upper, lower, clamp(groundT, 0.0, 1.0));
                } else {
                    highp vec2 uv = qt_TexCoord0;
                    if (zoom < 1.0) {
                        // The poster scales uniformly about the screen centre. Mirror only
                        // the newly exposed margins; shelfUV handles the horizontal axis.
                        uv = (uv - .5) / zoom + .5;
                        uv.y = 1.0 - abs(1.0 - abs(uv.y));
                    }
                    uv = shelfUV(uv, dx);
                    col = texture2D(sharpTex, uv);
                    if (blurMix > 0.0) col = mix(col, texture2D(frostTex, uv), blurMix);
                }
                highp float y = qt_TexCoord0.y * 1080.0;
                highp float top = 0.28 * max(1.0 - y / 216.0, 0.0);
                highp float bottom = 0.34 * max((y - 626.0) / 454.0, 0.0);
                highp float gain = light * (1.0 - scrim * (top + bottom));
                if (detail > 0.0) gain *= 1.0 - detail * detailScrim(y);
                highp float alpha = qt_Opacity * shelfBlend(qt_TexCoord0.x, progress, wipeEdge, wipeDirection);
                if (!generated && gain == 1.0 && blurMix == 0.0 && alpha == 1.0) {
                    gl_FragColor = col;
                } else {
                    col.rgb *= gain;
                    gl_FragColor = ditherSdr(col * alpha);
                }
            }"
    }
}
