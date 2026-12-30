import QtQuick 2.9
import "../design/materials/BackdropRegion.js" as Region

// Keep the original premultiplied RGB and opacity together through readback.
// Both grids sample exactly the odd pixel centres of the same 448 x 720 crop.
ShaderEffect {
    property variant source
    readonly property size grid: Qt.size(width, height)
    property int columns: 56
    // The two integer grids use uniform taps. The 168-column path below
    // integrates the fractional overlap explicitly.
    readonly property int cell: columns === 56 ? 8 : 4
    readonly property int taps: cell/2
    width: columns; height: Region.rows(columns); visible:false
    fragmentShader: "varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform highp vec2 grid;
        void main() {
            highp vec2 cellId=floor(qt_TexCoord0*grid);
            " + (columns === 168 ? "
            highp vec2 origin=2.0*(cellId+floor(cellId/3.0))+1.5;
            highp vec2 f=(1.0+mod(cellId,3.0))*0.25;
            highp vec2 size=vec2(448.,720.);
            highp vec4 top=mix(texture2D(source,origin/size),texture2D(source,(origin+vec2(2.,0.))/size),f.x);
            highp vec4 bottom=mix(texture2D(source,(origin+vec2(0.,2.))/size),texture2D(source,(origin+2.)/size),f.x);
            gl_FragColor=mix(top,bottom,f.y);" : "
            highp vec2 origin=cellId*"+cell+".0;
            highp vec4 sum=vec4(0.);
            for (int y=0; y<"+taps+"; ++y) for (int x=0; x<"+taps+"; ++x) {
                highp vec2 pos=origin+vec2(float(2*x),float(2*y))+1.5;
                sum+=texture2D(source,pos/vec2(448.,720.));
            }
            gl_FragColor=sum/"+(taps*taps)+".0;") + "
        }"
}
