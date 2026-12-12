.pragma library
.import "../design/motion/Curves.js" as Curves

// Tracked width in the 24 fps tvOS 27.2 footage. The centre follows the same
// progress as the width. Times are milliseconds from the last stationary frame.
// https://youtu.be/GdrhL2fHya0?t=403 (Home), 411 and 415 (grid), 423 (PiP).
var expand = Curves.fromPoints([[0,0],[42,.055],[125,.415],[208,.706],[333,.920],[500,.987],[542,.991],[667,.998],[792,1]]);
var contract = Curves.fromPoints([[0,0],[42,.112],[125,.511],[208,.784],[333,.952],[458,.990],[625,1]]);
var enlargeGrid = Curves.fromPoints([[0,0],[42,.034],[125,.385],[208,.686],[333,.898],[500,.983],[542,.991],[667,.997],[833,1]]);
var pin = Curves.fromPoints([[0,0],[42,.227],[125,.697],[208,.904],[333,.983],[375,.992],[458,.998],[542,1]]);

// Bottom right, top right, top left, bottom left.
function pinRect(w, h, corner) {
    var left = corner >= 2;
    var top = corner === 1 || corner === 2;
    return Qt.rect(w*(left ? .043 : .661),h*(top ? .055 : .649),w*.296,h*.296);
}

function mix(a, b, p) { return a+(b-a)*p; }

