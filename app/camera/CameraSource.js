.pragma library

// An endpoint describes its wire format independently of the camera provider.
function describe(input) {
    if (!input) return {url: "", transport: "", subscribe: ""};
    if (typeof input.url === "string") {
        var transport = input.transport || "native";
        return {url: input.url, transport: transport,
                subscribe: typeof input.subscribe === "string" ? input.subscribe : ""};
    }
    var url = input.toString();
    // Recognize existing bridge URLs saved in preferences before descriptors existed.
    if (/^wss?:\/\/[^/]+\/api\/ws\?(?:[^#]*&)?src=/i.test(url))
        return {url: url, transport: "jpeg-websocket", subscribe: '{"type":"mjpeg"}'};
    return {url: url, transport: "native", subscribe: ""};
}

function same(a, b) {
    return a.url === b.url && a.transport === b.transport && a.subscribe === b.subscribe;
}

function snapshotAge(timestamp, now, language) {
    if (!timestamp) return "";
    var elapsed = Math.max(0, Math.floor((now - timestamp) / 1000));
    var units = [604800, 86400, 3600, 60, 1];
    var suffixes = language === "zh-Hans" ? ["周", "天", "小时", "分钟", "秒"] :
        language === "zh-Hant" ? ["週", "天", "小時", "分鐘", "秒"] :
        language === "ja" ? ["週間", "日", "時間", "分", "秒"] :
        language === "fr" ? [" sem.", " j", " h", " min", " s"] :
        language === "es" ? [" sem", " d", " h", " min", " s"] :
        language === "de" ? ["Wo", "T", "h", "min", "s"] : ["w", "d", "h", "m", "s"];
    for (var i = 0; i < units.length; i++)
        if (elapsed >= units[i] || i === units.length - 1)
            return Math.floor(elapsed / units[i]) + suffixes[i];
}
