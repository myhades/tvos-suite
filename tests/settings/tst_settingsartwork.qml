import QtQuick 2.9
import QtTest 1.2
import "../../app/settings" as Launcher
import "../../app/data/Catalog.js" as Catalog

Item {
    width: 640; height: 240
    Launcher.SettingsAppArtwork { id: art; width: 400; height: 240; opacity: presence }
    TestCase {
        id: testCase
        name: "SettingsAppArtwork"
        when: windowShown
        readonly property string displayed: art.shown.app ? art.shown.app.id : ''
        readonly property string displayedSource: art.shown.iconSource

        function focusApp(id) {
            art.requested = {id: id, name: id, tile: Qt.resolvedUrl("../../assets/ui/settings.png")};
        }
        function test_resolvedIconSource() {
            Catalog.DATA_DIR = Qt.resolvedUrl('../../assets/ui/launcher').toString().replace(/^file:\/\//, '');
            var base = {id: 'player'};
            var info = {tileIcon: 'icon.png', storeTile: 'icon-large.png'};
            var options = {artworkRoot: Qt.resolvedUrl('../../assets/ui/launcher/').toString(), storeIcons: true, iconRevision: 1, layers: {player: {tile: 'icon.png', planes: ['icon.png', 'icon-large.png']}}};
            function expect(source) {
                art.requested = Catalog.withArt(base, info, options);
                tryCompare(testCase, 'displayed', base.id);
                tryCompare(testCase, 'displayedSource', source);
            }
            expect('Built-in');
            options.layers.player.planes[1] = 'missing-plane.png';
            expect('Built-in');
            options.layers = null;
            expect('App Store');
            options.storeIcons = false;
            expect('System Icon');
            delete info.tileIcon;
            expect('Built-in'); // Built-in app grid.
        }
        function test_missingArtworkUsesGrid() {
            art.requested = {id: 'missing', name: 'No Icon', color: '#000000'};
            tryCompare(this, 'displayed', 'missing');
            var frame = grabImage(art);
            verify(frame.red(40, 50) > 245);
            verify(frame.red(200, 120) < 230 && frame.red(200, 120) > 170);
        }
        function test_fastScrollAndRetarget() {
            focusApp('A');
            tryCompare(this, 'displayed', 'A');
            tryCompare(art, 'presence', 1);
            focusApp('B');
            focusApp('C');
            compare(art.incoming.app, null);
            tryVerify(function () { return art.mix > 0 && art.incoming.app.id === 'C'; });
            focusApp('D');
            tryCompare(this, 'displayed', 'D');
            verify(art.shown.ready);
            art.requested = null;
            tryCompare(art, 'presence', 0);
        }
        function test_deviceIllustrationCutsAcrossAnActiveBlend() {
            art.requested = null;
            focusApp('first');
            tryCompare(this, 'displayed', 'first');
            compare(art.presence, 1);
            focusApp('next');
            tryVerify(function () { return art.mix > 0; });
            art.requested = null;
            compare(art.presence, 0);
            compare(art.mix, 0);
            compare(art.incoming.app, null);
            focusApp('third');
            verify(!art.presence || displayed === 'third');
            tryCompare(this, 'displayed', 'third');
            compare(art.presence, 1);
            compare(art.mix, 0);
            art.requested = null;
        }
    }
}
