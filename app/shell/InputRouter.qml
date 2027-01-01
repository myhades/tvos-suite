import QtQuick 2.9

// Keep press and release ownership together across overlay transitions.
QtObject {
    property var host
    property var notices
    property var screenSaver
    property var center
    property var tasks
    property var transition
    property var motion
    property var chooser
    property var dialog
    property var backDelay
    property int saverWakeKey: 0

    function noticeKey(id, key, repeat) {
        if (id && id !== notices.noticeId) return false;
        if (host.isBack(key) && notices.showing) {
            if (!repeat) notices.dismissNotice();
            return true;
        }
        if (key === Qt.Key_Home && (notices.canExpand || notices.sleepVisible)) {
            if (!repeat) {
                // A notification command with an ID is already a resolved single press.
                if (id) {
                    if (notices.sleepVisible) notices.cancelSleep();
                    else notices.toggleCamera();
                } else host.homeDown();
            }
            return true;
        }
        if (!notices.expanded) return false;
        notices.cameraKey(key, host.isOk(key), repeat);
        return true;
    }
    function centerPress(key, repeat) {
        if (host.previewReturn && key === Qt.Key_Backslash) key = Qt.Key_Home;
        if (noticeKey("", key, repeat)) return true;
        if (saverWakeKey === key && repeat) return true;
        if (screenSaver.playing) {
            if (!repeat) { saverWakeKey = key; host.wakeScreenSaver('key'); }
            return true;
        }
        if (!host.isBack(key)) backDelay.stop();
        if (key===Qt.Key_Home || (host.previewReturn && key===Qt.Key_F1)) {
            if (!repeat) host.homeDown(key===Qt.Key_F1 ? 'settings' : 'home');
            return true;
        }
        if (host.pinControlsActive) { host.externalCenterKey(key,repeat,false); return true; }
        if (host.previewReturn && host.shellWindow && (host.away || host.externalCenter)) {
            if (key===Qt.Key_F2) { if (!repeat) host.toggleControlCenter(); return true; }
            if (host.externalCenter) {
                if (host.shellWindow.waitingForFrame) {
                    if (host.isBack(key) && !repeat) host.shellWindow.hide();
                } else {
                    host.shellWindow.prioritizeInput();
                    host.externalCenterKey(key,repeat);
                }
                return true;
            }
        }
        if (center.blocking && (motion.drawsCard || tasks.visible)) {
            center.navigate(key,host.isBack(key),host.isOk(key),repeat); return true;
        }
        if (tasks.visible && !center.blocking) {
            tasks.key(key, host.isBack(key), host.isOk(key), repeat); return true;
        }
        if (transition.handleTransitionKey(host.isBack(key), host.isOk(key), key === Qt.Key_Home, repeat)) return true;
        screenSaver.activity();
        if (chooser && chooser.blocking && !center.blocking && !dialog.active && key!==Qt.Key_F2 && key!==Qt.Key_Home) {
            chooser.key(key,host.isBack(key),host.isOk(key),repeat);
            saverWakeKey=key;
            return true;
        }
        if (key === Qt.Key_F2) { if (!repeat) host.toggleControlCenter(); return true; }
        if (!center.blocking) return false;
        center.navigate(key, host.isBack(key), host.isOk(key), repeat);
        return true;
    }
    function centerRelease(key, repeat) {
        if (host.previewReturn && key === Qt.Key_Backslash) key = Qt.Key_Home;
        if (notices.expanded && key!==Qt.Key_Home) return true;
        if (saverWakeKey===key) {
            if (!repeat) {
                saverWakeKey=0;
                if (host.isOk(key) && chooser && chooser.opened && !center.blocking && !dialog.active) chooser.release();
            }
            return true;
        }
        if (screenSaver.playing) return true;
        if (key===Qt.Key_Home || (host.previewReturn && key===Qt.Key_F1)) { if (!repeat) host.homeUp(); return true; }
        if (host.pinControlsActive) { host.externalCenterKey(key,repeat,true); return true; }
        if (center.blocking) {
            if (host.isOk(key) && !repeat) {
                if (host.externalCenter) host.shellWindow.prioritizeInput();
                center.navigate(key, false, true, false, true);
            }
            return true;
        }
        if (tasks.visible) return true;
        if (motion.drawsCard) {
            if (host.isOk(key) && !repeat) { host.cancelTransitionPress(); }
            return true;
        }
        return key === Qt.Key_F2 || center.blocking;
    }
}
