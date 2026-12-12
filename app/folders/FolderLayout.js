.pragma library

// Coordinates in a resting 250 by 150 home tile. The open grid interpolates from these same centres.
var tileWidth = 250, tileHeight = 150;
var miniWidth = 57, miniHeight = 34;
var columnPitch = 70, rowPitch = 44;
var insetX = (tileWidth - 2 * columnPitch - miniWidth) / 2;
var insetY = (tileHeight - 2 * rowPitch - miniHeight) / 2;

function between(start, end, amount) { return start + (end - start) * amount; }
