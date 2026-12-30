import QtQuick 2.9

// Prime the scene graph's glyph atlas a few characters at a time. Never
// hold up navigation or retain a second page, framebuffer or device model.
Loader {
    id: primer
    property string request
    property var runs: []
    property var primed: ({})
    property var glyphs: ({})
    readonly property string locale: Ui.language
    onLocaleChanged: { primed = ({}); glyphs = ({}) }
    signal prepare()
    x: -4; y: -4; width: 1; height: 1
    enabled: false
    active: false
    onRequestChanged: {
        settle.stop()
        active = false
        runs = []
        if (request && !primed[request]) settle.start()
    }
    Timer { id: settle; interval: 120; onTriggered: if (primer.request) primer.prepare() }

    function add(text, typeface) {
        if (!text) return
        var size = typeface.pixelSize, weight = typeface.weight
        if (typeface.capitalization === Font.AllUppercase) text = String(text).toUpperCase()
        // The atlas only needs each glyph once for a given font run. Keep
        // the original strings intact in the actual page for shaping.
        var face = size + '/' + weight
        var s = String(text), seen = {}, batch = '', loaded = glyphs[face] || ''
        for (var i = 0; i < s.length; ++i) {
            var ch = s.charAt(i)
            if (/[\ud800-\udbff]/.test(ch) && i+1 < s.length) ch += s.charAt(++i)
            if (seen[ch] || loaded.indexOf(ch)>=0 || /\s/.test(ch)) continue
            seen[ch] = true
            batch += ch
            if (batch.length >= 6) {
                runs.push({text:batch, size:size, weight:weight})
                batch = ''
            }
        }
        if (batch) runs.push({text:batch, size:size, weight:weight})
    }
    function begin() {
        active = runs.length > 0
        if (!active && request) primed[request] = true
    }
    sourceComponent: ShaderEffectSource {
        textureSize: Qt.size(8, 2)
        hideSource: true
        sourceItem: UiText {
            id: label
            textFormat: Text.PlainText
        }
        Timer {
            interval: 32; repeat: true; running: true; triggeredOnStart: true
            onTriggered: {
                // Remember only completed batches. Moving away cancels the
                // rest, which can still be primed on a later visit.
                if (label.text) {
                    var face = label.font.pixelSize + '/' + label.font.weight
                    primer.glyphs[face] = (primer.glyphs[face] || '') + label.text
                }
                var run = primer.runs.shift()
                if (!run) {
                    if (primer.request) primer.primed[primer.request] = true
                    primer.active = false
                    return
                }
                label.font.pixelSize = run.size
                label.font.weight = run.weight
                label.text = run.text
            }
        }
    }
}
