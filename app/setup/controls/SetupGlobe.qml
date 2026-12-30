import QtQuick 2.9
import "../../ui"
import "../../design/motion/Curves.js" as Curves

// Use the full-resolution SF masks throughout, including the settled frame.
// Times below are relative to the first trace of ink, not the page slide.
ShaderEffect {
    id: icon
    property bool region
    property real elapsed: -1
    property real departure: 1
    property color ink: Style.setupAccent
    property variant source: Image {
        visible: false
        smooth: true
        mipmap: true
        source: "../../../assets/ui/home-symbols/" + (icon.region ? "globe.americas.fill" : "globe") + ".png"
    }
    function at(curve) {
        return Curves.progressAt(curve,Math.max(0,elapsed)/curve.duration);
    }
    // Both shots show the rim growing after the lines have finished.
    // Use the continuous second shot for the tail missing at the cut in frame 126.
    readonly property var sizeCurve: Curves.fromPoints([
        [0,.49],[50,.59],[100,.68],[167,.75],[233,.82],[300,.87],
        [367,.91],[467,.96],[583,.985],[750,1]])
    readonly property var regionSize: Curves.fromPoints([
        [0,.48],[33,.53],[83,.605],[133,.66],[183,.74],[233,.80],
        [283,.855],[366,.91],[466,.96],[566,.98],[716,1]])
    readonly property var light: Curves.fromPoints([
        [0,0],[33,.12],[67,.23],[100,.36],[133,.55],[167,.83],[200,.97],[233,1]])
    readonly property var languageLight: Curves.fromPoints([
        [0,0],[17,.27],[50,.52],[83,.76],[117,.95],[150,1]])
    readonly property var outline: Curves.fromPoints([
        [0,0],[17,.12],[50,.25],[100,.45],[150,.61],[217,.75],
        [283,.85],[350,.93],[433,.978],[550,1]])
    readonly property var grid: Curves.fromPoints([
        [0,0],[50,0],[83,.04],[133,.17],[183,.31],[233,.46],
        [283,.61],[350,.79],[433,.93],[550,1]])
    // Horizontal travel of the leading coastline inside the circular clip.
    readonly property var coast: Curves.fromPoints([
        [0,0],[33,.09],[67,.32],[117,.44],[183,.60],[233,.74],
        [283,.82],[366,.92],[433,.967],[517,.99],[617,1]])
    readonly property real sweep: at(outline)
    readonly property real lines: at(grid)
    readonly property real travel: at(coast)
    scale: at(region ? regionSize : sizeCurve)
    opacity: elapsed<=0 ? 0 : departure*at(region ? light : languageLight)
    fragmentShader: "
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D source;
        uniform lowp vec4 ink;
        uniform lowp float qt_Opacity;
        uniform bool region;
        uniform highp float sweep;
        uniform highp float lines;
        uniform highp float travel;
        void main() {
            highp vec2 p=qt_TexCoord0*2.0-1.0;
            highp float radius=length(p);
            lowp float mask=texture2D(source,qt_TexCoord0).a;
            if (region) {
                highp vec2 q=p+vec2(1.40*(1.0-travel),0.0);
                // Take the rim profile from the clear ocean on the right.
                // Keep the attached coastline out of the rim as the land moves.
                highp float dist=length(q);
                highp vec2 inside=q*min(1.0,.838/max(.001,dist));
                lowp float land=texture2D(source,inside*.5+.5).a;
                land*=1.0-smoothstep(.864,.89,dist);
                lowp float ring=texture2D(source,vec2(.5+min(radius,1.0)*.5,.5)).a;
                ring*=smoothstep(.76,.83,radius)*(1.0-smoothstep(.99,1.,radius));
                mask=max(ring,land*(1.0-smoothstep(.87,.91,radius)));
            } else {
                highp float angle=atan(p.x,0.00001-p.y)/6.2831853;
                if (angle<0.0) angle+=1.0;
                highp float arc=1.0-smoothstep(sweep-.006,sweep+.006,angle);
                highp vec2 tip=vec2(sin(sweep*6.2831853),-cos(sweep*6.2831853))*.93;
                arc=max(arc,1.0-smoothstep(.055,.078,length(p-tip)));
                // Centre cross grows from the origin. Opposite quadrants draw
                // together, following the two pairs of latitude/longitude arcs.
                highp vec2 a=abs(p);
                highp float crossMask=1.0-smoothstep(.064,.082,min(a.x,a.y));
                highp float crossInk=1.0-smoothstep(lines-.02,lines+.02,max(a.x,a.y));
                highp float along=clamp(.72-.55*abs(p.x-p.y),0.0,1.0);
                highp float diagonal=1.0-smoothstep(lines-.045,lines+.045,along);
                // Hide isolated tips until the outer stroke reaches their longitude.
                diagonal*=max(arc,1.0-smoothstep(.57,.76,radius));
                highp float interior=mix(diagonal,crossInk,crossMask)*smoothstep(0.0,.07,lines);
                mask*=mix(interior,arc,smoothstep(.844,.87,radius));
            }
            gl_FragColor=ink*(mask*qt_Opacity);
        }"
}
