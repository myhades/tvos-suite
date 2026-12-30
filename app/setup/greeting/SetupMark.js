.pragma library

var restartBlackMs = 2000;
function whiteMinimumMs() {
    return 3000 + Math.floor(Math.random() * 2001);
}

// Shared by the first white frame and the glass silhouette, in 1080p units.
var centerX = 960;
var centerY = 484;
var scale = .74;
var fieldWidth = 295;
var fieldHeight = 317;
var padding = 32;
// In the 413 px source the visible bounds are [28, 393), 4 px right of center.
var textureX = centerX - 4 * fieldWidth * scale / (413 + 2 * padding);

// A replacement card already shows the mark. The maintenance worker owns
// both minimum durations and releases the floating window before replying.
function releaseCover(probe, timer) {
    timer.interval = 10000;
    timer.start();
    var request = new XMLHttpRequest();
    request.onreadystatechange = function() {
        if (request.readyState === XMLHttpRequest.DONE && timer.running) {
            timer.interval = 1;
            timer.restart();
        }
    };
    request.open("GET", "http://127.0.0.1:47992/mark/" + probe);
    request.send();
}
