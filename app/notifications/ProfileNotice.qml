import QtQuick 2.9
import "../profiles"
import "../ui"
import "NoticeTypography.js" as Typography

Item {
    id: banner
    property var info
    property string preference
    readonly property var instruction:Ui.text("Hold %1 to switch profiles.", "\ufffc").split("\ufffc")
    implicitWidth:Math.min(660,Math.max(297,99+Math.max(name.implicitWidth,hint.visible ? hint.implicitWidth : 0)))
    ProfileAvatar {
        x:7; width:Math.max(0,banner.height-14); anchors.verticalCenter:parent.verticalCenter
        caption:false; person:banner.info ? banner.info.person : null
    }
    Column {
        x:banner.height+4; width:parent.width-99
        anchors.verticalCenter:parent.verticalCenter
        spacing:Ui.chinese ? 2 : 0
        UiText {
            id:name
            width:parent.width
            text:banner.info ? banner.info.person.name : ""
            textFormat:Text.PlainText; elide:Text.ElideRight
            font:Style.face(Typography.bodySize, Font.Bold); color:"white"
        }
        Row {
            id:hint
            readonly property font instructionFont:Style.face(Typography.bodySize, Typography.bodyWeight)
            readonly property color ink:Typography.bodyColor
            visible:!!banner.info && banner.info.hint
            spacing:Style.inlineKeySpacing
            UiText {
                text:banner.instruction[0].trim()
                font:hint.instructionFont
                color:Typography.bodyColor
            }
            RemoteKeyHint { preference:banner.preference; inkOpacity:hint.ink.a }
            UiText {
                text:banner.instruction[1].trim()
                font:hint.instructionFont
                color:Typography.bodyColor
            }
        }
    }
}
