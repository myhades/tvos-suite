import QtQuick 2.9
import "../ui"
import QtGraphicalEffects 1.0
import "../data/TopShelf.js" as TopShelf
PosterViewport {
    id: page
    property var homeView
    height: 1080
    // Extra travel from the artwork's position to the leading edge of the detail panel.
    readonly property real detailShift: !paging ? 0 :
        (pictureLayer.onRight ? pictureLayer.clipLeft : pictureLayer.clipRight - pictureLayer.width) - pictureLayer.offset
    readonly property var scene: pictureLayer ? pictureLayer.scene : null
    readonly property var film: scene && scene.item
    readonly property bool present: !!film && homeView.carouselFull && scene.style === 'carousel' &&
                                    scene.appId === (homeView.apps[homeView.shelfApp] || {}).id &&
                                    (pictureLayer.entering || paging)
    property real presence: present ? 1 : 0
    Behavior on presence { NumberAnimation { duration: 210 } }
    opacity: paging && present ? 1 : presence
    enabled: present && pictureLayer.entering

    // Home only needs the poster and title. Incubate details when the user
    // enters the carousel, completing immediately if they press Select early.
    Loader {
        active: page.present || page.presence > 0
        asynchronous: !page.homeView.filmDetails && page.homeView.filmDetailOpacity === 0
        sourceComponent: Item {
            id: summary
            x: 90 + page.detailShift; y: 816; width: 1740; height: 180
            opacity: page.homeView.filmDetailOpacity
            visible: opacity > 0
            enabled: page.homeView.filmDetails && !page.homeView.filmTurning && page.pictureLayer.entering
            // Blur a padded quarter-size crop once for both buttons. Coordinates stay relative to this poster during a turn.
            ShaderEffectSource {
                id: buttonCrop
                sourceItem: summary.visible && page.present ? page.pictureLayer.sharp : null
                sourceRect: Qt.rect(summary.x - 64, summary.y - 64, 512, 308)
                textureSize: Qt.size(128, 77)
                smooth: true; visible: false
            }
            GaussianBlur {
                id: buttonBlur
                width: 128; height: 77; source: buttonCrop
                radius: 14; deviation: 5.5; samples: 29; visible: false
            }
            ShaderEffectSource { id: buttonTexture; sourceItem: summary.visible ? buttonBlur : null; visible: false; smooth: true }
            Column {
                spacing: 20
                Repeater {
                    model: TopShelf.focusButtons(page.film)
                    Pill {
                        width: 384; height: 80
                        backdrop: buttonTexture
                        backdropY: y
                        label: modelData === 'play' ? Ui.text('Play') : Ui.text('More Info'); playIcon: modelData === 'play'
                        focused: summary.enabled && page.homeView.pill === index
                        pressed: focused && page.homeView.pressTarget === (modelData === 'play' ? 'play' : 'info')
                        MouseArea {
                            anchors.fill: parent; hoverEnabled: page.homeView.pointerEnabled
                            onPositionChanged: page.homeView.pill = index
                            onClicked: { page.homeView.pill = index; page.homeView.press(); }
                        }
                    }
                }
            }
            Item {
                x: 420; width: summary.width - x; height: summary.height
                visible: !!page.film && !page.film.actionsOnly
                UiText {
                    anchors.top: parent.top
                    anchors.bottom: metadata.top
                    anchors.bottomMargin: 4
                    width: parent.width; visible: !!text
                    text: Ui.spaced(page.film && page.film.overview)
                    textFormat: Text.PlainText; wrapMode: Text.WordWrap
                    maximumLineCount: 4; elide: Text.ElideRight
                    font: Style.face(30, Font.Medium)
                    color: 'white'
                }
                Row {
                    id: metadata
                    // Leave a gap below a four-line synopsis and reserve it for shorter ones too.
                    y: 164; height: 36
                    spacing: 18
                    Repeater {
                        model: {
                            var f = page.film;
                            if (!f) return [];
                            var fields = [Ui.genres(f.genre, f.genreIds), f.year];
                            if (f.runtime >= 60) {
                                var hours = Math.floor(f.runtime / 60), minutes = f.runtime % 60;
                                fields.push(minutes ? Ui.text('%1hr %2min', hours, minutes) : Ui.text('%1hr', hours));
                            } else if (f.runtime > 0) fields.push(Ui.text('%1 min', f.runtime));
                            else if (f.episodeMinutes > 0) fields.push(Ui.text('%1 min per episode', f.episodeMinutes));
                            if (typeof f.rating === 'string' || typeof f.rating === 'number') fields.push(String(f.rating));
                            return fields.filter(function(v) { return !!v; });
                        }
                        UiText {
                            anchors.verticalCenter: parent.verticalCenter; text: modelData
                            color: '#99ffffff'; font: Style.face(28, Font.Medium)
                        }
                    }
                    Repeater {
                        model: page.film && page.film.formats || []
                        Item {
                            id: badge
                            readonly property string label: String(modelData)
                            readonly property string key: label.toLowerCase().replace(/\s+/g, '-')
                            anchors.verticalCenter: parent.verticalCenter
                            height: 22
                            width: picture.status === Image.Ready ? height * picture.implicitWidth / picture.implicitHeight : fallback.implicitWidth
                            opacity: 0.50
                            Image {
                                id: picture; anchors.fill: parent
                                source: /^(hd|4k|hdr|dolby-vision|dolby-atmos|cc|sdh|ad)$/.test(badge.key)
                                        ? '../../assets/ui/media-badges/' + badge.key + '.png' : ''
                                smooth: true; mipmap: true
                            }
                            UiText {
                                id: fallback; anchors.centerIn: parent
                                visible: picture.status !== Image.Ready; text: badge.label
                                color: 'white'; font: Style.face(19, Font.DemiBold)
                            }
                        }
                    }
                }
            }
        }
    }
}
