import QtQuick 2.9
import QtTest 1.2
import "../../app/settings" as Launcher

Item {
    width: 960; height: 540
    Launcher.SettingsView {
        id: view
        transformOrigin: Item.TopLeft; scale: 0.5
        opened: true; reveal: 1
    }
    TestCase {
        name: "SettingsScroll"
        when: windowShown
        SignalSpy { id: deferred; target: view; signalName: "deferredKeyReady" }

        function model(count, twoLines) {
            var rows = [];
            for (var i = 0; i < count; ++i) rows.push({label: String(i)});
            return {title: "List", rows: rows, twoLineRows: !!twoLines};
        }
        function init() { view.reset(); }
        function setAppearanceImmediately(name) {
            view.opened = false;
            view.appearance = name;
            view.opened = true;
        }
        function test_appearanceReversesFromVisibleColor() {
            setAppearanceImmediately('Light');
            view.appearance = 'Dark';
            compare(view.labelColor, Qt.rgba(1, 1, 1, 1));
            tryVerify(function () { return view.lightMix < .8 && view.lightMix > .2; });
            var before = view.lightMix;
            view.appearance = 'Light';
            fuzzyCompare(view.lightMix, before, .01);
            tryCompare(view, 'lightMix', 1);
            compare(view.baseColor, '#b2b1b3');
        }
        function test_shadowOnNextRow_data() {
            return [{tag: 'light', theme: 'Light'}, {tag: 'dark', theme: 'Dark'}];
        }
        function test_modalReleasesAndRestoresRowFocus() {
            setAppearanceImmediately('Light');
            view.present('list', model(4), 1, 0);
            view.suspendFocus = true;
            verify(!view.currentPanel.focusVisible && !view.currentPanel.interactive);
            wait(150);
            var picture = grabImage(view);
            var x = Math.round(1500 * picture.width / view.width);
            compare(picture.red(x, Math.round(300 * picture.height / view.height)),
                    picture.red(x, Math.round(380 * picture.height / view.height)));
            view.suspendFocus = false;
            verify(view.currentPanel.focusVisible && view.currentPanel.interactive);
            compare(view.index, 1);
        }
        function test_shadowOnNextRow(data) {
            setAppearanceImmediately(data.theme);
            view.present('list', model(5), 0, 0);
            wait(150);
            var picture = grabImage(view);
            function redAt(y) {
                return picture.red(Math.round(1500 * picture.width / view.width),
                                   Math.round(y * picture.height / view.height));
            }
            // Sample the same unfocused row just inside its upper edge and below the shadow.
            var ratio = redAt(270) / redAt(320);
            verify(ratio > .73 && ratio < .85, 'brightness under the focused row: ' + ratio);
        }
        function test_inputWaitsForSlideCompletion() {
            deferred.clear();
            view.present('parent', model(2), 0, 0);
            view.present('child', model(2), 0, 1);
            view.pendingKey = Qt.Key_Back;
            tryVerify(function () { return view.titleMix > 0 && view.titleMix < 1; });
            view.present('child', model(2), 0, 0); // A live data refresh can occur during the slide.
            compare(deferred.count, 0);
            tryCompare(deferred, 'count', 1);
            compare(view.titleMix, 1);
            compare(view.otherPanel.pageId, '');
            compare(deferred.signalArguments[0][0], Qt.Key_Back);
            compare(view.pendingKey, 0);
        }
        function settle() {
            var panel = view.currentPanel;
            tryCompare(panel, 'scrollOffset', panel.scrollDestination);
        }
        function test_directionChanges_data() {
            return [{tag: 'single-line', twoLines: false}, {tag: 'two-line', twoLines: true}];
        }
        function test_directionChanges(data) {
            view.present('list', model(40, data.twoLines), 0, 0);
            var p = view.currentPanel;
            compare(p.scrollOffset, 0);
            view.selectRow(18); settle();
            var offset = p.scrollOffset;
            var secondBelowEnd = p.topInset + p.rowOffsets[20] - offset + p.rowHeight;
            fuzzyCompare(secondBelowEnd, data.twoLines ? 870 + p.rowHeight * 0.1 : 887, 0.01);

            view.selectRow(17);
            compare(p.scrollDestination, offset);
            view.present('list', model(40, data.twoLines), 17, 0);
            compare(p.scrollOffset, offset);
            view.selectRow(18);
            compare(p.scrollDestination, offset);
            view.selectRow(10); settle();
            verify(p.scrollOffset < offset);
            var secondAbove = p.topInset + p.rowOffsets[8] - p.scrollOffset;
            fuzzyCompare(secondAbove, data.twoLines ? -p.rowHeight * 0.1 : 0, 0.01);
            view.selectRow(11);
            compare(p.scrollDestination, p.scrollOffset);
            view.selectRow(39); settle();
            compare(p.scrollOffset, p.maxScroll);
            view.selectRow(0); settle();
            compare(p.scrollOffset, 0);
        }
        function test_reverseDuringScroll() {
            view.present('list', model(40), 13, 0);
            var p = view.currentPanel, start = p.scrollOffset;
            view.selectRow(14);
            tryVerify(function () { return p.scrollOffset > start && p.scrollOffset < p.scrollDestination; });
            var destination = p.scrollDestination;
            view.selectRow(13);
            compare(p.rowIndex, 13);
            compare(p.scrollDestination, destination);
            settle();
            compare(p.scrollOffset, destination);
            view.selectRow(14);
            view.selectRow(15);
            tryVerify(function () { return p.scrollOffset > destination && p.scrollOffset < p.scrollDestination; });
            var onScreen = p.scrollOffset;
            view.selectRow(4);
            compare(p.scrollOffset, onScreen);
            verify(p.scrollDestination < onScreen);
            settle();
        }
        function test_interruptedReflow() {
            var expanded = model(30), collapsed = model(30);
            for (var i = 9; i < 12; ++i) collapsed.rows[i].hidden = true;
            view.present('list', expanded, 8, 0);
            var p = view.currentPanel;
            view.present('list', collapsed, 8, 0);
            tryVerify(function () { return p.reflow > 0 && p.reflow < 1; });
            var y = p.rowOffsets[12];
            view.present('list', expanded, 8, 0);
            fuzzyCompare(p.rowOffsets[12], y, .01);
            view.selectRow(12);
            var destination = p.scrollDestination;
            settle();
            compare(p.rowOffsets[12], 12 * 80);
            compare(p.scrollOffset, destination);
            compare(p.scrollFor(12, 0), destination);
        }
        function test_shortAndShrinkingLists() {
            view.present('list', model(40), 20, 0);
            var p = view.currentPanel;
            verify(p.scrollOffset > 0);
            view.present('list', model(3), 2, 0);
            compare(p.scrollOffset, 0);
            view.selectRow(0);
            compare(p.scrollDestination, 0);
        }
    }
}
