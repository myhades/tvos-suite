.pragma library
.import "../design/motion/Curves.js" as Curves

// Tracked width in the 24 fps tvOS 27.2 footage. The centre follows the same
// progress as the width. Times are milliseconds from the last stationary frame.
// https://youtu.be/GdrhL2fHya0?t=403 (Home), 411 and 415 (grid), 423 (PiP).
var expand = Curves.fromPoints([[0,0],[42,.055],[125,.415],[208,.706],[333,.920],[500,.987],[542,.991],[667,.998],[792,1]]);
var contract = Curves.fromPoints([[0,0],[42,.112],[125,.511],[208,.784],[333,.952],[458,.990],[625,1]]);
var enlargeGrid = Curves.fromPoints([[0,0],[42,.034],[125,.385],[208,.686],[333,.898],[500,.983],[542,.991],[667,.997],[833,1]]);
// Seven-camera grid, sampled at 29.97 fps. Keep the primary flight independent.
var peerBlur = Curves.fromPoints([[0,0],[33,.35],[67,.83],[100,.96],[133,1]]);
var pin = Curves.fromPoints([[0,0],[42,.227],[125,.697],[208,.904],[333,.983],[375,.992],[458,.998],[542,1]]);

// New Apple TV 4K After 2 Weeks, 15:33. LIVE badge contrast at 23.976 fps,
// measured from the last still frame. Both top labels follow the same envelope.
var badgeExit = Curves.fromPoints([[0,0],[42,.15],[83,.64],[125,1]]);
var badgeEntry = Curves.fromPoints([[0,0],[42,.40],[83,.89],[125,1]]);
var badgeReturn = 810;
function badgeVisibility(ms, initial) {
    if (ms < badgeExit.duration) return initial * (1 - Curves.progressAt(badgeExit, ms / badgeExit.duration));
    return Curves.progressAt(badgeEntry, (ms - badgeReturn) / badgeEntry.duration);
}

// B1-B4-B5_Camera, 29.97 fps, last stationary frame at 14.15 s.
var shrinkGrid = Curves.fromPoints([[0,0],[33,.07],[67,.16],[100,.45],[133,.65],[167,.78],[200,.86],[267,.95],[367,.989],[533,1]]);
function gridRect(w,h,index,columns,focus) {
    var pitch = columns === 3 ? .296 : .46;
    var size = (columns === 3 ? .265 : .432) * (1 + .035 * focus);
    var cx = .5 + (index % columns - (columns-1)/2) * pitch;
    var cy = .5 + (Math.floor(index / columns) - (columns-1)/2) * (columns === 3 ? .303 : .47);
    return Qt.rect(w*(cx-size/2), h*(cy-size/2), w*size, h*size);
}

// B1-B4-B5_Camera, 29.97 fps. Top of the focused card in the 1080p frame.
// Use the last stationary frame as t=0. The spring peaks at y=791, rests at 805.
function rowPath(samples, start, end) {
    return Curves.fromPoints(samples.map(function(s) {
        return [s[0], (s[1]-start)/(end-start)];
    }));
}
var accessoriesUp = rowPath([[0,1085],[33,1062],[67,1007],[100,949],[133,879],
    [167,860],[200,830],[234,803],[267,798],[300,792],[334,791],[367,791],
    [400,794],[434,795],[467,799],[501,801],[534,802],[567,804],[634,805]],1085,805);
var accessoriesDown = rowPath([[0,805],[33,817],[67,835],[100,885],[133,913],
    [167,994],[200,1038],[234,1056],[267,1085]],805,1085);

// Bottom right, top right, top left, bottom left.
function pinRect(w, h, corner) {
    var left = corner >= 2;
    var top = corner === 1 || corner === 2;
    return Qt.rect(w*(left ? .043 : .661),h*(top ? .055 : .649),w*.296,h*.296);
}

function mix(a, b, p) { return a+(b-a)*p; }


// 24 fps, frames 513–525 and 537–549. Normalized travel on either axis.
var cornerMove = Curves.fromPoints([[0,0],[42,.166],[83,.493],[125,.66],[167,.83],
    [208,.895],[250,.95],[292,.971],[333,.985],[417,.997],[500,1]]);
