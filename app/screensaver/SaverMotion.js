.pragma library
.import "../design/motion/Curves.js" as Curves

// tvOS 27.3 RC, 24 fps. Match the wallpaper and Dock independently so
// the Dock never inherits the wallpaper's scale.
var wallShrink = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208], [0, .247, .421, .595, .747, 1])
var wallHide = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208], [0, .39, .62, .80, .91, 1])
var drawerDrop = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208], [0, .18, .37, .58, .80, 1])
var saverSettle = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208, 292, 375, 500], [0, .08, .22, .40, .55, .67, .84, .95, 1])

var wallGrow = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208, 250, 292, 333, 375, 417, 458, 500, 542, 625],
    [0, .209, .47, .578, .67, .739, .8, .883, .917, .935, .965, .97, .978, .987, 1])
var wallReveal = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208], [0, .10, .43, .62, .82, 1])
var drawerRise = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208, 250, 292, 333, 375, 417, 458, 500, 542, 583, 625],
    [0, .22, .44, .61, .69, .76, .815, .892, .92, .94, .965, .972, .98, .986, .993, 1])
var saverDepart = Curves.timingForSamples(
    [0, 42, 83, 125, 167, 208], [0, .1, .26, .48, .81, 1])
