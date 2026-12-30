pragma Singleton
import QtQuick 2.9

// Device-wide, including the profile picker. Keep only the accessibility
// preferences here so unrelated preference writes don't invalidate the UI.
QtObject {
    property var preferences: null
    readonly property var options: preferences || ({})
    readonly property bool bold: !!options.bold
    readonly property bool contrast: !!options.contrast
    readonly property bool opaque: !!options.opaque
    readonly property bool focus: !!options.focus
    readonly property bool reduced: !!options.reduced
    readonly property bool mono: !!options.mono
    readonly property bool hover: !!options.hover
    readonly property int size: Math.max(0, Math.min(8, options.size || 0))
    readonly property bool large: size >= 4
    readonly property var shortcuts: options.shortcuts || []
    readonly property var colors: ({
        Black:"#000000",White:"#ffffff",Gray:"#8e8e93",Red:"#ff453a",Green:"#32d74b",
        Blue:"#0a84ff",Orange:"#ffd60a",Yellow:"#ffff0a",Pink:"#ff375f",Purple:"#bf5af2",
        Teal:"#40c8e0",Indigo:"#5e5ce6",Brown:"#ac8e68",Mint:"#63e6e2",Cyan:"#5fc7f0"
    })
    function hoverFace(family, size) {
        if (!family || family === "Default") return Style.face(size,Font.Medium)
        return Qt.font({family:family + ", " + Style.font, pixelSize:size, weight:weight(Font.Normal)})
    }
    function range(key) {
        if (key === "points") return {min:40,max:240,step:1,initial:80}
        if (key === "alpha") return {min:40,max:100,step:1,initial:85}
        return {min:0,max:8,step:1,initial:0}
    }
    readonly property var features: [
        {key:"hover", glyph:"ax-hover", label:"Hover Text"},
        {key:"contrast", glyph:"ax-contrast", label:"Increase Contrast"},
        {key:"opaque", glyph:"ax-opaque", label:"Reduce Transparency"},
        {key:"reduced", glyph:"ax-reduced", label:"Reduce Motion"},
        {key:"bold", glyph:"ax-bold", label:"Bold Text"},
        {key:"focus", glyph:"ax-focus", label:"High Contrast"},
        {key:"mono", glyph:"ax-mono", label:"Mono Audio"}
    ]
    function feature(key) {
        for (var i=0; i<features.length; ++i)
            if (features[i].key === key) return features[i]
        return null
    }
    function label(key) {
        var entry = feature(key)
        return entry ? Ui.text(entry.label) : ""
    }
    readonly property var positions: ["Top","Bottom","Inline"]
    readonly property var speeds: ["Slowest","Slower","Default","Faster","Fastest"]
    // Normal startup and restored archives enter through the same boundary.
    function restored(raw) {
        if (!raw || typeof raw!=="object" || Array.isArray(raw)) return {}
        var clean={}
        features.forEach(function(entry) {
            if (typeof raw[entry.key]==="boolean") clean[entry.key]=raw[entry.key]
        })
        if (Array.isArray(raw.shortcuts)) {
            clean.shortcuts=[]
            raw.shortcuts.forEach(function(key) {
                if (feature(key) && clean.shortcuts.indexOf(key)<0) clean.shortcuts.push(key)
            })
        }
        var sliders=["size","points","alpha"]
        sliders.forEach(function(key) {
            var v=raw[key], r=range(key)
            if (typeof v==="number" && isFinite(v))
                clean[key]=Math.max(r.min,Math.min(r.max,Math.round(v)))
        })
        if (positions.indexOf(raw.position)>=0) clean.position=raw.position
        if (speeds.indexOf(raw.speed)>=0) clean.speed=raw.speed
        if (typeof raw.family==="string" && raw.family.length<=128 && !/^[.@]/.test(raw.family))
            clean.family=raw.family
        var palette=["foreground","background","border"]
        palette.forEach(function(key) {
            if (Object.keys(colors).indexOf(raw[key])>=0) clean[key]=raw[key]
        })
        return clean
    }
    function weight(normal) {
        if (!bold) return normal
        return normal < Font.Medium ? Font.Medium : normal < Font.DemiBold ? Font.DemiBold :
               normal < Font.Bold ? Font.Bold : Font.Black
    }
}
