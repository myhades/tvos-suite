function containsHan(text) { return /[\u3400-\u9fff\uf900-\ufaff]/.test(text); }

var bodyColor = "#adffffff";
var bodySize = 22;
function bodyWeight(text) { return containsHan(text) ? Font.Medium : Font.Normal; }
function bodySpacing(text) { return containsHan(text) ? .15 : .8; }
