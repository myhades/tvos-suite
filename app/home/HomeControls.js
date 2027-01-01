// Instance script. Uses the IDs and imports of LauncherSession.qml.

function companionEntities(camera) {
    if (!companionSettings.enabled || !companionSettings.paired || !companion.catalog) return [];
    var items = camera ? companion.catalog.cameras : companion.catalog.scenes;
    var saved = prefs.homeEntityAppearance || ({});
    var online = companionSettings.connected !== false;
    return items.map(function(entity) { return HomeAppearance.style(entity, saved, camera, online); });
}

function updateCompanionEntity(id, key, value) {
    var all = Object.assign({}, prefs.homeEntityAppearance || {});
    var entry = Object.assign({}, all[id] || {});
    if (value) entry[key] = value;
    else delete entry[key];
    if (Object.keys(entry).length) all[id] = entry;
    else delete all[id];
    setPref("homeEntityAppearance", all);
    refreshCompanionSettings();
}

function refreshCompanionSettings() {
    if (!settings.open || !settings.stack.length) return;
    var current = settings.stack[settings.stack.length-1];
    if (current.page === "airplay-home" || current.page === "privacy" || current.page.indexOf("companion-") === 0 ||
        (current.parentPage || "").indexOf("companion-") === 0) refreshSettings();
}

function setCompanionEnabled(value) {
    if (companionSaving || !companionSettingsReady) return;
    companionSaving = true;
    companion.setIntegrationEnabled(value, finishCompanionChange);
}

function finishCompanionChange(success) {
    companionSaving = false;
    refreshCompanionSettings();
    if (!success) confirmDialog.alert(Ui.text("Unable to Update Home Assistant"),
        Ui.text("The setting could not be saved."));
}

function toggleCompanion() {
    if (!companionSettingsReady || companionSaving) return;
    if (companionSettings.enabled && companionSettings.paired) {
        confirmDialog.prepare(Ui.text("Turn Off Home Assistant Integration?"),
            Ui.text("This will unpair your TV from Home Assistant and turn off home controls."),
            Ui.text("Turn Off"), "destructive", function () { setCompanionEnabled(false); });
        confirmDialog.present(false);
    } else setCompanionEnabled(!companionSettings.enabled);
}

function askUnpairCompanion() {
    if (!companionSettings.paired || companionSaving) return;
    confirmDialog.prepare(Ui.text("Unpair from Home Assistant?"),
        Ui.text("To use home controls again, pair your TV with Home Assistant."),
        Ui.text("Unpair"), "destructive", function () {
            if (!companionSettings.paired || companionSaving) return;
            companionSaving = true;
            companion.unpair(finishCompanionChange);
        });
    confirmDialog.present(false);
}

function cycleCompanionCamera(direction) {
    if (viewerCameras.length < 2) return;
    var index = viewerCameras.indexOf(companionCamera);
    companionCameraId = viewerCameras[(index + direction + viewerCameras.length) % viewerCameras.length].id;
}

function pinDoorbell(id, still) {
    companionCameraId = id;
    pinnedId = id;
    pinnedStill = still;
    cameraPinned = true;
}

function toggleCameraAccessory(device, id) {
    if (device && device.preview) device.toggle(id);
    else if (device) companion.toggleAccessory(device.id, id);
}

function previewUpdateRestart() {
    finishGrid();
    updateStartup.active = true;
    session.endSettingsTask();
    openAt(0);
    arrival.replay();
}

function activatePinControls() {
    if (!cameraPinned || !pinnedCamera || pinnedCamera.closing || !cameraPiPEnabled || controlCenter.opened) return false;
    if (pinControlsActive) return true;
    pinControlsActive=true;
    if (away && nativeCameraControls) shellWindow.mountPinControls();
    else forceActiveFocus();
    return true;
}

function dismissPinControls() {
    pinControlsActive=false;
    if (nativeCameraControls) shellWindow.unmountPinControls();
}

function closeCameraPin() {
    if (!pinnedCamera || pinnedCamera.closing) return;
    pinReturnOrigin=Qt.rect(0,0,0,0);
    if (pinnedCamera.visible) pinnedCamera.close();
    else cameraPinned=false;
    dismissPinControls();
}

function openPinnedCamera() {
    if (!cameraPinned || !pinnedCamera || !cameraPiPEnabled || pinReturnOrigin.width>0) return;
    pinReturnOrigin=pinnedCamera.currentRect;
    pinControlsActive=false;
    if (away && nativeCameraControls) shellWindow.present();
    else toggleControlCenter();
    if (controlCenter.opened) Qt.callLater(finishPinReturn);
}

function finishPinReturn() {
    if (!controlCenter.opened || !cameraPinned || pinReturnOrigin.width<=0) return;
    var origin=Qt.rect(pinReturnOrigin.x,pinReturnOrigin.y,pinReturnOrigin.width,pinReturnOrigin.height);
    pinReturnOrigin=Qt.rect(0,0,0,0);
    controlCenter.item.openCamera(origin);
}
