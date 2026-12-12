.pragma library

// Coordinates in the 1920 x 1080 scene. The live field includes the
// 32 px margin used for refraction. Its capture layout matches the native probe.
var field = Qt.rect(1248, 0, 672, 864);
var capture = Qt.size(448, 576);

function rows(columns) { return columns * field.height / field.width; }
function grid(columns) { return Qt.size(columns, rows(columns)); }

var columns = 168;
var interval = 28;
