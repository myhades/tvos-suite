.pragma library
.import "../design/motion/Curves.js" as Curves

// Elapsed milliseconds and normalized travel, measured from stationary app edges.
var opening = Curves.fromPoints([[0,0],[25,.03],[43,.10],[77,.25],[132,.50],[196,.75],[256,.90],[347,.97],[425,1]]);
var closing = Curves.fromPoints([[0,0],[25,.03],[56,.10],[98,.25],[148,.50],[206,.75],[267,.90],[321,.97],[420,1]]);
var titleGain = Curves.fromPoints([[0,0],[8,.03],[12,.10],[19,.25],[31,.5],[45,.75],[68,.9],[89,.97],[133,1]]);
var titleLoss = Curves.fromPoints([[0,0],[18,.03],[57,.10],[104,.25],[173,.5],[265,.75],[348,.9],[415,.97],[475,1]]);
var paging = Curves.fromPoints([[0,0],[45,.025],[80,.08],[124,.21],[177,.39],[210,.51],[260,.65],
              [343,.80],[433,.895],[575,.973],[690,.993],[780,1]]);
