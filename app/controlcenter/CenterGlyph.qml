import QtQuick 2.9

// The control symbols are exported at four pixels per 1080p layout unit.
Image {
    property string glyph
    source: glyph ? Qt.resolvedUrl('../../assets/ui/control-center/'+glyph+'.png') : ''
    width: implicitWidth / 4
    height: implicitHeight / 4
    smooth: true
    mipmap: true
}
