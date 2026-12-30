import QtQuick 2.9
import TvosSuite.Preview 1.0
import "../../app/setup"
import "../../app/data/Store.js" as Store

SetupWizard {
    readonly property bool chooserSelected: Qt.application.arguments.indexOf("--home-chooser-selected") >= 0
    capabilities: chooserSelected || Qt.application.arguments.indexOf("--home-chooser") >= 0
                  ? ({homeChooser:true, home:false, remote:false}) : ({})
    backend: setupService
    backupPath: setupBackupPath
    deviceLanguage: tvSnapshot.language
    deviceRegion: tvSnapshot.region
    Component.onCompleted: Store.open()
    moviePlayer: Component { SetupVideo {} }
}
