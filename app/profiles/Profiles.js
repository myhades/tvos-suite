.pragma library

var images = ["","robot","alien","ghost","sunglasses","heart.eyes",
              "grin","laugh","wink","star","party","cowboy",
              "dog","cat","rabbit","tiger","panda","monkey",
              "unicorn","dragon","mouse","horse","chicken","pig",
              "fox","bear","koala","lion","frog","owl",
              "penguin","bee","butterfly","turtle","whale","dolphin"];
var animalsStart=12;
function photoName(id) {
    return typeof id==="string" && /^photo:[^/\\:\x00-\x1f]+\.(png|jpe?g|webp)$/i.test(id) ? id.slice(6) : "";
}
var colors = ["#8897ad","#78b8af","#725fc6","#69748c","#d48924","#c85389",
              "#637bc8","#78b8af","#b773aa","#506bb5","#ca786d","#9385be",
              "#94847b","#ca845e","#8b72b1","#ca7042","#516275","#99765c",
              "#bc75a4","#499980","#7f90bc","#94675f","#c99246","#c77583",
              "#6575a9","#83b2ae","#9478bd","#578ab0","#bb7595","#738399",
              "#7397b5","#ae7882","#75afaa","#698bc9","#a181bd","#d08577"];

function initials(name) {
    var words=name.trim().split(/\s+/);
    function first(s) { return s.slice(0,/^[\uD800-\uDBFF]/.test(s) ? 2 : 1); }
    return (first(words[0])+(words.length>1 ? first(words[words.length-1]) : "")).toUpperCase();
}
function startsWithPicker(params, prefs) {
    return (!params.activateType || params.activateType==="home") && !params.afterUpdate &&
           !!prefs && prefs.showProfilePicker!==false && list(prefs).length>1;
}
function list(prefs) {
    if (!Array.isArray(prefs.profiles)) return [];
    return prefs.profiles.filter(function(p){return p && typeof p.name==="string" && p.name.trim();});
}
