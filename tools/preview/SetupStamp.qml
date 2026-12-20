import QtQuick 2.9

// Temporary matte for the opening greeting.
ShaderEffect {
    property variant source:Image {
        source:"../../.preview/setup/hello.png"
        visible:false
    }
    fragmentShader:"
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform lowp float qt_Opacity;
        void main(){
            mediump float r=texture2D(source,qt_TexCoord0).r;
            // A bright cloud behind the last stroke needs a higher matte threshold.
            mediump float cloud=smoothstep(.73,.97,qt_TexCoord0.x) *
                smoothstep(.29,.34,qt_TexCoord0.y)*(1.0-smoothstep(.56,.62,qt_TexCoord0.y));
            mediump float ink=smoothstep(.15+.34*cloud,.40+.16*cloud,r);
            ink*=1.0-smoothstep(.974,.978,qt_TexCoord0.x);
            mediump float a=ink*(.41+.53*r);
            gl_FragColor=vec4(a)*qt_Opacity;
        }"
}
