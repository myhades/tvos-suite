import QtQuick 2.9
import "../settings"
import "../screensaver/aerials"

// Loaded in the Home context. Keep the same surface for transitions and recents.
SettingsView {
    id: surface
    saverTexture: session.settingsTexture
    catalog: SettingsCatalog {
        maintenance: maintenancePages
        dialog: confirmDialog
        host: session
        view: surface
        refreshTask: iconRefresh
        clockDisplay: clock
        hint: session.surface ? session.surface.hint : null
    }
    canPrefetch: settings.open && !session.away && !appMotion.moving && !recentTasks.visible && !legalLoader.active
    appearance: session.prefs.appearance || 'Automatic'
    daylight: session.daylight
    opened: settings.open || recentTasks.showingSettings
    chooserShift: aerialChooser.travel
    chooserObscure: aerialChooser.departure
    passcodeMix: session.access.depth
    suspendFocus: session.access.active || (confirmDialog.active && (confirmDialog.singleButton || confirmDialog.showFocus || !confirmDialog.prepared)) || controlCenter.opened || aerialChooser.blocking
                  || (!!legalLoader.item && legalLoader.item.suppressHighlight)
    reveal: appMotion.localCard || recentTasks.showingSettings ? 1 : settingsFade.progress
    pointerEnabled: session.pointerEnabled
    fastVerticalHold: session.fastVerticalHold
    onTransitioningChanged: session.showSaverDisabledNotice()
    onDeferredKeyReady: if (settings.open && !session.access.active && !confirmDialog.active && !nameDialog.visible)
                            session.settingsKey(key, session.isBack(key))
    onHovered: if (settings.open) { var level = settings.stack[settings.stack.length - 1]; level.index = row; surface.selectRow(row); }
    onClicked: if (settings.open) { hovered(row); session.settingsKey(Qt.Key_Return, false); }
    readonly property alias chooser: aerialChooser
    AerialChooser {
        id:aerialChooser;anchors.fill:parent;parent:underlying;z:2.5
        library:session.screenSaver.aerials;theme:surface
    }
}
