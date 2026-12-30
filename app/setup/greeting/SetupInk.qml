import QtQuick 2.9
import "../../design/motion/Curves.js" as Curves

Item {
    property Item welcome
    ShaderEffectSource {
        id: mountains
        sourceItem:welcome.visible ? welcome.backdrop : null
        sourceRect:Qt.rect(0,0,1920,1080)
        textureSize:Qt.size(1920,1080)
        visible:false; smooth:true; live:true; mipmap:true
    }
    // Filter the backdrop before refraction. Mip selection on a bent ray
    // would otherwise jump to the coarsest level where two passes cross.
    ShaderEffect {
        id: downsample
        width:1920; height:1080; visible:false
        property variant source:mountains
    }
    ShaderEffectSource {
        id: filtered
        textureSize:Qt.size(48,27)
        visible:false; smooth:true; sourceItem:downsample
    }
    ShaderEffectSource {
        id: detail
        textureSize:Qt.size(160,90)
        visible:false; smooth:true; sourceItem:downsample
    }
    Image { id: mark; source:"../assets/greetings/mark.png"; visible:false; smooth:true }
    Image { id: front; source:"../assets/greetings/"+welcome.current+".png"; visible:false; smooth:false }
    Image { id: back; source:"../assets/greetings/"+welcome.following+".png"; visible:false; smooth:false }
    GreetingGlass {
        id: glass
        // The magnified first stroke can reach beyond the resting word's
        // bounds. Expand the draw area without shifting the pen's origin.
        readonly property bool enlarged: !welcome.openingH && pen > 0 && magnification > 1
        width: enlarged ? 1920 : 1200
        height: enlarged ? 1168 : 752
        x: 960-width/2; y: 496-height/2
        scene:filtered; refracted:detail; logo:mark; outgoing:front; incoming:back
        brightness:welcome.light
        opacity:welcome.closing ? welcome.fade(530,585,welcome.closingTime) : welcome.writingFade*welcome.fade(80,120,welcome.intro)
        opening:!welcome.closing
        morph:welcome.closing ? 1 : welcome.sample(welcome.morphCurve)
        pen:welcome.penProgress
        colorTrail:welcome.writingAt(welcome.intro-244)
        // Peak and settled path positions, then peak gain and reduction at the cap.
        // Keep the crest just behind the tip, independent of the spectral trail.
        trail: {
            var gain=welcome.fade(.001,.018,pen)
            return Qt.vector4d(welcome.writingAt(welcome.intro-24),
                               welcome.writingAt(welcome.intro-132),.08*gain,.03*gain)
        }
        pathLength:welcome.word.length
        nextPathLength:welcome.nextWord.length
        nib:Qt.point(welcome.word.start[0],welcome.word.start[1])
        nibRadius:welcome.word.radius
        nibAngle:welcome.openingH ? -.032*welcome.fade(.01,.03,welcome.hProgress)*(1-welcome.fade(.056,.085,welcome.hProgress)) : 0
        penOrigin:welcome.penOrigin(origin)
        magnification:welcome.zoom
        sweep:welcome.sweep
        lightAngle:-Curves.progressAt(welcome.lightTurn,welcome.sweep)*Math.PI
    }
}
