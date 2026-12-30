import QtQuick 2.9

ShaderEffect {
    property variant source
    property bool sparseHud: false
    property bool preparing: false
    property real phase:-1
    fragmentShader: "varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform lowp float qt_Opacity;
        uniform highp float phase;
        uniform bool sparseHud;
        uniform bool preparing;
        void main() {
            highp vec4 c=texture2D(source,qt_TexCoord0);
            if (phase>=0.) {
                highp vec2 q=floor(qt_TexCoord0*vec2(448.,720.));
                highp vec2 pilot=q-vec2(129.,97.);
                highp vec2 b=floor(pilot/64.), w=mod(pilot,64.);
                if (all(greaterThanEqual(b,vec2(0.))) && all(lessThan(b,vec2(4.))) &&
                    w.y==0. && (w.x==0. || w.x==2.) && (sparseHud || c.a>=6./255.)) {
                    highp float i=b.x+4.*b.y;
                    highp vec3 powers=vec3(1.,2.,4.);
                    highp float parity=dot(mod(floor(i/powers),2.),mod(floor(phase/powers),2.));
                    bool positive=mod(parity+floor(i/8.),2.)<.5;
                    highp float mark=(positive==(w.x==0.)) ? 3./255. : -3./255.;
                    // A standalone HUD may cover none of the pilot pairs. Give only
                    // those 32 pixels enough alpha to carry the same +/-3 code signal.
                    c.a=max(c.a,6./255.);
                    c.rgb=clamp(c.rgb,vec3(3./255.),vec3(c.a-3./255.))+mark;
                }
            }
            gl_FragColor=preparing ? vec4(0.) : c*qt_Opacity;
        }"
}
