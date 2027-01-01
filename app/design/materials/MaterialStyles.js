.pragma library

// Dimensions use the 1920 × 1080 design canvas. Rim gain modulates only the
// reflected light. Tint/frost affect the fill without fading text or icons.
// All glass tones use GlassLighting.transmitPanel: luma gain, chroma gain, lift.
// Lists composite over a flat colour. Buttons on glass sample the panel itself.
var listFill = {light: Qt.rgba(1,1,1,.20), dark: Qt.rgba(1,1,1,.10)};
var button = {
    focus: "white", focusInk: Qt.rgba(0,0,0,1), ink: "white",
    // Fit to tvOS 27.2 system buttons on the mountain and a grayscale ramp.
    // Dark appearance, unfocused. This is a linear approximation of vibrancy.
    glassTone: Qt.vector3d(.92,1.09,.092),
    lightFill: Qt.rgba(0,0,0,.10), darkFill: listFill.dark,
    accentAlpha: .20
};
var clearGlass = {
    bodyFrost: 0.55, bodyEdge: 36, band: 18, bend: 51,
    tint: "transparent", darken: 0, rimGain: 1, trim: 0,
    refractive: true
};
var dock = clearGlass;
// Banners and doorbell footers retain more background detail than the status capsule.
var notification = {
    blurScale: 1.28, transmission: 0.58, band: 16, bend: 27,
    tone: Qt.vector3d(0.78, 1.28, 0.094), colourTone: Qt.vector3d(0.78, 0.96, 0.048),
    highlightLimit: 0.695
};
var status = {blurScale: 1.1, bandPerRadius: 0.60, bendPerRadius: 0.93,
              tone: Qt.vector3d(0.78, 1.28, 0.094)};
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
// External transmission accounts
// for the compositor's contribution and does not apply to a local scene.
// Small controls over live PiP use a shallower lens and retain local colour.
var pictureControls = {band: 10, bend: 9, rimGain: 1.15, rimWidth: 1, blurSpread: 9,
                       rimClarity: .15, flatRimOpacity: .18, transmission: 0,
                       tone: Qt.vector3d(.69, .78, .09)};
var control = {band: 20, bend: 44, rimGain: 1, rimWidth: 1, blurSpread: 6.4, rimClarity: 0.25, flatRimOpacity: 0.18,
               tone: Qt.vector3d(0.541, 0.876, 0.096),
               nestedTone: Qt.vector3d(0.50, 1.18, 0.123), transmission: 0.26};
// A fingertip-sized lens on the remote. Preserve the underlying key symbol.
var remoteTouch = Object.assign({}, control, {
    band: 7.4, bend: 6.2, blurSpread: .48, rimGain: 1.86, rimWidth: .73,
    rimClarity: .68, tone: Qt.vector3d(.67,.83,.174)
});
// Same optical edge as the power tile. The setup recording transmits more
// of the mountain than a standard dark glass panel.
// Retail 27.3.1, matched to the same Himalayan Peaks frame. The
// selected capsule keeps a small amount of the panel's colour.
var setup = Object.assign({}, control, {
    blur: 1.18, tone: Qt.vector3d(.77,1.256,.008),
    buttonTone: Qt.vector3d(.903,1.174,.096),
    focusTone: Qt.vector3d(.156,.28,.856)
});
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
var volume = {blurSigma: 10.55, tone: Qt.vector3d(.49, 1.22, .112), fillLift: .68, trackLift: .34, rim: .25,
              refraction: 1.22, bevel: .53};
var switcher = {light: "#49474a", dark: "#212123", wallpaperMix: 0.026, cardEdge: 4, edgeOpacity: 0.23};
