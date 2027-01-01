import QtQuick 2.9
import "../ui"

Column {
    id: list
    property color ink
    property real offset
    property var entries: []
    property int next: 0
    property var request: null
    spacing: 32
    ListModel { id: sections }

    // Only read bundled files. Keep one screen ahead of the visible text.
    function read(file, done) {
        var xhr = new XMLHttpRequest();
        request = xhr;
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || list.request !== xhr) return;
            list.request = null;
            done(xhr.status === 200 || xhr.status === 0 ? xhr.responseText : "");
        };
        xhr.open("GET", Qt.resolvedUrl("../../licenses/" + file));
        xhr.send();
    }
    function more() {
        if (request || next >= entries.length || height > offset + 1700) return;
        var entry = entries[next++];
        read(entry.file, function(text) {
            sections.append({heading:(entry.section ? entry.section + "\n\n" : "") + entry.name, licenseText:text || Ui.text("Couldn’t load the license.")});
            Qt.callLater(list.more);
        });
    }
    onOffsetChanged: more()
    Component.onCompleted: read("index.json", function(text) {
        try { entries = JSON.parse(text); } catch (e) {
            sections.append({heading:"tvOS Suite", licenseText:Ui.text("Couldn’t load the license.")});
            return;
        }
        more();
    })
    Component.onDestruction: {
        var xhr = request;
        request = null;
        if (xhr) xhr.abort();
    }
    Repeater {
        model: sections
        delegate: Item {
            width: list.width
            height: title.height + 16 + copy.height
            // Retain layout heights for reverse scrolling without drawing offscreen glyphs.
            readonly property bool inView: y + height >= list.offset - 50 && y <= list.offset + 875
            UiText {
                id: title
                visible: parent.inView
                width: parent.width
                text: heading; color: list.ink
                wrapMode: Text.Wrap
                font: Style.face(Style.noteSize, Font.Bold)
            }
            UiText {
                id: copy
                visible: parent.inView
                y: title.height + 16; width: parent.width
                text: licenseText; color: list.ink
                wrapMode: Text.Wrap
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(Style.noteSize * 1.24)
                font: Style.face(Style.noteSize, Font.Medium)
            }
        }
    }
}
