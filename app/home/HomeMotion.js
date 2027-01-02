.pragma library
.import "../design/motion/Curves.js" as Curves

// App menus, tvOS 27.2. Progress is measured from the first painted row
// to its resting width. Move to traverses the same profile in about 270 ms.
var menuIn = Curves.timingForSamples(
    [0, 17, 34, 51, 69, 86, 102, 117, 151, 190, 231, 318, 380],
    [0, .17, .34, .49, .61, .716, .795, .864, .950, .992, 1.013, 1.005, 1])
var menuOut = Curves.timingForSamples(
    [0, 18, 35, 50, 65, 81, 107, 142, 192],
    [0, .028, .107, .22, .36, .50, .71, .91, 1])

// Targeted transitions at 59.94 Hz: track the page edge separately from the
// blue Prime Video artwork. The page becomes visible outside the icon first.
var openCard = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 133, 167, 200, 233, 267, 333, 400, 483, 600, 660],
    [0, .064, .18, .253, .334, .405, .473, .594, .693, .770, .830, .878, .924, .962, .986, .998, 1])
var closeCard = Curves.timingForSamples(
    [0, 17, 50, 83, 117, 167, 217, 267, 317, 400, 500, 660],
    [0, .045, .23, .45, .59, .745, .853, .916, .961, .986, .998, 1])

// Netflix and Prime at 59.94 Hz: the exposed Home stays at normal scale.
// The dock and shelf lose detail together, ahead of the travelling card.
var launchBackdrop = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 117, 150],
    [0, .08, .43, .69, .84, .93, .98, 1])
var returnBackdrop = Curves.timingForSamples(
    [0, 50, 83, 117, 150, 183, 217, 250, 300, 350],
    [0, .015, .06, .15, .31, .48, .68, .85, .97, 1])

// The status capsule remains sharp and draws between Home and the app card.
// Its right edge is pinned while it contracts, following its own timing.
var launchStatusInk = Curves.timingForSamples(
    [0, 33, 50, 67, 83, 100, 117, 150, 183, 217, 233],
    [0, 0, .03, .215, .417, .577, .688, .84, .945, .991, 1])
var launchStatusScale = Curves.timingForSamples(
    [0, 33, 50, 67, 83, 100, 117, 150, 183, 233],
    [0, 0, .10, .275, .425, .575, .675, .825, .925, 1])
var returnStatusInk = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 133, 150, 183],
    [0, .39, .53, .67, .735, .81, .885, .922, .943, .987, 1])
var returnStatusScale = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 150, 183, 217],
    [0, .425, .575, .675, .775, .825, .875, .90, .925, .95, 1])

// Anchor the artwork dissolve to card size in both directions. The app
// surface takes over early, while the outer card continues its own motion.
function targetedIconOpacity(travel) {
    var remaining = 1 - blend(0, .60, travel);
    return remaining * remaining;
}

// tvOS 27.2 Simulator: Settings returning to a Home page without its icon.
// The outgoing panel edge, its contrast and the incoming YouTube mark were
// tracked separately against the original presentation timestamps.
var untargetedPage = Curves.timingForSamples(
    [0, 29, 52, 89, 119, 152, 185, 219, 240],
    [0, .05, .12, .30, .41, .55, .69, .83, 1])
var untargetedFade = Curves.timingForSamples(
    [0, 29, 52, 69, 89, 119, 152, 185, 219, 240],
    [0, .14, .24, .39, .56, .70, .85, .96, .985, 1])
var untargetedHome = Curves.timingForSamples(
    [0,33,67,117,200,283,367,450,533,617,700,783,867,950,1050],
    [0,.098,.171,.334,.572,.735,.851,.926,.956,.981,.989,.997,.9991,.9996,1])

function returnScale(ms, start) {
    return 1 + (start === undefined ? .30 : start - 1) * (1 - sample(untargetedHome, ms));
}

// Untargeted entry, Home to Settings at 60 Hz. The Home logo grows while
// the background clears. The incoming page keeps moving after its ink settles.
var entryHomeZoom = Curves.timingForSamples(
    [0,33,67,100,133,167,233], [0,.05,.175,.35,.50,.675,1])
var entryHomeDim = Curves.timingForSamples(
    [0,33,67,100,133,167,200,233,300], [0,.06,.265,.495,.65,.75,.84,.88,1])
var entryPageInk = Curves.timingForSamples(
    [0,100,133,167,200,233,283,333], [0,.016,.07,.233,.56,.795,.964,1])
var entryPageZoom = Curves.timingForSamples(
    [0,100,133,167,200,233,283,333,400,467,533,600,667,733,800,867,933,1000,1050],
    [0,.30,.445,.535,.625,.6814,.7586,.8257,.8899,.9310,.9572,.9760,.9854,.9915,.9941,.9960,.9979,.9991,1])

// Native 27.2 screen-saver return. Centre of expansion is the screen centre.
// Wall brightness, wall geometry and drawer movement reach rest separately.
var wall = Curves.timingForSamples(
    [0, 53, 103, 165, 212, 295, 405, 812],
    [0, .1224, .3392, .5700, .6840, .8312, .9240, 1])
var light = Curves.timingForSamples(
    [0, 53, 103, 132, 165, 212, 253, 295], [0, .048, .202, .329, .557, .805, .944, 1])
var drawer = Curves.timingForSamples(
    [0, 63, 103, 165, 212, 295, 405, 812],
    [0, .265, .427, .618, .721, .853, .927, 1])
var drawerLight = Curves.timingForSamples(
    [0, 53, 80, 113, 165, 212, 253], [0, .22, .35, .53, .81, .94, 1])

// tvOS 27.2, sampled from the top edge of the full-screen card at 1080p.
// Entry and selection have different acceleration and settling times.
var tasksIn = Curves.timingForSamples(
    [0, 17, 50, 67, 83, 100, 117, 133, 150, 167, 183, 217, 250, 283, 317, 367, 450],
    [0, .044, .133, .252, .363, .467, .556, .637, .711, .763, .815, .867, .919, .948, .97, .985, 1])
// tvOS 27.2 simulator, 60 Hz. The leading edge accelerates by ~14.6 px
// per frame (10.9 px across Home), then closes a tenth of the gap per frame.
// Retarget the moving stack without restarting its acceleration.
function taskVelocity(position, target, velocity) {
    var acceleration = position < 1 || target === 0 ? .0073 : 1/96;
    var desired = (target-position)*.1;
    return Math.max(velocity-acceleration, Math.min(velocity+acceleration, desired));
}
// TV button: recenter the deck first, even across several cards.
var tasksReturn = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 133, 150, 167, 183, 200, 217, 233, 250, 267, 283, 300],
    [0, .004, .021, .052, .098, .156, .224, .296, .376, .46, .547, .633, .717, .792, .86, .916, .959, .987, 1])
// tvOS 27.2, two Up presses. Normalized vertical travel and neighbour
// displacement sampled separately. The card clears the screen at ~170 ms.
var tasksLift = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 133, 150, 167, 183],
    [0, .036, .135, .264, .404, .531, .645, .745, .83, .90, .96, 1])
var tasksFill = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 133, 150, 167, 183, 200, 233, 267, 300, 367, 450, 520],
    [0, .032, .115, .224, .342, .448, .545, .629, .701, .761, .81, .852, .883, .928, .957, .975, .992, .999, 1])
var tasksOut = Curves.timingForSamples(
    [0, 17, 33, 50, 67, 83, 100, 117, 133, 150, 167, 183, 200, 217, 233, 250, 283, 317, 367, 450],
    [0, .044, .133, .237, .356, .459, .548, .637, .704, .763, .815, .852, .881, .911, .926, .948, .969, .982, .993, 1])

function sample(curve, ms) { return Curves.progressAt(curve, ms / curve.duration); }
function blend(low, high, x) {
    var u = Math.max(0, Math.min(1, (x-low)/(high-low)));
    return u*u*(3-2*u);
}
