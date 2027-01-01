// Instance script. Uses the IDs and imports of LauncherSession.qml.

function press() {
    var app = mode === 'shelf' ? apps[shelfApp] : apps[selected];
    if (!app || app.gap) return;
    if (app.folder && mode !== 'shelf') {
        pressTarget = '';
        launch(app);
        return;
    }
    if (mode === 'shelf' && style === 'carousel' && (!shownScene || shownScene.appId !== app.id || !shownScene.item)) return;
    if (carouselFull) {
        if (filmTurning) return;
        pagerIdle.arm();
        if (!filmDetails) { filmDetails = true; pill = 0; return; }
    }
    var item = mode !== 'shelf' ? null : style === 'row' ? itemsOf(shelfApp)[card] : shownScene.item;
    var buttons = TopShelf.focusButtons(item);
    var role = style === 'row' ? (buttons.indexOf('display') >= 0 ? 'display' : 'play') : buttons[pill];
    if (item && item.artworkKey && !item[role + 'Action']) return;
    pressTarget = mode === 'shelf' ? (style === 'row' ? 'card' : role === 'play' ? 'play' : 'info') : 'tile';
    pressTimer.restart();
    var action = item && item[role + 'Action'];
    if (action) {
        if (onTv && app.id === 'org.xbmc.kodi' && action.kodiToken)
            access.guardApp(app.id,function(){kodiPlayback.begin(action.kodiToken, item.name || '');});
        else launchTarget(Ui.appName(app), {id:app.id, params:action});
    } else launch(app);
}

function gridKey(key) {
    if (key === Qt.Key_Left) move(-1, 0);
    else if (key === Qt.Key_Right) move(1, 0);
    else if (key === Qt.Key_Down) move(0, 1);
    else if (key === Qt.Key_Up) {
        if (row(selected) > 0) move(0, -1);
        else enterShelf();
    } else return false;
    return true;
}

function commitShelf() {
    returningToDock = false;
    shelfTimer.stop();
    shelfApp = selected;
    page = 0; card = 0;
    armReveal();
    render();
}

function enterShelf() {
    if (shelfApp !== selected) commitShelf();
    if (interactiveShelf !== 'row' && interactiveShelf !== 'carousel') return;
    var entering = mode === 'home' && interactiveShelf === 'carousel';
    pill = 0;
    setMode('shelf');
    render();
    if (entering && mode === 'shelf') Store.recordShelfEntry();
}

function shelfKey(key, back) {
    var n = itemsOf(shelfApp).length;
    if (styleOf(shelfApp) === 'carousel') {
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            turnPage(key === Qt.Key_Left ? -1 : 1, false);
        } else if (filmDetails && back) {
            filmDetails = false; pill = 0; pagerIdle.arm();
        } else if (filmDetails && (key === Qt.Key_Up || key === Qt.Key_Down)) {
            if (filmTurning) return true;
            pill = key === Qt.Key_Up ? 0 : Math.max(0, TopShelf.focusButtons(itemsOf(shelfApp)[page]).length - 1); pagerIdle.arm();
        } else if (key === Qt.Key_Down || back) {
            setMode('home'); render();
        } else if (key === Qt.Key_Up) pagerIdle.arm();
        else return false;
        return true;
    }
    if (key === Qt.Key_Down || back) { setMode('home'); pill = 0; render(); return true; }
    if (key === Qt.Key_Left || key === Qt.Key_Right) {
        if (n < 2) return true;
        var next = card + (key === Qt.Key_Left ? -1 : 1);
        if (itemsOf(shelfApp)[0].shape === 'inset') next = (next + n) % n;
        if (next >= 0 && next < n) { card = next; render(); }
    } else if (key !== Qt.Key_Up) return false;
    return true;
}

function externalCenterKey(key, repeat, released) {
    if (pinControlsActive) { pinnedCamera.key(key,isBack(key),isOk(key),repeat,released); return; }
    controlCenter.navigate(key, isBack(key), isOk(key), repeat, released);
}

function requireDefaultHome() {
    if (homeSelection === true) return true;
    if (!confirmDialog.active)
        confirmDialog.alert(Ui.text("Default Home Screen Required"),
            Ui.text("To use this feature, set tvOS Suite as your default Home Screen in Settings > System > Manage Launcher."));
    return false;
}

function toggleControlCenter() {
    if (operationLocked) return;
    if (controlCenter.opened) {
        if (!collapseCenterCamera()) controlCenter.dismiss();
        return;
    }
    if (!requireDefaultHome()) return;
    if (pinControlsActive) dismissPinControls();
    if (externalCenter && shellWindow.waitingForFrame) { shellWindow.hide(); return; }
    if (nameDialog.visible) return;
    holdTimer.stop(); dragHold.stop(); okGap.stop();
    okDown=false; okSuppress=false; pressTarget='';
    // Capture the current status position before the overlay conceals it.
    centerAvatarOrigin = Qt.rect(0,0,0,0);
    if (!away && statusShown && !noticeOwnsSlot && surface && surface.statusVisible) {
        var passiveAvatar = surface.avatar;
        var origin = passiveAvatar.mapToItem(session,0,0);
        var edge = passiveAvatar.mapToItem(session,passiveAvatar.width,passiveAvatar.height);
        centerAvatarOrigin = Qt.rect(origin.x,origin.y,edge.x-origin.x,edge.y-origin.y);
    }
    if (previewReturn && shellWindow && shellWindow.useSampler) { shellWindow.present(); return; }
    controlCenter.open();
    session.forceActiveFocus();
}

function previewGesture(button,gesture) {
    if (operationLocked) return;
    if (button==='home' && gesture==='single' && (passive.cancelSleep() || passive.toggleCamera() || activatePinControls())) return;
    var config=buttonMap.remoteButton(button);
    var action=remoteAvailable && config.enabled ? config[gesture] : button==='home' && gesture==='single' ? 'home' : 'none';
    if (action==='home') singleHome();
    else if (action==='recents') openRecentTasks(away && appMotion.app ? appMotion.app.id : '');
    else if (action==='center') toggleControlCenter();
    else if (action==='settings') openTvSettings();
    else if (action==='quick') launchTarget(Ui.text('Quick Settings'),{id:'com.webos.app.quicksettings'});
}

function homeDown(button) {
    if (operationLocked) return;
    buttonMap.homeDown(button);
}

function singleHome() {
    if (collapseCenterCamera()) return;
    if (controlCenter.opened) { controlCenter.dismiss(); return; }
    if (recentTasks.visible) { recentTasks.toHome(); return; }
    relaunch({activateType:'home',t:Date.now()});
}

function dismissCenterForTasks() {
    if (controlCenter.opened) controlCenter.dismiss();
    if (externalCenter && !controlCenter.blocking) shellWindow.hide();
    if (pinControlsActive) dismissPinControls();
}

function collapseCenterCamera() {
    if (!controlCenter.opened || !centerCameraExpanded) return false;
    controlCenter.item.closeCamera();
    return true;
}

function dispatchCameraRemote(kind,origin) {
    if (kind==='pin') { activatePinControls(); return; }
    if (kind==='home' && collapseCenterCamera()) return;
    if (kind==='recents' && controlCenter.opened && centerCameraExpanded) {
        openRecentTasks(origin);
        return;
    }
    if (kind==='center') toggleControlCenter();
    else call('luna://com.webos.applicationManager/launch',
              {id:appId,params:{activateType:kind,origin:origin,t:Date.now()}});
}

function openRecentTasks(origin) {
    if (operationLocked || !requireDefaultHome() || !recentTasks.ensure()) return;
    if (controlCenter.opened && centerCameraExpanded) {
        if (!cameraRecentsRequest) cameraRecentsRequest={origin:origin,external:externalCenter};
        collapseCenterCamera();
    } else handoff.openRecentTasks(origin);
}

function presentCameraRecents(origin) {
    if (!requireDefaultHome() || !recentTasks.ensure()) return;
    if (recentTasks.visible) dismissCenterForTasks();
    else handoff.openRecentTasks(origin);
}

// tvOS 27.2, held remote in General and Region. Use real repeat events
// so releasing the button cannot leave a timer driving a different page.
var holdIntervals = [190, 150, 100, 83, 67];
function directionReady(key, repeat) {
    var now = Date.now();
    if (!repeat || heldDirection !== key) {
        heldDirection = key;
        directionStep = 0;
        nextDirectionAt = now + 490;
        return true;
    }
    if (now < nextDirectionAt) return false;
    var interval = holdIntervals[directionStep];
    if (directionStep < holdIntervals.length - 1) directionStep++;
    nextDirectionAt = Math.max(now + interval/2, nextDirectionAt + interval);
    return true;
}

function keyDown(key, repeat) {
    if (operationLocked) return true;
    touchEditTimer();
    var back = isBack(key), handled = true;
    if (renameAfterMenu) {
        if (back) renameAfterMenu = '';
        return true;
    }
    if (confirmDialog.blocking) {
        if (back) confirmDialog.dismiss(false);
        else if (isOk(key)) {
            if (okGap.running) okGap.stop();
            else if (!repeat && !okDown && !okSuppress) {
                okSuppress = true;
                if (confirmDialog.shown) confirmDialog.dismiss(true);
            }
        } else confirmDialog.navigate(key);
        return true;
    }
    if (confirmDialog.active) return true;
    if (legalLoader.item && legalLoader.visible) {
        if (back) legalLoader.item.opened = false;
        else if (key === Qt.Key_Up || key === Qt.Key_Down)
            legalLoader.item.advance(key === Qt.Key_Down ? 1 : -1);
        return true;
    }
    if (restoringMenuFocus) {
        if (appMenu.visible || repeat) return true;
        menuFocusDelay.stop();
        restoringMenuFocus = false;
    }
    if (appMenu.shown) {
        if (isOk(key)) {
            if (okGap.running) okGap.stop();
            else if (!okSuppress && !repeat && !okDown) { okSuppress = true; menuActivate(); }
        } else { dragHold.stop(); menuKey(key, back); }
        return true;
    }
    if (folderGrid.blocking && !settings.open) {
        if (!folderGrid.canNavigate && !back) return true;
        if (isOk(key)) {
            if (okGap.running) { okGap.stop(); return true; }
            if (!repeat && !okSuppress && !okDown) {
                if (folderGrid.editing) { okSuppress = true; folderGrid.finishEditing(); }
                else {
                    okDown = true; selectStarted = Date.now();
                    if (folderGrid.selected >= 0) { pressTarget = 'held'; holdTimer.restart(); }
                }
            }
        } else if (back) {
            holdTimer.stop(); okDown = false; pressTarget = '';
            if (folderGrid.editing) folderGrid.finishEditing(); else folderGrid.shown = false;
        }
        else folderGrid.navigate(key);
        return true;
    }
    pointerLive = false;
    if (!settings.open && !appMenu.shown && visualEdit) {
        if (isOk(key)) {
            if (okGap.running) { okGap.stop(); return true; }  // a repeat pair: still held
            if (repeat || okSuppress) return true;
            okSuppress = true;
            if (editing) finishEditing();
            else chooseEditApp(selected);
            return true;
        }
        if (back) {
            if (editing) finishEditing();
            visualEdit = false;
            render();
            return true;
        }
        if (repeat && Date.now() - lastMove < repeatMs) return true;
        if (editing) editKey(key, false);
        else if (key === Qt.Key_Left) move(-1, 0);
        else if (key === Qt.Key_Right) move(1, 0);
        else if (key === Qt.Key_Up) move(0, -1);
        else if (key === Qt.Key_Down) move(0, 1);
        lastMove = Date.now();
        return true;
    }
    if (isOk(key)) {
        if (okGap.running) { okGap.stop(); return true; }      // a repeat pair: still held
        if (okSuppress || repeat || okDown) return true;
        if (settings.open) {
            okSuppress = true;
            if (settingsView.transitioning) settingsKey(key, false);
            else if (!settingsView.currentPanel.audioSlider.focused) settingsView.holdRow();
            return true;
        }
        if (editing) { okSuppress = true; finishEditing(); return true; }
        okDown = true;
        if (mode !== 'shelf') { selectStarted = Date.now(); pressTarget = 'held'; holdTimer.restart(); }
        return true;
    }
    if (settings.open) {
        if (repeat && (back || settingsView.transitioning)) return true;
        if ((key === Qt.Key_Up || key === Qt.Key_Down) && !directionReady(key,repeat)) return true;
        return settingsKey(key, back);
    }
    if (!editing && mode !== 'shelf' && (key===Qt.Key_Up || key===Qt.Key_Down || key===Qt.Key_Left || key===Qt.Key_Right)) {
        if (!directionReady(key,repeat)) return true;
    } else if (repeat && Date.now() - lastMove < repeatMs) return true;
    if (editing) handled = editKey(key, back);
    else if (mode === 'shelf') handled = shelfKey(key, back);
    else if (back) {
        if (!repeat && firstHomeApp >= 0) {
            if (selected !== firstHomeApp || mode !== 'home') focusTile(firstHomeApp, 0, row(selected) > 0 ? -1 : 0);
            else if (canArmBackSaver && !backSaverDelay.running) backSaverDelay.start();
        }
    } else handled = gridKey(key);
    if (handled) lastMove = Date.now();
    else console.log('tvos-suite: unhandled key', key);
    return handled;
}

function keyUp(key, repeat) {
    if (!repeat && key === heldDirection) {
        heldDirection = 0;
        directionStep = 0;
    }
    if (operationLocked) return true;
    if (!isOk(key)) return false;
    okGap.restart();
    return true;
}
