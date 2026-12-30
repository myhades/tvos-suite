import QtQuick 2.9
import "greeting/SetupMark.js" as Mark

Image {
    source:"../../assets/ui/settings-device-mark.png"
    x:Mark.textureX-width/2; y:Mark.centerY-height/2
    width:Mark.fieldWidth*Mark.scale*sourceSize.width/(sourceSize.width+2*Mark.padding)
    height:Mark.fieldHeight*Mark.scale*sourceSize.height/(sourceSize.height+2*Mark.padding)
    mipmap:true
}
