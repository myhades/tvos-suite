import QtQuick 2.9
import QtTest 1.2
import "../../app/folders" as Launcher

Item {
    id: screen
    width: 640; height: 360
    Rectangle { id: scene; anchors.fill: parent; color: '#314056' }
    Item { id: sourceTile; x: 20; y: 40; width: 250; height: 150 }
    Launcher.FolderGrid {
        id: grid; parent: sourceTile; anchors.fill: parent; backgroundItem: scene
        overlay: screen; homeTile: sourceTile
        onReorderRequested: {
            var items = members.slice();
            var ids = items.map(function (app) { return app.id; });
            items.splice(ids.indexOf(targetId), 0, items.splice(ids.indexOf(memberId), 1)[0]);
            folder = {id: folder.id, name: folder.name, members: items};
        }
    }
    TestCase {
        name: "FolderNavigation"
        when: windowShown
        SignalSpy { id: rename; target: grid; signalName: "renameRequested" }

        function group(size) {
            var members = [];
            for (var i = 0; i < size; i++) members.push({id: 'app' + i, name: 'App ' + i});
            return {id: 'folder:review', name: 'Review', members: members};
        }
        function enter(size) {
            grid.folder = group(size);
            grid.open();
            verify(!grid.canNavigate);
            tryCompare(grid, 'canNavigate', true);
        }
        function cleanup() {
            grid.reflowing = false; grid.arrivingId = ''; grid.fadingRemovals = {};
            grid.shown = false;
            tryCompare(grid, 'blocking', false);
        }
        function test_renameAfterOpening() {
            grid.folder = group(10);
            rename.clear();
            grid.open(true);
            compare(rename.count, 0);
            grid.shown = false;
            tryCompare(grid, 'blocking', false);
            compare(rename.count, 0);
            grid.open(true);
            tryCompare(rename, 'count', 1);
            compare(grid.expansion, 1);
            compare(grid.selected, -1);
        }
        function test_incompleteRow() {
            enter(5);
            grid.navigate(Qt.Key_Right);
            grid.navigate(Qt.Key_Right);
            grid.navigate(Qt.Key_Down);
            compare(grid.selected, 4);
            grid.navigate(Qt.Key_Right);
            compare(grid.selected, 4);
        }
        function test_pageAndTitleFocus() {
            enter(10);
            for (var i = 0; i < 2; i++) grid.navigate(Qt.Key_Down);
            for (i = 0; i < 3; i++) grid.navigate(Qt.Key_Right);
            compare(grid.page, 1);
            compare(grid.selected, 9);
            grid.navigate(Qt.Key_Left);
            compare(grid.page, 1);
            tryCompare(grid, 'canNavigate', true);
            grid.navigate(Qt.Key_Right);
            compare(grid.selected, 9);
            grid.navigate(Qt.Key_Left);
            tryCompare(grid, 'canNavigate', true);
            compare(grid.selected, 2);
            grid.navigate(Qt.Key_Up);
            compare(grid.selected, -1);
            grid.navigate(Qt.Key_Down);
            compare(grid.selected, 2);
        }
        function test_shrinkingInventory() {
            enter(10);
            grid.flip(1);
            grid.folder = group(1);
            compare(grid.page, 0);
            compare(grid.pagePosition, 0);
            compare(grid.selected, 0);
            grid.folder = group(0);
            tryCompare(grid, 'blocking', false);
        }
        function test_memberRemovalAndArrival() {
            enter(5);
            var kept = grid.tileAt(3), leaving = grid.tileAt(2);
            grid.fadingRemovals = {app2:true};
            tryVerify(function () { return leaving.opacity < 0.1; });
            grid.fadingRemovals = {};
            tryCompare(leaving, 'opacity', 1);
            var items = grid.members.slice();
            items.splice(2, 1);
            items.push({id:'new', name:'New'});
            grid.reflowing = true; grid.arrivingId = 'new';
            grid.folder = {id:grid.folder.id, name:grid.folder.name, members:items};
            compare(grid.tileAt(2), kept);
            verify(grid.tileAt(4).arrival < 1);
            tryVerify(function () { return kept.parent.column > 0 && kept.parent.column < 2; });
            tryCompare(kept.parent, 'column', 2);
            tryCompare(grid.tileAt(4), 'arrival', 1);
        }
        function test_reorderAcrossPages() {
            enter(10);
            grid.selected = 8;
            var tile = grid.tileAt(8);
            grid.startEditing();
            grid.navigate(Qt.Key_Right);
            tryCompare(grid, 'canNavigate', true);
            compare(grid.page, 1);
            compare(grid.editingId, 'app8');
            compare(grid.members[9].id, 'app8');
            compare(grid.tileAt(9), tile);
            grid.activate();
            verify(!grid.editing);
            verify(grid.shown);
        }
        function test_closeWaitsForMemberDefocus() {
            enter(3);
            var tile = grid.tileAt(0);
            tryVerify(function () { return tile.scale > 1.21; });
            grid.shown = false;
            verify(grid.waitingForRelease);
            compare(grid.expansion, 1);
            tryVerify(function () { return !grid.waitingForRelease; });
            verify(Math.abs(tile.scale - 1) < 0.0001);
            tryCompare(grid, 'blocking', false);
        }
        function test_returnToSettledHomeTile() {
            grid.folder = group(1);
            sourceTile.scale = 1.08;
            grid.open();
            compare(grid.originScale, sourceTile.scale);
            sourceTile.scale = 1.224;
            tryCompare(grid, 'canNavigate', true);
            grid.shown = false;
            tryCompare(grid, 'blocking', false);
            compare(grid.originScale, sourceTile.scale);
        }
        function test_sameSurfaceAndMembersThroughReturnFromSecondPage() {
            grid.folder = group(10);
            var panel = grid.panelItem;
            var stage = panel.parent;
            var first = grid.tileAt(0);
            var ninth = grid.tileAt(8);
            verify(first && ninth);
            verify(!grid.tileAt(9));
            compare(stage.parent, grid);
            grid.open();
            compare(stage.parent, screen);
            tryCompare(grid, 'canNavigate', true);
            grid.flip(1);
            tryCompare(grid, 'canNavigate', true);
            compare(grid.tileAt(0), first);
            grid.shown = false;
            tryCompare(grid, 'blocking', false);
            compare(stage.parent, grid);
            compare(grid.panelItem, panel);
            compare(grid.tileAt(0), first);
            compare(grid.tileAt(8), ninth);
            compare(grid.page, 0);
            compare(panel.opacity, 1);
            verify(!grid.tileAt(9));
        }
        function test_openMembersPaintAboveBackdrop() {
            var movies = group(5);
            // Missing icons deliberately display the neutral grid, regardless of app.color.
            movies.members[4].tile = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAD0lEQVR4nGNg+M+AQMRxAJ6jD/Flt2QIAAAAAElFTkSuQmCC";
            grid.folder = movies;
            grid.open();
            tryCompare(grid, 'canNavigate', true);
            tryCompare(grid.tileAt(4), 'artReady', true);
            waitForRendering(grid.tileAt(4), 500);
            var point = grid.tileAt(4).mapToItem(screen, 28, 75);
            var image = grabImage(screen);
            var x = Math.round(point.x), y = Math.round(point.y);
            verify(image.green(x, y) - image.red(x, y) > 100, [image.red(x,y),image.green(x,y),image.blue(x,y)].join(","));
        }
    }
}
