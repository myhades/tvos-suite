.pragma library
.import "../design/motion/Curves.js" as Curves

// The original Dock mark entry. Every shelf surface uses these same timings.
var travel = 170;
var slideMs = 990;
var fadeMs = 235;
var fadeCurve = [0.333, 0, 0.667, 0.86, 1, 1];

// Drawer travel measured at a fixed icon. Use elapsed time for both directions.
var drawer = { duration: 1160, curve: [0.0158, 0.01264, 0.03161, 0.05595, 0.04741, 0.102,
        0.07385, 0.17903, 0.10029, 0.40573, 0.12672, 0.5,
        0.15718, 0.60862, 0.18764, 0.69878, 0.2181, 0.75,
        0.26063, 0.82152, 0.30316, 0.87916, 0.34569, 0.9,
        0.45489, 0.9535, 0.56408, 0.98399, 0.67328, 0.99,
        0.78218, 0.996, 0.89109, 1.0, 1.0, 1.0] };

function drawerShadeAt(travel) {
    var t = Math.min(1, Math.max(0, travel));
    return (1 - Math.exp(-3 * t)) / (1 - Math.exp(-3));
}

// The first movement leaves fine detail visible. Reach about 90% of the final
// radius at three quarters of the travel, with a continuous tail in both directions.
var drawerRadius = Curves.timingForSamples([0, 0.10, 0.20, 0.36, 0.50, 0.75, 0.90, 1],
                                   [0, 0.005, 0.11, 0.29, 0.48, 0.90, 0.974, 1]);
function drawerFrostAt(travel) {
    return Curves.progressAt(drawerRadius, travel);
}

// Within one carousel the boundary crosses the screen while each picture travels about one fifth of it.
var pageTravel = 0.196;
function pageEdge(direction, progress) {
    return direction > 0 ? 1 - progress : progress;
}
var fractions = [0, 0.01, 0.10, 0.25, 0.50, 0.75, 0.90, 0.95, 0.99, 1];

function pageTiming(times) {
    return Curves.timingForSamples(times, fractions);
}
// Position of a stationary poster in the 1080p simulator recording during a one-slot scroll.
var portraitWall = Curves.timingForSamples([0, 20, 50, 100, 180, 300, 460, 600, 750, 940],
                                   [0, .03, .135, .33, .60, .81, .925, .969, .989, 1]);
var manualPage = pageTiming([0, 36, 104, 164, 237, 346, 492, 601, 850, 1180]);
// Finish the last strip before reusing its image layer for another manual turn.
var manualPageTail = { duration: 85, curve: [1/3, 0.20, 2/3, 1, 1, 1] };
var automaticPage = pageTiming([0, 60, 176, 276, 414, 602, 778, 900, 1157, 1370]);
var wrapPage = pageTiming([0, 18, 54, 96, 167, 286, 405, 491, 684, 940]);
// In a longer rewind the last poster leaves at full width. The second poster
// crosses briefly before the first one settles with the usual parallax.
var bridgePage = pageTiming([0, 5, 17, 30, 67, 99, 122, 132, 151, 161]);
var landingPage = pageTiming([0, 6, 23, 47, 69, 165, 278, 360, 545, 910]);
