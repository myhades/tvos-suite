import QtQuick 2.9
import "SetupMark.js" as Mark

// Optical profile for the handwriting only. The letter fields describe a
// swept circular nib, not a frosted panel or a flat opacity mask.
ShaderEffect {
    property variant scene
    property variant refracted
    property variant logo
    property variant outgoing
    property variant incoming
    property real brightness
    property real morph
    property real pen
    property vector4d trail
    property real colorTrail
    property real pathLength
    property real nextPathLength
    property real nibAngle
    property point nib
    property real nibRadius
    readonly property point origin: Qt.point(x+width/2,y+height/2)
    readonly property point markOrigin: Qt.point(Mark.textureX-origin.x,Mark.centerY-origin.y)
    readonly property size markField: Qt.size(Mark.fieldWidth,Mark.fieldHeight)
    readonly property real markScale: Mark.scale
    property point penOrigin
    property real magnification
    property bool opening: true
    property real sweep
    // Move the two specular lobes together while the pen paths change.
    property real lightAngle
    // Exchange the two reflections continuously as the light passes
    // edge-on. The wipe already attenuates the glass at the seam.
    readonly property point lightAxis: Qt.point(Math.cos(lightAngle+.106),Math.sin(lightAngle+.106))
    readonly property real exchange: {
        var t=Math.max(0,Math.min(1,(-lightAngle/Math.PI-.39)/.22));
        return t*t*(3-2*t);
    }
    readonly property point returnAxis: Qt.point(Math.cos(lightAngle),Math.sin(lightAngle))
    // Keep the grazing glint visible at the midpoint. The two sides
    // are already attenuated by both stroke opacity and the exchange.
    readonly property real reflection: 1-.26*Math.pow(Math.sin(2*lightAngle),2)
    property size extent:Qt.size(width,height)
    fragmentShader: "
        #ifdef GL_ES
        #extension GL_OES_standard_derivatives : enable
        #endif
        varying highp vec2 qt_TexCoord0;
        uniform sampler2D scene;
        uniform sampler2D refracted;
        uniform sampler2D logo;
        uniform sampler2D outgoing;
        uniform sampler2D incoming;
        uniform highp vec2 extent;
        uniform highp float nibAngle;
        uniform highp vec2 nib;
        uniform highp float nibRadius;
        uniform highp vec2 origin;
        uniform highp vec2 markOrigin;
        uniform highp vec2 markField;
        uniform highp float markScale;
        uniform highp float brightness;
        uniform highp float morph;
        uniform highp float pen;
        uniform highp vec4 trail;
        uniform highp float colorTrail;
        uniform highp float pathLength;
        uniform highp float nextPathLength;
        uniform highp vec2 penOrigin;
        uniform highp float magnification;
        uniform highp float sweep;
        uniform highp vec2 lightAxis;
        uniform highp vec2 returnAxis;
        uniform highp float reflection;
        uniform highp float exchange;
        uniform bool opening;
        uniform lowp float qt_Opacity;
        const highp vec2 gridOrigin=vec2(540.,180.);
        const highp vec2 screen=vec2(1920.,1080.);
        // Each grid cell indexes only the quadratic arcs that can touch
        // this pixel. Positions and writing times use two bytes per scalar.
        highp vec3 readData(sampler2D atlas, highp float address) {
            highp vec2 cell=vec2(mod(address,512.),floor(address/512.));
            return floor(texture2D(atlas,(cell+.5)/vec2(512.,128.)).rgb*255.+.5);
        }
        highp float word(highp vec3 bytes) { return bytes.x*256.+bytes.y; }
        highp vec4 pointAt(sampler2D atlas, highp float address) {
            highp vec3 a=readData(atlas,address);
            highp vec3 b=readData(atlas,address+1.);
            return vec4(word(a)/60.-540.,word(b)/128.-180.,(a.z-128.)/3.,b.z*.125);
        }
        struct Hit {
            highp vec2 offset;
            highp float radius;
            highp float depth;
            highp float time;
            highp float edge;
            highp float layer;
            highp vec2 slope;
        };
        Hit emptyHit() { return Hit(vec2(0.),1.,-100.,-100.,100.,0.,vec2(0.)); }
        void project(sampler2D atlas, highp vec2 pos, highp float widthScale,
                     highp float distanceScale, out Hit first, out Hit second) {
            first=emptyHit();
            second=emptyHit();
            highp vec2 tile=floor((pos+gridOrigin)/8.);
            if(any(lessThan(tile,vec2(0.))) || any(greaterThanEqual(tile,vec2(135.,48.)))) return;
            highp vec3 cell=readData(atlas,tile.x+tile.y*135.);
            for(int i=0;i<48;i++) {
                if(float(i)>=cell.z) break;
                highp float ptr=word(readData(atlas,word(cell)+float(i)));
                highp vec3 start=readData(atlas,ptr+6.);
                highp float t0=word(start)/65535.;
                if(t0>pen) break;
                highp float t1=word(readData(atlas,ptr+7.))/65535.;
                highp float endT=min(1.,(pen-t0)/max(.000001,t1-t0));
                highp vec4 a=pointAt(atlas,ptr);
                highp vec4 mid=pointAt(atlas,ptr+2.);
                highp vec4 ab=pointAt(atlas,ptr+4.)-a;
                highp vec4 curve=4.*(mid-a-.5*ab);
                highp vec2 ap=pos-a.xy;
                highp float t=clamp(dot(ap,ab.xy)/max(.0001,dot(ab.xy,ab.xy)),0.,endT);
                for(int j=0;j<2;j++) {
                    highp vec2 tangent=ab.xy+curve.xy*(1.-2.*t);
                    highp vec2 diff=ap-t*(ab.xy+curve.xy*(1.-t));
                    t=clamp(t+dot(diff,tangent)/max(.001,dot(tangent,tangent)+2.*dot(diff,curve.xy)),0.,endT);
                }
                highp vec4 center=a+t*(ab+curve*(1.-t));
                highp vec2 v=pos-center.xy;
                highp float written=mix(t0,t1,t);
                highp float pressure=1.;
                if(written>trail.y) {
                    highp float rise=smoothstep(trail.x,max(trail.x+.00001,pen),written);
                    highp float swell=smoothstep(trail.y,max(trail.y+.00001,trail.x),written);
                    pressure+=trail.z*swell-trail.w*rise;
                }
                highp float r=center.w*widthScale*pressure;
                highp float d=length(v)-r;
                if(d>1.5) continue;
                highp float time=written*distanceScale;
                highp vec2 tangent=ab.xy+curve.xy*(1.-2.*t);
                highp vec2 tilt=(readData(atlas,ptr+8.).xy-128.)/127.;
                highp vec2 slope=tangent*mix(tilt.x,tilt.y,t)/max(.001,length(tangent));
                Hit h=Hit(v,r,center.z,time,d,start.z,slope);
                // Adjacent segments of one stroke form one surface. Keep
                // the other pass at a crossing for subpixel occlusion.
                if(start.z==first.layer && abs(time-first.time)<30.) {
                    if(d<first.edge) first=h;
                } else if(start.z==second.layer && abs(time-second.time)<30.) {
                    if(d<second.edge) second=h;
                } else if(d<first.edge) {
                    second=first;
                    first=h;
                } else if(d<second.edge) second=h;
                if(second.edge<first.edge) { Hit tmp=first; first=second; second=tmp; }
            }
        }
        highp float logoField(highp vec2 p) {
            highp vec2 uv=p/markField+.5;
            highp vec3 logoD=128.-texture2D(logo,uv).rgb*255.;
            highp float a=abs(logoD.r);
            logoD.r=sign(logoD.r)*(min(96.,a)*.125+max(0.,a-96.)*(64./31.));
            logoD.gb*=.592;
            highp float apple=mix(logoD.r,logoD.g,smoothstep(.04,.22,morph));
            apple=mix(apple,logoD.b,smoothstep(.22,.71,morph));
            // End on the same circle used by the first sample of the pen.
            return mix(apple,length(p)-nibRadius*magnification/markScale,smoothstep(.71,1.,morph));
        }
        // Fit to cross sections of the recording in display RGB. Signed
        // incidence runs continuously from the shadow wall to the lit wall.
        // In particular there is no switch of light models at the axis.
        highp vec3 tube(highp vec3 transmission, highp vec2 n, highp float dark) {
            highp float r=min(1.,length(n));
            highp float u=r*r;
            highp vec2 rotated=mat2(returnAxis.x,-returnAxis.y,returnAxis.y,returnAxis.x)*n*(1.-2.*exchange);
            highp float q=clamp(dot(rotated,vec2(.70710678)),-1.,1.);
            highp float v=q*q;
            highp float edge=smoothstep(.74,1.,r);
            highp float facing=max(0.,-q/max(r,.001));
            highp float returnLight=pow(facing,15.)*exp(-pow(abs(r-.75)*11.,2.));
            highp float glow=pow(max(0.,q),2.)*exp(-pow(abs(r-.62)*4.5,2.));

            // Coefficients in 8-bit RGB. The even powers describe the
            // wall and the odd powers follow the direction of the light.
            highp vec3 delta=vec3(9.,12.,8.)*q+vec3(29.,35.,35.)*q*r;
            delta-=vec3(5.,5.,2.)*u+vec3(16.,17.,18.)*u*u+11.5*edge;
            delta+=v*(vec3(6.,3.,2.)-vec3(21.,23.,25.)*u-vec3(27.,33.,32.)*q);
            delta+=u*(vec3(19.,18.,28.)*rotated.y+vec3(14.,16.,14.)*rotated.x);
            delta+=vec3(47.,41.,40.)*returnLight+vec3(32.,33.,25.)*glow;
            // The return is bounded on its outer side by a soft loss of
            // transmission. Only the grazing edge disperses into blue.
            highp float loss=exp(-pow(abs(r-.75)*8.,2.));
            delta-=loss*(3.6*facing-2.7*max(0.,q));
            delta+=smoothstep(.82,.99,r)*(vec3(3.,1.,6.)-vec3(14.,16.,15.)*q);
            highp float grazing=smoothstep(.835,1.,r);
            delta-=grazing*(vec3(3.,1.,3.)+14.*facing+5.*pow(facing,10.));
            delta+=grazing*(vec3(-5.,-1.,5.)*r+vec3(12.,11.,3.)*pow(max(q,0.),5.));
            delta+=dark*(11.*q+8.*u);
            delta+=16.*u*facing;
            delta-=60.*smoothstep(.93,1.,r)*smoothstep(-.05,.72,-q);
            // Warm incident edge and a cooler, wider return on the sky.
            delta+=dark*u*facing*vec3(16.,-8.,-24.);
            // The narrow reflected strip stays just inside the glass edge.
            highp vec2 axis=vec2(lightAxis.x-lightAxis.y,lightAxis.x+lightAxis.y)*.7071;
            // The incident strip is short and sharp. The opposite return
            // spreads across a wider arc and never reaches the same white.
            highp float cosine=clamp(dot(n,axis)/max(.001,r),-1.,1.);
            highp float key=1.16*exp(-pow(abs(r-.901)*10.2,2.))*pow(abs(cosine),5.45);
            highp float fill=.68*exp(-pow(abs(r-.847)*6.25,2.))*pow(abs(cosine),2.5);
            highp vec3 body=transmission+delta*mix(.56,1.,reflection)/255.;
            highp vec3 incident=vec3(1.,.988,.97);
            highp vec3 reflected=vec3(1.)+dark*vec3(-.119,.053,.041);
            highp float side=mix(exchange,1.-exchange,step(0.,cosine));
            highp vec3 light=mix(incident,reflected,side);
            return clamp(mix(body,light,min(1.,mix(key,fill,side)*reflection)),0.,1.);
        }
        // The rounded nib has a narrow band of dispersion on its inner
        // right wall, and a broader blue return across its lower left.
        // Fit in display RGB, using the same light direction as the tube.
        highp vec3 beadLight(highp vec3 base, highp vec2 n, highp float r) {
            highp float x=n.x, y=n.y;
            highp float top=max(0.,-y), left=max(0.,-x);
            highp float side=x*(1.+.49*y*y);
            highp float wall=smoothstep(.63,1.08,r);
            highp float blue=exp(-pow(abs(r-.67)*4.7,2.))*smoothstep(-.06,.50,y-.4*x)
                             *(1.-smoothstep(-.16,.42,x));
            highp float glint=exp(-pow(abs(r-.673)*9.,2.))*pow(max(0.,-(x+y)*.7071/max(.001,r)),16.);
            highp vec3 c=vec3(194.,206.,209.)+vec3(11.,35.,25.)*x+vec3(42.,26.,40.)*y;
            c+=vec3(22.,22.,18.)*x*y-vec3(21.,28.,28.)*r*r;
            c-=vec3(7.,12.,16.)*top*top+vec3(7.,2.,-10.)*left*left;
            c-=vec3(16.,34.,53.)*smoothstep(.38,.84,-side);
            c-=wall*(vec3(72.,64.,54.)+vec3(-1.,36.,32.)*x+vec3(29.,8.,26.)*y);
            c+=vec3(27.,9.,6.)*exp(-pow(abs(side+.70)*16.,2.))*top;
            c-=vec3(14.,11.,12.)*smoothstep(.84,1.,r);
            c+=vec3(83.,82.,84.)*glint+vec3(-41.,-18.,17.)*blue;
            c+=vec3(6.,6.,-35.)*exp(-pow(abs(side-.678)*20.,2.));
            c+=vec3(20.,-17.,-15.)*exp(-pow(abs(side-.75)*17.,2.));
            return clamp(c/255.+.20*(base-vec3(.67,.70,.70)),0.,1.);
        }
        // The logo is nearly neutral while the display is still dark.
        // Its narrow glint sits just inside a much darker rim. The lower
        // return separates into violet and pale yellow as the scene lights up.
        highp vec3 markLight(highp vec2 p, highp vec2 normal, highp float depth) {
            highp float d=max(0.,depth)/markScale;
            highp float x=normal.x, y=normal.y;
            highp float incidence=dot(normal,vec2(.70710678));
            highp float shade=max(0.,-incidence);
            highp float lit=max(0.,incidence);
            highp float day=smoothstep(.04,.53,brightness);
            highp vec2 uv=(p+origin)/screen;
            highp vec3 ray=texture2D(refracted,uv-normal*(23.*markScale)/screen).rgb;
            highp vec3 diffuse=texture2D(scene,uv).rgb;
            highp vec3 plate=mix(diffuse,ray, .33*(1.-smoothstep(0.,15.,d)));
            highp float luma=dot(plate,vec3(.213,.715,.072));
            plate=mix(vec3(luma),plate,.42+.34*day);
            highp vec3 base=vec3(49.,46.,50.)+brightness*(249.*plate+vec3(-7.,6.,4.));
            base+=1.+vec3(3.,4.,3.)*smoothstep(.22,.40,brightness)
                    -vec3(2.,3.,4.)*exp(-pow(abs(brightness-.23)*11.,2.));
            highp float wall=1.-smoothstep(0.,15.,d);
            highp float rim=exp(-pow(d*.38,2.));
            highp float top=pow(shade,12.);
            highp float stripe=exp(-pow(abs(d-4.78)*.65,2.));
            highp float returnLight=pow(lit,15.)*exp(-pow(abs(d-1.10)*.88,2.));
            highp float bottom=max(0.,y);
            highp float blue=pow(max(0.,dot(normal,vec2(-.52,.854))),2.);
            highp float prism=exp(-pow(abs(d-5.0)*.32,2.));
            highp vec3 c=base;
            c+=wall*(27.*lit-12.*shade)-rim*(14.+17.*shade);
            c+=day*(wall*(-17.-12.*shade-6.*lit)+rim*(-42.+12.*lit));
            highp float lowerLeft=pow(max(0.,dot(normal,vec2(-.84,.543))),3.);
            c-=day*lowerLeft*exp(-pow(abs(d-2.45)*.34,2.))*46.;
            c+=day*top*rim*32.;
            c-=day*pow(max(0.,x),5.)*exp(-pow(abs(d-3.)*.45,2.))*20.;
            c+=day*pow(lit,2.)*exp(-pow(abs(d-7.5)*.30,2.))*17.;
            c+=top*stripe*mix(205.,105.,day);
            c+=returnLight*mix(106.,33.,day);
            c+=rim*mix(16.,-6.,day)*max(0.,-x);
            highp float returnEdge=exp(-pow(abs(d-.72)*1.38,2.));
            c+=(1.-day)*returnEdge*(6.+17.*bottom+14.*abs(x));
            // An oblique glint along the second shoulder and the small
            // inside curve of the bite, independent of the broad return.
            highp float shoulder=pow(max(0.,dot(normal,vec2(-.37,-.929))),36.);
            highp vec2 local=(p-markOrigin)/markScale;
            c+=smoothstep(-2.,14.,local.x)*smoothstep(-63.,-33.,local.y)*shoulder*exp(-pow(abs(d-4.)*.88,2.))*mix(74.,34.,day);
            c+=day*returnEdge*(25.*lit-5.);
            c+=day*pow(lit,5.)*exp(-pow(abs(d-3.0)*.91,2.))*14.;
            highp float reflected=exp(-pow(abs(d-6.1)*.50,2.));
            c+=day*reflected*pow(lit,3.)*vec3(1.,6.,3.);
            // Warm outer lip and cool inner strip along the lit flank.
            c+=day*max(x,0.)*(vec3(5.,1.,-11.)*exp(-pow(abs(d-2.6)*.58,2.))
                +vec3(-7.,2.,3.)*exp(-pow(abs(d-7.4)*.52,2.)));
            c+=day*lowerLeft*vec3(13.,10.,10.)*rim;
            c+=day*wall*vec3(3.,-1.,2.);
            c+=day*exp(-pow(abs(d-6.)*.56,2.))*max(0.,x)*vec3(-5.,-3.,4.);
            c+=day*bottom*bottom*exp(-pow(abs(d-3.6)*.52,2.))*vec3(2.,-2.,5.);
            c+=day*lowerLeft*exp(-pow(abs(d-5.8)*.49,2.))*vec3(11.,-2.,4.);
            c+=day*(prism*blue*vec3(10.,7.,30.)+wall*blue*vec3(7.,8.,12.));
            c+=day*max(0.,x)*prism*vec3(9.,13.,2.);
            return clamp(c/255.,0.,1.);
        }
        highp vec3 lighting(highp vec2 p, Hit hit) {
            highp float radius=hit.radius*magnification;
            highp float rho=clamp(1.+hit.edge/hit.radius,0.,1.);
            highp vec2 normal=hit.offset/max(.0001,length(hit.offset));
            highp float z=sqrt(max(0.,1.-rho*rho));
            highp vec2 n=normal*rho-hit.slope*z;
            rho=min(1.,length(n));
            normal=n/max(.0001,rho);
            highp vec3 mark=vec3(0.);
            if(morph<.32) {
                mark=markLight(p,normal,-hit.edge*magnification);
                if(morph<=0.) return mark;
            }
            highp vec2 uv=(p+origin)/screen;
            highp vec2 bend=n*radius*(2.+1.3*(1.-z))/screen;
            highp vec2 ray=uv-bend*.86;
            highp vec3 glass=vec3(texture2D(scene,ray-bend*.07).r,
                                   texture2D(scene,ray).g,texture2D(scene,ray+bend*.08).b);
            highp vec2 off=vec2(48.,48.)/screen;
            highp vec3 ambient=(texture2D(scene,uv+off).rgb+texture2D(scene,uv-off).rgb+
                              texture2D(scene,uv+vec2(off.x,-off.y)).rgb+texture2D(scene,uv+vec2(-off.x,off.y)).rgb)*.25;
            // The opposite wall refracts a narrower band of the backdrop.
            // Separated rays retain the colour across a contrasting edge.
            highp vec2 inner=uv-bend*.52;
            highp vec3 through=vec3(texture2D(refracted,inner-bend*.09).r,
                                    texture2D(refracted,inner).g,
                                    texture2D(refracted,inner+bend*.09).b);
            highp float transmitted=smoothstep(.12,.95,rho);
            highp float darkScene=1.-smoothstep(.42,.78,dot(ambient,vec3(.213,.715,.072)));
            glass=mix(mix(glass,ambient,.55-.34*darkScene),through,
                      .12+.21*transmitted+.27*darkScene)*brightness;
            highp float luma=dot(glass,vec3(.213,.715,.072));
            glass+=.19*(glass-luma);
            glass+=mix(.255,-.035,smoothstep(.34,.91,luma))*(1.-glass);
            glass+=vec3(.76,.88,1.)*(.018+.046*z)*(1.-glass);
            highp float sky=smoothstep(.025,.17,glass.b-glass.g);
            glass+=sky*vec3(.052,.057,.068)*(1.-.73*darkScene);
            // The return lingers on the two rounded ends as the nib
            // stretches. The straight section settles into glass earlier.
            highp float endLight=smoothstep(.18,.67,abs(n.x-n.y)*.7071);
            highp float bead=(opening ? 1. : 0.)*smoothstep(.0,.32,morph)
                *(1.-smoothstep(.002,mix(.030,.096,endLight),pen));
            highp vec3 lens=vec3(0.);
            if(bead>0.) {
                lens=beadLight(glass,n,rho);
                if(bead>=1.) return lens;
            }
            if(morph>.71) {
                highp vec3 tint=min(glass,vec3(.98));
                highp float y=dot(tint,vec3(.213,.715,.072));
                // The bright plate preserves the backdrop's hue, with
                // much less variation in transmitted luminance.
                highp float cool=smoothstep(.02,.104,ambient.b-ambient.g);
                highp float mint=smoothstep(.008,.102,ambient.g-ambient.r);
                tint+=(1.-darkScene)*(.88*(.891-y)+vec3(-.007,-.011,-.003)
                        +vec3(.023,.016,.017)*mint+vec3(-.017,-.003,.042)*cool
                        -vec3(.19,.08,.20)*max(0.,tint.b-tint.r-.043));
                // Chromatic dispersion is strongest at the grazing angle.
                highp float vertical=n.y*abs(n.y);
                tint+=cool*(1.-darkScene)*(vec3(-.043,0.,.079)*vertical
                      +vec3(-.003,0.,.027)*abs(vertical)*n.y);
                tint+=cool*smoothstep(.82,1.,rho)*max(.0,n.y)*(1.-darkScene)*vec3(-.018,.0,.035);
                // A grazing ray travels farther across the curved wall.
                // Keep its chroma separate from specular luminance.
                highp vec2 farRay=uv+min(radius,19.)*(vec2(-9.35,-5.7)*n+vec2(1.3,4.25)*n.yx)/screen;
                highp vec3 farColor=texture2D(refracted,farRay).rgb;
                highp vec3 shift=farColor-ambient;
                shift-=dot(shift,vec3(.213,.715,.072));
                highp float spill=smoothstep(.54,.955,rho)*smoothstep(-.15,.84,n.x);
                tint+=clamp(shift,vec3(-.14),vec3(.14))*(.68*spill+.04*max(0.,n.x+n.y));
                // The broad internal return also picks up the sky above
                // the stroke, independently of the narrow grazing band.
                highp vec3 above=texture2D(scene,uv+vec2(2.2,-4.8)*min(19.,radius)/screen).rgb;
                highp float chroma=length(ambient-vec3(dot(ambient,vec3(.213,.715,.072))));
                highp float vivid=smoothstep(.12,.29,chroma)*(1.-darkScene);
                highp vec3 skyShift=above-ambient;
                skyShift-=dot(skyShift,vec3(.213,.715,.072));
                tint+=clamp(skyShift,vec3(-.14),vec3(.14))*(.073+.24*vivid)*(1.-darkScene);
                tint+=vivid*(vec3(-.037,.033,.031)*mint+vec3(.001,-.017,.030)*cool);
                highp vec2 lit=mat2(lightAxis.x,-lightAxis.y,lightAxis.y,lightAxis.x)*n;
                // Only the opposed glints revolve. Keep the sky and the
                // broad transmitted light in screen space through the wipe.
                highp float inside=pow(min(1.,abs(dot(lit,vec2(.7071)))/max(.001,rho)),14.);
                tint+=vivid*(vec3(.23,.095,.102)*inside*exp(-pow(abs(rho-.76)*13.,2.))
                      +vec3(-.01,-.05,.146)*smoothstep(.69,1.,rho)*max(.0,n.y));
                highp float daylight=smoothstep(.04,.25,ambient.b-ambient.r)*darkScene;
                tint+=daylight*vec3(.045,.136,.203)*brightness;
                highp vec3 color=mix(tube(tint,n,darkScene),lens,bead);
                // In the 25 fps intro the broad blue return fades by frame 43.
                // A thin spectrum on the right wall lasts through the h (55).
                // Keep it independent of the bead's shading and the later wipes.
                if(opening && pen<.315) {
                    highp float residual=smoothstep(.004,.036,pen)*(1.-smoothstep(.140,.315,pen));
                    highp float wall=exp(-pow(abs(hit.edge*magnification+2.6)*.40,2.));
                    highp float recent=smoothstep(colorTrail,colorTrail+.030,hit.time/pathLength);
                    highp float yellow=max(0.,normal.x)*mix(.44,1.,recent);
                    highp float violet=max(0.,normal.y)*smoothstep(.15,.83,-normal.x)
                        *(1.-smoothstep(.047,.088+.063*recent,pen));
                    color+=residual*wall*(vec3(.058,.016,-.102)*yellow
                          +vec3(-.069,-.038,.14)*violet);
                }
                return color;
            }
            return mix(mark,lens,bead);
        }
        highp vec4 strokeAt(highp vec2 p, bool entering, highp float widthScale, highp float aa) {
            highp float scale=magnification/aa;
            Hit a,b;
            if(morph<1.) {
                highp vec2 local=(p-mix(markOrigin,penOrigin,morph))/markScale;
                highp float d=markScale*(logoField(local)-.35*(1.-smoothstep(0.,.22,morph)));
                highp vec2 ex=vec2(4.5,0.);
                highp vec2 g=vec2(logoField(local+ex)-logoField(local-ex),logoField(local+ex.yx)-logoField(local-ex.yx));
                // Steer the inner wall towards the spherical normal as
                // the distance field flattens near the middle of the logo.
                g=mix(g,local*(10./max(length(local),1.)),smoothstep(.45,.94,morph));
                highp float radius=mix(23.*markScale/magnification,nibRadius,smoothstep(.04,.71,morph));
                a=Hit(g,radius,0.,0.,d/magnification,0.,vec2(0.));
                b=emptyHit();
            } else if(entering) {
                project(incoming,p,widthScale,nextPathLength,a,b);
            } else {
                highp float c=cos(nibAngle), s=sin(nibAngle);
                highp mat2 rotation=mat2(c,s,-s,c);
                project(outgoing,((p-penOrigin)*rotation)/magnification+nib,widthScale,pathLength,a,b);
                a.offset=rotation*a.offset;
                a.slope=rotation*a.slope;
                b.offset=rotation*b.offset;
                b.slope=rotation*b.slope;
            }
            // The outer wall catches light a fraction of a pixel beyond
            // the cylinder. Keep this coverage separate from its normals.
            highp float lip=mix(.235,.64,smoothstep(.0,.08,pen))*smoothstep(.71,1.,morph)/magnification;
            highp float coverage=1.-smoothstep(-.9,.9,(a.edge-lip)*scale);
            if(coverage<=0.) return vec4(0.);
            highp vec3 glass=lighting(p,a);
            if(b.edge<aa/magnification) {
                // The two sweeps share a shallow volume. Compare the heights
                // of their curved surfaces, with a small lift for the upper
                // pass. Neither tube is a flat, opaque strip at the joint.
                highp float dz=b.depth-a.depth;
                highp float r=min(a.radius,b.radius);
                highp float za=sqrt(max(0.,-a.edge*(2.*a.radius+a.edge)));
                highp float zb=sqrt(max(0.,-b.edge*(2.*b.radius+b.edge)));
                highp float lift=clamp(.53*dz/r,-.5,.5);
                highp float joint=(zb-za)/r+lift;
                highp float separation=smoothstep(.04,.32,abs(lift));
                highp float visible=mix(smoothstep(-3.,3.,(a.edge-b.edge)*scale),
                    smoothstep(-.32,.32,joint),separation);
                // Only grazing rays through the upper stroke pick up the
                // lower wall. Its colour comes from the same surface shading,
                // so the central lens stays clear of a drawn contact line.
                highp float rho=lift<0. ? 1.+a.edge/a.radius : 1.+b.edge/b.radius;
                highp float through=.44*smoothstep(.32,.96,rho)*separation;
                highp float front=1.-smoothstep(-1.,1.,b.edge*scale);
                highp float weight=mix(visible,step(lift,0.),through)*front;
                if(weight>0.) glass=mix(glass,lighting(p,b),weight);
            }
            return vec4(glass,1.)*coverage;
        }
        // A slice of either word swells before disappearing or settling.
        // d is its distance from the moving seam in 1080p design pixels.
        highp vec4 wipeStroke(highp vec2 p, bool entering, highp float d, highp float aa) {
            if(d<=-24.) return vec4(0.);
            highp float x=max(0.,d);
            highp float bulge=1.-smoothstep(215.,408.,x);
            highp float widthScale=1.+.22*bulge-.99*exp(-x/50.);
            highp float opacity=.30*smoothstep(-24.,42.,d)
                +.49*(1.-exp(-x/143.))+.21*smoothstep(128.,408.,x);
            opacity=mix(opacity,1.,smoothstep(335.,entering ? 540. : 415.,x));
            return strokeAt(p,entering,widthScale,aa)*opacity;
        }
        void main() {
            highp vec2 p=(qt_TexCoord0-.5)*extent;
            highp float aa=clamp(length(fwidth(p))*.76,.45,1.45);
            // 58 pixels per source frame at 30 Hz, with 36 frames per turn.
            highp float delta=p.x-(sweep-.5)*2088.;
            highp vec4 oldInk=wipeStroke(p,false,delta,aa);
            highp vec4 newInk=wipeStroke(p,true,-delta,aa);
            gl_FragColor=(newInk+oldInk*(1.-newInk.a))*qt_Opacity;
        }"
}
