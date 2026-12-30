.pragma library
.import "../design/motion/Curves.js" as Curves

// Elapsed milliseconds and normalized progress from the 1080p tvOS 27.2 recordings.
// Keep wall time when the preview is being recorded or the TV misses a render frame.
var shadeIn = [[0,0],[15,.10],[43,.28],[58,.43],[72,.57],[98,.75],[115,.82],[165,.94],[245,.98],[315,1]];
var grow = [[0,0],[45,.13],[75,.36],[100,.58],[132,.76],[160,.87],[195,.94],[240,.97],[385,1]];
var shadeOut = [[0,0],[15,.09],[28,.245],[41,.40],[58,.56],[75,.67],[90,.76],[104,.83],[145,.94],[205,1]];
var shrink = [[0,0],[15,.07],[28,.22],[50,.52],[80,.78],[110,.90],[170,1]];
var tabTravel = [[0,0],[60,.17],[100,.44],[135,.68],[175,.83],[250,.94],[410,1]];
var tabIn = [[0,0],[62,0],[94,.25],[115,.56],[148,.83],[180,.96],[225,1]];
var tabOut = [[0,0],[52,0],[82,.18],[110,.55],[140,.87],[160,1]];
// The countdown card retains its own travel.
var detailTravel = [[0,0],[17,.01],[33,.09],[50,.20],[67,.33],[100,.55],[133,.80],[167,.88],[200,.95],[250,1],[300,1.015],[370,1]];
var detailReturn = [[0,0],[23,.035],[57,.19],[90,.38],[140,.64],[173,.75],[223,.88],[290,.97],[357,1]];
// Track the pill center through the last three pixels of overshoot. Round
// the peak and let velocity reach zero before handing off to the real row.
var listTravel = Curves.fromPoints([[0,0],[27,.089],[60,.341],[100,.565],[142,.821],[173,.916],
                                    [207,.971],[238,.998],[300,1.013],[345,1.009],[400,1]]);
var listReturn = Curves.fromPoints([[0,0],[20,.039],[55,.192],[87,.386],[118,.56],[147,.691],
                                    [198,.845],[248,.928],[288,.968],[340,.993],[370,1]]);
function listProgress(entering, ms) {
    var curve=entering ? listTravel : listReturn;
    return Curves.progressAt(curve,ms/curve.duration);
}
// Timer recording, 27.2. Elapsed ms, opacity and scale of each group behind
// the moving button. The grid and list cross at different times on return.
var gridOut = [[0,1,1],[10,.99,.99],[27,.83,.963],[45,.62,.924],[60,.37,.877],[79,.16,.829],[100,.06,.777],[117,0,.74]];
var listIn = [[0,0,.7],[90,0,.85],[100,.04,.872],[117,.15,.904],[123,.35,.921],[128,.49,.928],[142,.71,.945],
              [157,1,.962],[173,1,.973],[190,1,.983],[222,1,.995],[238,1,1],[278,1,1.004],[310,1,1.005],[360,1,1.002],[400,1,1]];
var listOut = [[0,1,1],[10,.95,.995],[20,.83,.990],[35,.61,.971],[55,.26,.943],[70,.06,.914],[83,0,.89]];
var gridIn = [[0,0,.5],[40,0,.56],[70,.14,.667],[103,.40,.765],[131,.71,.835],[166,.95,.896],
              [181,1,.921],[215,1,.956],[248,1,.977],[288,1,.992],[340,1,1]];

// Ink contrast against the white pill by vertical travel. On return
// the selected duration clears immediately, then the original label fades in.
var listSwap = .43;
function listInk(p, entering) {
    if (!entering) return Math.max(0, 1-p/.73);
    return Math.min(1, p<listSwap ? 1-p/listSwap : (p-listSwap)/.34);
}

// The three information cards expand from their round button. The expanded
// artwork becomes legible later than the changing silhouette.
var infoTravel = [[0,0],[50,.11],[100,.38],[150,.62],[200,.79],[250,.90],[300,.96],[350,.99],[400,1]];
var infoReturn = [[0,0],[50,.12],[100,.39],[150,.62],[200,.80],[250,.91],[300,.97],[370,1]];
var infoInkIn = [[0,0],[120,0],[150,.08],[200,.48],[250,.85],[300,.98],[360,1]];
var infoInkOut = [[0,0],[35,.12],[60,.48],[95,.90],[125,1]];
var sourceInkOut = [[0,0],[35,.15],[70,.65],[110,1]];
var sourceInkIn = [[0,0],[45,0],[85,.55],[130,.94],[170,1]];
// Badge fill follows the second crescent, measured separately from the glyph.
var moonBadge = [[0,0],[.10,.10],[.28,.37],[.50,.65],[.73,.89],[.90,.98],[1,1]];

function at(samples, ms, column) {
    var k=column || 1;
    if (ms <= 0) return samples[0][k];
    for (var i=1; i<samples.length; ++i) {
        var a=samples[i-1], b=samples[i];
        if (ms <= b[0]) return a[k]+(b[k]-a[k])*(ms-a[0])/(b[0]-a[0]);
    }
    return samples[samples.length-1][k];
}
