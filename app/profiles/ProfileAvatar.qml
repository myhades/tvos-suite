import QtQuick 2.9
import "../ui"
import "../design/materials"
import "Profiles.js" as Profiles

Item {
    id: face
    property var person
    property bool selected
    property bool checked
    property bool pressed
    property bool light
    property bool caption:true
    property bool externalFocus:false
    property real plusFocus:selected ? 1 : 0
    property real pickerZoom:0
    property Item pickerTexture
    property point pickerOrigin
    property real elevation: !externalFocus && selected && !pressed ? 1 : 0
    Behavior on elevation { enabled:!face.pickerTexture; NumberAnimation { duration:175; easing.type:Easing.InOutSine } }
    readonly property int icon:person ? Math.max(0,Profiles.images.indexOf(person.image)) : 0
    readonly property string photo: person ? Profiles.photoName(person.image) : ""
    readonly property color tint:Profiles.colors[icon]
    height:width
    scale:pickerZoom || (externalFocus ? 1 : pressed ? .98 : selected ? (caption ? 1.12 : 1.15) : 1)
    Behavior on scale { enabled:!face.pickerZoom && !Accessibility.reduced; NumberAnimation { duration:face.pressed ? 85 : 260; easing.type:Easing.OutCubic } }
    Loader {
        z: -2 // Keep the shadow behind the gallery's add-photo disc at -1.
        active:face.pickerZoom || face.elevation>0
        opacity:face.pickerZoom ? 1 : face.elevation
        sourceComponent:Shadow {
            shapeW:face.width; shapeH:face.height; radius:shapeH/2
            blur:face.pickerZoom ? 24+40*face.elevation : 62
            dy:face.pickerZoom ? 8+9*face.elevation : 22.5
            strength:face.pickerZoom ? .115+.125*face.elevation : .31
        }
    }
    Item {
        anchors.fill:parent
        Rectangle {
            visible:!!face.person
            anchors.fill:parent
            radius:width/2; antialiasing:true
            gradient:Gradient {
                GradientStop { position:0; color:Qt.lighter(face.tint,1.22) }
                GradientStop { position:1; color:Qt.darker(face.tint,1.18) }
            }
        }
        Image {
            anchors.centerIn:parent; width:parent.width*.71; height:width
            source:face.icon ? "../../assets/ui/profile-images/"+Profiles.images[face.icon]+".png" : ""
            fillMode:Image.PreserveAspectFit; smooth:true; mipmap:true
        }
        Loader {
            id: portrait
            anchors.fill:parent
            active:!!face.photo
            sourceComponent: ShaderEffect {
                property variant source: Image {
                    source:face.photo ? String(Ui.profileFolder)+encodeURIComponent(face.photo)+"?v="+Ui.profileRevision : ""
                    asynchronous:true; autoTransform:true; cache:false
                    sourceSize:Qt.size(768,768)
                    fillMode:Image.PreserveAspectFit
                    visible:false
                }
                readonly property bool ready:source.status===Image.Ready
                visible:ready
                property real aspect:source.implicitWidth/Math.max(1,source.implicitHeight)
                property real diameter:width
                fragmentShader: "
                    varying highp vec2 qt_TexCoord0;
                    uniform sampler2D source;
                    uniform highp float aspect;
                    uniform highp float diameter;
                    uniform lowp float qt_Opacity;
                    void main() {
                        highp vec2 p=qt_TexCoord0-.5;
                        highp vec2 uv=.5+p*min(vec2(1.),vec2(1./aspect,aspect));
                        gl_FragColor=texture2D(source,uv)*clamp((.5-length(p))*diameter+.5,0.,1.)*qt_Opacity;
                    }"
            }
        }
        UiText {
            anchors.centerIn:parent; visible:!!face.person && !face.icon && !(portrait.item && portrait.item.ready)
            text:face.person ? Profiles.initials(face.person.name) : ""
            color:"white"; font.weight:Font.Medium; font.pixelSize:Math.round(face.width*(text.length>1 ? .40 : .49))
        }
        Loader {
            anchors.fill:parent
            active:!!face.pickerTexture
            opacity:face.person ? face.elevation : 1
            visible:opacity>0
            sourceComponent:PickerGlass {
                backdrop:face.pickerTexture
                origin:face.pickerOrigin
                surfaceScale:face.scale
                portrait:!!face.person
                focusAmount:face.elevation
            }
        }
        Rectangle {
            visible: !!face.pickerZoom && !face.pickerTexture && !face.person
            anchors.fill: parent; radius: width/2
            color: Qt.rgba(.24+.76*face.plusFocus, .24+.76*face.plusFocus, .25+.75*face.plusFocus, 1)
        }
        Repeater {
            model:face.person || face.pickerTexture ? 0 : 2
            Rectangle {
                anchors.centerIn:parent; width:face.width*.36; height:face.width*.046; radius:height/2
                rotation:index*90
                readonly property real progress:Math.max(0,Math.min(1,(face.plusFocus-.22)/.33))
                readonly property real ink:face.light ? 32/255 : 1-(223/255)*progress*progress*(3-2*progress)
                color:Qt.rgba(ink,ink,ink,1)
            }
        }
        Rectangle {
            visible:face.checked; width:parent.width*.226; height:width; radius:width/2
            anchors.right:parent.right; anchors.top:parent.top; color:"#30d158"
            UiText { anchors.centerIn:parent; text:"✓"; color:"white"; font.pixelSize:parent.width*.74 }
        }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: -6
        visible: Accessibility.focus && face.selected
        radius: width/2; color: "transparent"
        border.width: 6; border.color: "#818181"
    }
    UiText {
        visible:face.caption; anchors.top:parent.bottom; anchors.topMargin:10; anchors.horizontalCenter:parent.horizontalCenter
        width:parent.width+8; elide:Text.ElideRight; horizontalAlignment:Text.AlignHCenter
        text:face.person ? face.person.name : Ui.text("Add Profile")
        font:Style.face(22 + Style.compactStep, face.selected ? Font.DemiBold : Font.Medium)
        color:face.light && !face.selected ? "#181818" : "white"; opacity:face.selected ? 1 : .68
        // The chooser displays the ungraded still, independent of Settings appearance.
        layer.enabled: !!face.pickerTexture
        layer.smooth: true
        layer.effect: ShaderEffect {
            property variant source
            property variant backdrop:face.pickerTexture
            // The whole row shares one contrast decision, independent of focus scale.
            fragmentShader: "
                varying highp vec2 qt_TexCoord0;
                uniform sampler2D source;
                uniform sampler2D backdrop;
                uniform lowp float qt_Opacity;
                void main() {
                    mediump vec3 row=(texture2D(backdrop,vec2(.32,.59)).rgb+
                                      texture2D(backdrop,vec2(.50,.59)).rgb+
                                      texture2D(backdrop,vec2(.68,.59)).rgb)/3.;
                    mediump float y=dot(row,vec3(.2126,.7152,.0722));
                    lowp float a=texture2D(source,qt_TexCoord0).a*qt_Opacity;
                    gl_FragColor=vec4(vec3(y>.48 ? .095 : 1.),1.)*a;
                }"
        }
        Behavior on color { ColorAnimation { duration:120 } }
        Behavior on opacity { NumberAnimation { duration:120 } }
    }
}
