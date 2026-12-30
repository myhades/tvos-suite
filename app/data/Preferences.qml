import QtQuick 2.9
import "Store.js" as Store
import "../ui"

// Give each key its own QML notify signal. Only the storage boundary needs
// the complete document (including keys owned by the platform).
QtObject {
    property var initial: ({})
    property var uiLanguage: initial.uiLanguage
    property var tmdbRegion: initial.tmdbRegion
    property var clockMode: initial.clockMode
    property var appearance: initial.appearance
    property var accessibility: initial.accessibility ? Accessibility.restored(initial.accessibility) : null
    property var profiles: initial.profiles
    property var activeProfile: initial.activeProfile
    property var showProfilePicker: initial.showProfilePicker
    property var folders: initial.folders
    property var sources: initial.sources
    property var storeIcons: initial.storeIcons
    property var layeredArtwork: initial.layeredArtwork
    property var shelfCacheHours: initial.shelfCacheHours
    property var shelfHint: initial.shelfHint
    property var tmdbOff: initial.tmdbOff
    property var homeEntityAppearance: initial.homeEntityAppearance
    property var buttonHint: initial.buttonHint
    property var disablePointer: initial.disablePointer
    property var settingsDestination: initial.settingsDestination
    property var replaceVolumeSlider: initial.replaceVolumeSlider
    property var doNotDisturb: initial.doNotDisturb
    property var navigationClicks: initial.navigationClicks
    property var soundEffectsAndMusic: initial.soundEffectsAndMusic
    property var saverSelection: initial.saverSelection
    property var saverMinutes: initial.saverMinutes
    property var saverDuringAudio: initial.saverDuringAudio
    property var snoopySound: initial.snoopySound
    property var saverHidden: initial.saverHidden
    property var saverAerialFrequency: initial.saverAerialFrequency
    property var saverAerialHistory: initial.saverAerialHistory
    property var saverAerialLastRotation: initial.saverAerialLastRotation

    function save(key, value) {
        var document = Store.get("prefs", {}) || {};
        document[key] = value;
        Store.set("prefs", document);
    }
}
