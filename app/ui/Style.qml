pragma Singleton
import QtQuick 2.9
QtObject {
    id: style
    // Select the face per glyph, including while editing, animating labels, or displaying supplementary Han.
    readonly property bool fontsReady: {
        for (var i = 0; i < loaders.length; ++i)
            if (loaders[i].status !== FontLoader.Ready) return false;
        return loaders.length > 0;
    }
    readonly property string font: fontsReady
        ? sfRegular.name + (Ui.language === "zh-Hant" ? ", Shelf UI TC" : ", Shelf UI SC")
        : ""

    property list<QtObject> loaders: [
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
