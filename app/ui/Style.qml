pragma Singleton
import QtQuick 2.9
QtObject {
    id: style
    // Sizes are in the launcher's 1920 × 1080 coordinate space. Keep the
    // resolved family, weight and tracking together for layout and glyph priming.
    function face(size, weight, tracking, caps) {
        // Do not shape a line with a fallback before the extra face is registered.
        var resolved = weight >= Font.Bold && heavy.status !== FontLoader.Ready ? weight : Accessibility.weight(weight)
        return Qt.font({family: font, pixelSize: size, weight: resolved,
                        letterSpacing: tracking || 0,
                        capitalization: caps ? Font.AllUppercase : Font.MixedCase})
    }
    function hasHan(text) { return /[\u3400-\u9fff\uf900-\ufaff]/.test(text); }

    // tvOS 27.2 UIKit styles. A Home label and a setup button have different
    // metrics even when their foreground colors match.
    // tvOS 27.2 uses the same opaque backing for Settings and text entry.
    function opaqueBackdrop(lightMix) {
        var gray = (64 + 127 * lightMix) / 255;
        return Qt.rgba(gray, gray, gray, 1)
    }
    // Compact controls have fixed hit areas. Grow their labels by one point
    // per two reading steps and keep full-size reading text for long passages.
    readonly property int compactStep: Math.ceil(Accessibility.size / 2)
    readonly property font tvBody: face(29, Font.Medium, .35)
    readonly property font tvFootnote: face(29, Font.Normal)
    readonly property font tvHeadline: face(38, Font.Medium, .4)
    readonly property font homeAppName: face(31 + Accessibility.size, Font.Medium, .35)
    readonly property font homeMenuLabel: face(25 + Accessibility.size, Font.Medium, Ui.language === "en" ? .35 : 0)
    readonly property font homeClock: face(26, Font.DemiBold)
    readonly property font pipInstruction: face(23, Font.Medium, .45)
    readonly property font mediaTime: face(23, Font.Normal)

    // Matched at 2x in Settings and General. Include kana-only strings, but
    // keep Latin-only app names and numeric values on their original metrics.
    readonly property bool japaneseUI: Ui.language === "ja"
    readonly property int readingSize: [38,40,42,44,46,49,52,55,58][Accessibility.size]
    readonly property int noteSize: [29,31,33,35,37,40,43,46,49][Accessibility.size]
    function settingsCjk(text) {
        return hasHan(text) || (japaneseUI && /[\u3040-\u30ff\uff66-\uff9f]/.test(text))
    }
    readonly property font settingsTitle: face(57+Accessibility.size*3, Font.Bold, .15)
    readonly property font settingsCjkTitle: face((japaneseUI ? 57 : 55)+Accessibility.size*3, Font.DemiBold, japaneseUI ? 0 : -.5)
    readonly property font settingsHint: face(noteSize, Font.Medium, .4)
    readonly property font settingsCjkHint: face(noteSize, Font.Medium, japaneseUI ? .15 : -.5)
    readonly property font settingsSection: face(noteSize, Ui.chinese || japaneseUI ? Font.DemiBold : Font.Bold,
                                                  Ui.chinese ? -.5 : japaneseUI ? .1 : .25,
                                                  Ui.language === "en" || Ui.language === "de")
    readonly property font settingsLabel: face(readingSize, Font.Medium, .35)
    readonly property font settingsCjkLabel: face(readingSize, Font.Medium, japaneseUI ? -.45 : .2)
    readonly property font settingsTwoLineLabel: face(readingSize, Font.DemiBold)
    readonly property font settingsDetail: face(noteSize+1, Font.Medium)
    readonly property font settingsValue: face(readingSize, Font.Normal, .25)
    readonly property font settingsCjkValue: face(readingSize, Font.Normal, japaneseUI ? -.5 : 0)
    function rowValue(text) { return settingsCjk(text) ? settingsCjkValue : settingsValue }
    function rowLabel(text, twoLines) {
        return twoLines ? settingsTwoLineLabel : settingsCjk(text) ? settingsCjkLabel : settingsLabel
    }
    function pageTitle(text) { return settingsCjk(text) ? settingsCjkTitle : settingsTitle }
    function pageHint(text) { return settingsCjk(text) ? settingsCjkHint : settingsHint }

    // Control Center's compact grid is distinct from its expanded lists.
    readonly property font centerGrid: face(23, Font.DemiBold, .15)
    readonly property font centerList: face(24 + compactStep, Font.Medium)
    readonly property font centerRoute: face(26 + compactStep, Font.Medium)
    readonly property font centerDescription: face(26, Font.Medium)
    readonly property font centerAction: face(30 + compactStep, Font.Medium)
    readonly property font centerClock: face(25, Font.DemiBold, .15)
    readonly property font timerDigits: face(74, Font.Normal)
    readonly property font timerActive: face(38, Font.Normal)

    readonly property font alertTitle: face(31 + compactStep, Font.Bold, .4)
    readonly property font alertBody: face(25 + compactStep, Font.Medium, Ui.chinese ? 0 : .35)
    readonly property font alertWideBody: face(26 + compactStep, Font.Medium)
    readonly property font alertAction: face(29 + compactStep, Font.Medium, Ui.chinese ? 0 : .35)
    readonly property font profileTitle: face(48, Font.Medium)
    readonly property font setupTitle: face(38, Font.Bold)
    readonly property color setupHeading: "#ffffff"
    readonly property font setupBody: tvFootnote
    readonly property font setupInstruction: face(24, Font.Normal)
    readonly property real setupBodyGain: .58
    readonly property color setupAccent: "#4acaff"
    // Chinese glyphs already leave side bearings next to an inline remote key.
    readonly property real inlineKeySpacing: Ui.chinese ? 5 : 7
    // Select the face per glyph, including while editing, animating labels, or displaying supplementary Han.
    // Accessing the singleton constructs the local FontLoaders synchronously.
    function prepareFonts() { return fontsReady; }
    readonly property bool fontsReady: {
        for (var i = 0; i < loaders.length; ++i)
            if ((loaders[i] !== japanese || japaneseUI) && loaders[i].status !== FontLoader.Ready) return false;
        return loaders.length > 0;
    }
    // A missing weight must not discard all the other registered faces.
    readonly property string font: (sfRegular.name || "SF Pro Display")
        + (japaneseUI && japanese.status === FontLoader.Ready ? ", Shelf UI JP" : "")
        + (Ui.language === "zh-Hant" ? ", Shelf UI TC" : ", Shelf UI SC")

    // Keep the extra face out of normal startup. Register it once on first use.
    property FontLoader heavy: FontLoader {
        readonly property bool needed: Accessibility.bold
        function ensure() {
            if (needed && status === FontLoader.Null) source = "../../assets/fonts/SF-Pro-Display-Heavy.otf"
        }
        onNeededChanged: ensure()
        Component.onCompleted: ensure()
    }

    property list<QtObject> loaders: [
        // Hiragino Interface W4 / W5 / W6. Semibold and Bold share W6 outlines.
        // Register on first use. Resetting a Qt 5 FontLoader URL to "" triggers a failed request.
        FontLoader {
            id: japanese
            readonly property bool needed: style.japaneseUI
            onNeededChanged: if (needed && status !== FontLoader.Ready) source = "../../assets/fonts/ShelfUI-JP.ttc"
        },
        FontLoader { source: '../../assets/fonts/ShelfUI-Regular.ttc' },
        FontLoader { source: '../../assets/fonts/ShelfUI-Medium.ttc' },
        FontLoader { source: '../../assets/fonts/ShelfUI-Semibold.ttc' },
        FontLoader { source: '../../assets/fonts/ShelfUI-Bold.ttc' },
        FontLoader { id: sfRegular; source: '../../assets/fonts/SF-Pro-Display-Regular.otf' },
        FontLoader { source: '../../assets/fonts/SF-Pro-Display-Medium.otf' },
        FontLoader { source: '../../assets/fonts/SF-Pro-Display-Semibold.otf' },
        FontLoader { source: '../../assets/fonts/SF-Pro-Display-Bold.otf' }
    ]
}
