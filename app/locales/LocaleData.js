.pragma library

// Local files only. The first binding must see the selected language, including on cold start.
var tags = ["en","de","zh-Hans","zh-Hant","es","fr","ja"];
var english, current, regionNames, currentTag, regionTag;
function read(path) {
    var request = new XMLHttpRequest();
    try {
        request.open("GET", Qt.resolvedUrl(path + ".json"), false);
        request.send();
        return JSON.parse(request.responseText);
    } catch (error) {
        console.warn("Cannot load locale", path, error);
        return null;
    }
}
function get(tag) {
    if (!english) english = read("en") || {messages:{}, genres:{}, setup:{}, labels:[], legal:[], analytics:[]};
    if (tag === "en" || tags.indexOf(tag) < 0) return english;
    if (tag !== currentTag) {
        current = read(tag) || english;
        currentTag = tag;
    }
    return current;
}
function regions(tag) {
    if (tags.indexOf(tag) < 0) tag = "en";
    if (regionTag !== tag) {
        regionNames = read("regions/" + tag) || read("regions/en") || {};
        regionTag = tag;
    }
    return regionNames;
}
