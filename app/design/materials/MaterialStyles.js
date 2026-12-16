.pragma library

// Dimensions use the 1920 × 1080 design canvas. Rim gain modulates only the
// reflected light. Tint/frost affect the fill without fading text or icons.
var clearGlass = {
    bodyFrost: 0.55, bodyEdge: 36, band: 18, bend: 51,
    tint: "transparent", darken: 0, rimGain: 1, trim: 0,
    refractive: true
};
var dock = clearGlass;
var notification = {
    blurScale: 0.60, band: 13, bend: 26, reflectionReach: 13, lightSpan: 16,
    tone: Qt.vector3d(0.81, 0.74, 0.059), shadowTone: Qt.vector3d(2.3, 2.6, 0.024),
    highlightLimit: 0.695, rimGain: 1
};
var status = {blurScale: 1.1, bandPerRadius: 0.60, bendPerRadius: 0.93,
              tone: Qt.vector3d(0.78, 0.094, 1.28)};
// The pager samples a small patch across each plate. Tone is luma gain, chroma gain, and lift.
var pager = {sampleSpan: 0.24, arrowTone: Qt.vector3d(0.59, 0.72, -0.061),
             dotsTone: Qt.vector3d(0.48, 0.80, 0)};
var swipeHint = Object.assign({}, clearGlass, {refractive: false, rimGain: 0, bodyFrost: 0, frost: 0.22});

// Panel tone stores luminance transmission, chroma transmission and neutral lift.
var menu = {blur: 1, band: 24, bend: 30, tone: Qt.vector3d(0.37, 0.79, 0.085)};
var alertDark = {blur: 1.28, band: 34, bend: 32, tone: Qt.vector3d(0.242, 0.47, 0.064)};
var alertLight = {blur: 0.82, band: 22, bend: 48, tone: Qt.vector3d(0.329, 0.467, 0.481)};
var folderRim = {band: 14, bend: 15, trim: 1, rimGain: 1};

// Black scrim opacity at the top, at the lower stop, and its height in scene pixels.
var centerScrim = Qt.vector3d(0.50, 0.30, 180);
// Tone is (luminance gain, lift, chroma). External transmission accounts
// for the compositor's contribution and does not apply to a local scene.
// Small controls over live PiP use a shallower lens and retain local colour.
var pictureControls = {band: 10, bend: 9, rimGain: 1.15, rimWidth: 1, blurSpread: 9,
                       rimClarity: .15, flatRimOpacity: .18, transmission: 0,
                       tone: Qt.vector3d(.69, .09, .78)};
var control = {band: 20, bend: 44, rimGain: 1, rimWidth: 1, blurSpread: 6.4, rimClarity: 0.25, flatRimOpacity: 0.18,
               tone: Qt.vector3d(0.541, 0.096, 0.876),
               nestedTone: Qt.vector3d(0.50, 0.123, 1.18), transmission: 0.26};
var headerDisc = {rimGain: 0.84, directionPower: 3.2, falloff: 1.2};

var folderBackdrop = {spread: 1.06, contrast: 0.56, lift: 0.188, chroma: 0.78};
var artworkBackdrop = {spread: 1.35, contrast: 1, lift: 0, chroma: 1};
var cameraBackdrop = {spread: 1.15, contrast: 0.76, lift: 0.012, chroma: 0.90};
var darkEditor = {spread: 1.06, contrast: 0.48, lift: 0.045, chroma: 0.68};
var lightEditor = Object.assign({}, darkEditor, {lift: 0.36});

// Flat and prefiltered surfaces use the existing scene or compositor. They do
// not allocate a new offscreen blur pass merely to draw their foreground.
var movieAction = {shade: 0.44, focusWhite: 0.90};
var folder = {tileLift: 0.13, focusLift: 0.12, tileOpacity: 0.89, panelTone: 0.245, panelOpacity: 0.29};
var folderTitle = {tone: 0.18, focusGain: 0.75, opacity: 0.75, focusOpacityGain: 0.22};
var editorFill = {light: Qt.rgba(1, 1, 1, 0.38), dark: Qt.rgba(0, 0, 0, 0.30)};
// tvOS 26 Beta 3, 04:50.62. Dark screen ~16/255, track ~38, fill ~183.
var volume = {blurScale: .45, tone: Qt.vector3d(.49, 1.22, .112), fillLift: .68, trackLift: .13, rim: .25,
              refraction: 1.39, bevel: .46};
var switcher = {light: "#49474a", dark: "#212123", wallpaperMix: 0.026, blur: 64, cardEdge: 4, edgeOpacity: 0.23};
