import QtQuick 2.9
import QtTest 1.2
import "../../app/shell" as Launcher

Item {
    id: screen
    width: 960; height: 540
    Launcher.LauncherSession {
        id: launcher
        transformOrigin: Item.TopLeft; scale: 0.5
        platform: "mac"; watchInventory: false
    }

    TestCase {
        name: "ModalStack"
        when: windowShown

        function cornerBrightness() {
            return grabImage(screen).red(16, 16);
        }

        function test_alertDrawsAboveSettingsAndReceivesOK() {
            launcher.prefs.appearance = 'Light';
            launcher.openSettings();
            tryVerify(function () { return cornerBrightness() > 160; });
            var base = cornerBrightness();
            launcher.reportFailure("Test alert", null);
            tryVerify(function () { return cornerBrightness() < base - 45; });
            // The focused OK button must be painted and reachable over the settings page.
            var x = screen.width / 2 + 65, y = screen.height / 2 + 35;
            tryVerify(function () {
                var image = grabImage(screen);
                return image.red(Math.round(x * image.width / screen.width),
                                 Math.round(y * image.height / screen.height)) > 240;
            });
            launcher.keyDown(Qt.Key_Return, false);
            launcher.keyUp(Qt.Key_Return, false);
            tryVerify(function () { return Math.abs(cornerBrightness() - base) < 2; });
        }
    }
}
