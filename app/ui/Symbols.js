.pragma library
.import "SymbolVariants.js" as Variants

// Keep presentation policy separate from the native symbol variants.
// Unmapped controls are custom tvOS artwork, at 4 px per layout unit.
var controls = {
    "ax-hover": ["ellipsis.bubble", 44, 42],
    "ax-contrast": ["circle.lefthalf.filled", 42, 42],
    "ax-opaque": ["square.on.square", 42, 42],
    "ax-reduced": ["figure.walk.motion", 44, 43],
    "ax-bold": ["bold", 36, 39],
    "ax-focus": ["viewfinder", 42, 42],
    "ax-mono": ["speaker.wave.2", 44, 40],
    "ax-settings": ["gear", 44, 44],
    "tv-speakers": ["tv.and.hifispeaker.fill", 55, 42],
    speakerPod: ["hifispeaker.and.homepod.fill",52,44],
    speakerMini: ["hifispeaker.and.homepodmini.fill",52,44],
    homepodMix: ["homepod.and.homepodmini.fill",52,44],
    speakerPair: ["hifispeaker.2.fill",52,44],
    homepod: ["homepod.fill", 36, 44],
    homepodPair: ["homepod.2.fill", 52, 44],
    homepodMini: ["homepodmini.fill", 42, 42],
    homepodMiniPair: ["homepodmini.2.fill", 52, 44],
    laptop: ["laptopcomputer", 52, 40],
    speaker: ["hifispeaker.fill", 27, 36],
    wifi: ["wifi", 46, 33.5, "color"],
    ethernet: ["", 53, 30, "color"],
    power: ["power", 95, 98],
    game: ["gamecontroller.fill", 59, 37],
    audio: ["airplayaudio", 42, 41],
    accessibility: ["accessibility", 42, 42],
    search: ["magnifyingglass", 40, 40],
    "camera-grid": ["square.grid.2x2.fill"],
    "camera-pip": ["pip.enter"],
    "volume-muted": ["speaker.slash.fill"],
    "moon-fill": ["moon.fill"],
    "notice-doorbell": ["", 28, 35],
    "notice-screenshot": ["", 43, 43]
}
var menu = {edit:"tv.inset.filled", pencil:"pencil", quit:"xmark.circle",
            system:"gear", "delete":"minus.circle", "new":"plus.circle"}

function resolve(symbol, glyph, mode, light, weight, profile) {
    var control = !symbol && controls[glyph]
    var name = symbol || (control && control[0])
    if (!name && !glyph) return null
    // "tv.fill" is an existing Home preference, not the desired solid rectangle.
    if (name === "tv.fill" && mode === "auto") name = "tv"
    // Camera preferences retain the historical ID. The live UI uses the
    // open lens, with a different optical master for the tiny name badge.
    var nativeMode = Variants.automatic[name] || "mono"
    var variants = (mode === "auto" || mode === nativeMode) && (!weight || weight === "regular")
                   && Variants.profiles[profile]
    if (name === "web.camera.fill" && variants && variants["web.camera"]) name = "web.camera"
    if (name === "square.grid.2x2.fill" && variants && variants["rectangle.grid.2x2.fill"])
        name = "rectangle.grid.2x2.fill"
    var style = variants && variants[name]
    if (mode === "auto") mode = (control && control[3]) || Variants.automatic[name] || "mono"
    var path
    if (style) {
        path = "home-symbols/optical/" + name + "@" + style
    } else if (name) {
        if (mode === "color" && !Variants.color[name]) mode = "mono"
        if (mode === "hierarchy" && !Variants.hierarchy[name]) mode = "mono"
        if (mode === "hierarchy" && weight && weight !== "regular" && Variants.hierarchy[name + "@" + weight])
            name += "@" + weight
        var folder = mode === "color" && light && Variants.colorLight[name] ? "colorLight" : mode
        path = "home-symbols/" + (folder === "mono" ? "" : folder + "/") + name
    } else {
        path = (glyph.indexOf("notice-") === 0 ? "" : "control-center/") + glyph
    }
    return {path: path + ".png", original:mode === "color",
            width:control && control[1], height:control && control[2]}
}
