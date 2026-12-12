.pragma library

// Elapsed milliseconds and normalized progress from the 1080p tvOS 27.2 recordings.
// Keep wall time when the preview is being recorded or the TV misses a render frame.
var shadeIn = [[0,0],[15,.10],[43,.28],[58,.43],[72,.57],[98,.75],[115,.82],[165,.94],[245,.98],[315,1]];
var grow = [[0,0],[45,.13],[75,.36],[100,.58],[132,.76],[160,.87],[195,.94],[240,.97],[385,1]];
var shadeOut = [[0,0],[15,.09],[28,.245],[41,.40],[58,.56],[75,.67],[90,.76],[104,.83],[145,.94],[205,1]];
var shrink = [[0,0],[15,.07],[28,.22],[50,.52],[80,.78],[110,.90],[170,1]];
var tabTravel = [[0,0],[60,.17],[100,.44],[135,.68],[175,.83],[250,.94],[410,1]];
var tabIn = [[0,0],[62,0],[94,.25],[115,.56],[148,.83],[180,.96],[225,1]];
var tabOut = [[0,0],[52,0],[82,.18],[110,.55],[140,.87],[160,1]];
// The timer's leading edge, from a 1920×1080 27.2 simulator capture.
var detailTravel = [[0,0],[17,.01],[33,.09],[50,.20],[67,.33],[100,.55],[133,.80],[167,.88],[200,.95],[250,1],[300,1.015],[370,1]];
var detailReturn = [[0,0],[23,.035],[57,.19],[90,.38],[140,.64],[173,.75],[223,.88],[290,.97],[357,1]];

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

function at(samples, ms) {
    if (ms <= 0) return 0;
    for (var i=1; i<samples.length; ++i) {
        var a=samples[i-1], b=samples[i];
        if (ms <= b[0]) return a[1]+(b[1]-a[1])*(ms-a[0])/(b[0]-a[0]);
    }
    return 1;
}
