import QtQuick 2.9
import "../ui/Symbols.js" as Symbols

// Match the transparent separation in tv.and.hifispeaker at 36 x 27.
Item {
    id: icon
    property bool mini
    property color ink: "white"
    function fit(image, x, y, w, h) {
        var scale = Math.min(w / Math.max(1,image.implicitWidth), h / Math.max(1,image.implicitHeight));
        var iw = image.implicitWidth * scale, ih = image.implicitHeight * scale;
        return Qt.vector4d(x + (w-iw)/2, y + (h-ih)/2, iw, ih);
    }
    Image {
        id: tv
        visible: false
        mipmap: true
        source: "../../assets/ui/" + Symbols.resolve("tv", "", "auto", false, "regular", "volume").path
    }
    Image {
        id: pod
        visible: false
        mipmap: true
        source: icon.mini ? "../../assets/ui/home-symbols/optical/homepodmini.fill@semibold-mask.png"
                          : "../../assets/ui/home-symbols/optical/homepod.fill@semibold-mask.png"
    }
    Image {
        id: layers
        visible: false
        mipmap: true
        source: "../../assets/ui/" + Symbols.resolve("", icon.mini ? "homepodMini" : "homepod",
                                                    "hierarchy", false, "semibold").path
    }
    ShaderEffect {
        anchors.fill: parent
        visible: tv.status === Image.Ready && pod.status === Image.Ready && layers.status === Image.Ready
        property variant rear: tv
        property variant front: pod
        property variant detail: layers
        property vector4d tvBox: icon.fit(tv,0,0,201,164)
        property vector4d podBox: icon.fit(pod,icon.mini ? 111 : 139,61,icon.mini ? 119 : 91,116)
        property color tint: icon.ink
        fragmentShader: "varying highp vec2 qt_TexCoord0;
            uniform sampler2D rear;
            uniform sampler2D front;
            uniform sampler2D detail;
            uniform highp vec4 tvBox;
            uniform highp vec4 podBox;
            uniform lowp vec4 tint;
            uniform lowp float qt_Opacity;
            lowp float maskAt(sampler2D tex, highp vec2 uv) {
                highp vec2 edge = abs(uv - .5);
                return texture2D(tex, uv, -.45).a * step(max(edge.x,edge.y),.5);
            }
            void main() {
                highp vec2 p = (qt_TexCoord0 - .5) * vec2(236.,177.) + vec2(115.,88.5);
                highp vec2 uv = (p - podBox.xy) / podBox.zw;
                lowp float speaker = maskAt(front,uv);
                lowp float screen = maskAt(rear,(p - tvBox.xy) / tvBox.zw);
                highp vec2 d = vec2(11.,0.) / podBox.zw;
                highp vec2 e = vec2(0.,11.) / podBox.zw;
                lowp float cut = max(maskAt(front,uv+d),maskAt(front,uv-d));
                cut = max(cut,max(maskAt(front,uv+e),maskAt(front,uv-e)));
                highp vec2 a = (d+e)*.7071, b = (d-e)*.7071;
                cut = max(cut,max(maskAt(front,uv+a),maskAt(front,uv-a)));
                cut = max(cut,max(maskAt(front,uv+b),maskAt(front,uv-b)));
                gl_FragColor = tint * qt_Opacity * (maskAt(detail,uv) + .502*screen*(1.-max(cut,speaker)));
            }"
    }
}
