import QtQuick 2.9
import "../folders"

FolderGrid {
    overlay: folderLayer
    hiddenTile: appMotion.hiddenTile
    landingInk: appMotion.landingInk
    thumbnailBackdrop: folderGlass.item ? folderGlass.item.texture : null
    backdropSize: Qt.size(shelfBackground.width, shelfBackground.height)
    homeTile: parent ? parent.hostTile : null
    homeLight: homeTile ? homeTile.focusLight : 0
    reflowing: layoutSettle.running
    fadingRemovals: session.fadingRemovals
    leavingId: session.pendingMove && session.pendingMove.source === folderId ? session.pendingMove.id : ''
    arrivingId: session.arrivingMove && session.arrivingMove.target === folderId ? session.arrivingMove.id : ''
    folder: homeTile ? homeTile.app : null
    backgroundItem: homeScene
    onLaunchMember: session.launch(member)
    onRenameRequested: session.renameFolder(folder)
    menuMember: shown && appMenu.shown && session.menuApp ? session.menuApp.id : ''
    inputBlocked: !!session.menuApp || session.restoringMenuFocus || confirmDialog.active || nameDialog.visible
    suspendFocus: session.restoringMenuFocus || confirmDialog.active || nameDialog.visible
    holding: session.pressTarget === 'held'
    holdInterval: session.longPressMs
    onMenuRequested: { session.openAppMenu(); if (session.menuApp) dragHold.arm(session.menuApp.id); }
    onPointerHeld: session.selectStarted = Date.now()
    onPointerReleased: dragHold.stop()
    onReorderRequested: session.reorderFolderMember(folderId, memberId, targetId)
    onBlockingChanged: if (!blocking) session.pointerLockUntil = Date.now() + 240
    onShownChanged: if (!shown && session.menuApp && !session.menuApp.folder) session.closeMenu()
}
