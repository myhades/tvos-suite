import QtQuick 2.9
import QtTest 1.2
import "../../app/shelf" as Launcher

Item {
    id: home
    width: 1920; height: 1080
    property int card: 0
    property string mode: "home"
    property string pressTarget: ""
    property int selected: 0
    property int shelfApp: 0
    property var apps: [{ id: "wall" }]
    property int marginX: 90
    property int cardW: 840
    property int cardGap: 48
    property real dockShift: 0
    property real gridFrost: 0
    property real gridShade: 0
    function wallTexture() { return null; }

    Item {
        id: picture
        property bool paging: false
        property real offset: 0
        property real clipLeft: 0
        property real clipRight: home.width
    }
    Launcher.ShelfFace { id: face; homeView: home }
    TestCase {
        name: "PosterWallHeading"
        when: windowShown

        function staysAt(heading, y) {
            for (var i = 0; i < 12; ++i) {
                wait(20);
                fuzzyCompare(heading.y, y, 0.05);
            }
        }
        function test_longTitleAcrossGroups() {
            var items = [];
            for (var i = 0; i < 16; ++i)
                items.push({shape:'poster', groupId: i < 8 ? 'a' : 'b',
                            sectionTitle: i < 8 ? 'Continue Watching Movies and TV Shows' : 'Recently Added'});
            home.card = 0;
            home.mode = 'home';
            face.enter({appId:'wall', slot:0, style:'row', items:items}, picture);
            var first = findChild(face, 'wallHeading');
            verify(first);
            var rest = first.y, fullWidth = first.width;
            verify(fullWidth > 720);
            home.mode = 'shelf';
            home.card = 2;
            tryVerify(function() { return first.y < rest - 15; });
            home.card = 3;
            tryCompare(first,'y',rest);
            home.card = 10;
            tryVerify(function() { return first.x < 0; });
            compare(first.width,fullWidth);
            home.card = 15;
            compare(face.scrollOffset,3960);
            home.card = 14;
            compare(face.scrollOffset,3960);
            home.card = 0;
            home.mode = 'home';
        }
        function test_leftSlotAfterScroll() {
            face.enter({ appId: "wall", slot: 0, style: "row", items: [{}, {}, {}, {}] }, picture);
            var heading = findChild(face, "wallHeading");
            verify(heading);
            var rest = heading.y;
            home.mode = "shelf";
            wait(250);
            var raised = heading.y;
            verify(raised < rest);
            home.card = 1;
            tryCompare(heading, "y", rest);
            home.card = 2;
            compare(face.firstVisibleCard, 1);
            staysAt(heading, rest); // Right to right while scrolling.
            home.card = 1;
            compare(face.firstVisibleCard, 1);
            tryCompare(heading, "y", raised); // Poster 2 now occupies the left slot.
            home.card = 0;
            compare(face.firstVisibleCard, 0);
            staysAt(heading, raised); // Left to left while scrolling.
            home.mode = "home";
            tryCompare(heading, "y", rest);
        }
    }
}
