import QtQuick 2.9
import QtTest 1.2
import "../../app/settings" as Launcher
import "../../app/data/Catalog.js" as Catalog

Item {
    width: 640; height: 240
    Launcher.SettingsAppArtwork { id: art; width: 400; height: 240; opacity: presence }
    Image {
        id: square
        x: art.width; width: art.height; height: art.height
        source: "../../assets/ui/launcher/icon.png"
    }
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
        function test_plainEdgesThroughCrossfade() {
            // Use the same flat grey pixels for both sources so any edge change is added by the renderer.
            var grey = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAMAAAADCAIAAADZSiLoAAAAE0lEQVR4nGM0MDBgAAMmCIXCAgAQOACWBciJ7gAAAABJRU5ErkJggg==';
            art.requested = {id: 'square', icon: grey};
            tryCompare(this, 'displayed', 'square');
            tryCompare(art, 'presence', 1);
            function checkEdges(frame) {
                var face = frame.pixel(200, 120);
                compare(face, Qt.rgba(48 / 255, 48 / 255, 48 / 255, 1));
                [[200, 0], [200, 239], [0, 120], [399, 120]].forEach(function (p) {
                    compare(frame.pixel(p[0], p[1]), face);
                });
            }
            var before = grabImage(art);
            checkEdges(before);
            verify(!Qt.colorEqual(before.pixel(0, 0), before.pixel(200, 120)));
            art.requested = {id: 'banner', tile: grey};
            tryVerify(function () { return art.mix > 0.2 && art.mix < 0.9; });
            var during = grabImage(art);
            checkEdges(during);
            // Overlapping two separately antialiased corners would change their coverage mid-fade.
            for (var x = 0; x < 42; x++)
                compare(during.pixel(x, 12), before.pixel(x, 12));
            tryCompare(this, 'displayed', 'banner');
            checkEdges(grabImage(art));
        }
        function test_nativeSquareAtMediumSize() {
            art.requested = {id: 'native', icon: square.source.toString()};
            tryCompare(this, 'displayed', 'native');
            tryCompare(art, 'presence', 1);
            tryCompare(square, 'status', Image.Ready);
            var preview = grabImage(art);
            var reference = grabImage(square);
            var inset = (art.width - square.width) / 2;
            // Compare off-centre interior pixels with the original fitted to one tile height.
            [48, 96, 168].forEach(function (x) {
                var y = 120;
                verify(Qt.colorEqual(preview.pixel(inset + x, y), reference.pixel(x, y)),
                       'Native artwork differs at x=' + x);
            });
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
