// Integral of a smooth velocity ramp. Units are milliseconds. Joining two
// ramps with the same width preserves both speed and acceleration.
function ramp(t, width) {
    if (t <= 0) return 0;
    if (t >= width) return t - width/2;
    var u = t / width;
    return t*u*u*(1-u/2);
}

var brake = 284;
var stopped = brake + 200;
function waiting(ms) {
    if (ms >= stopped) return .75;
    return (ramp(ms,18) - ramp(ms-brake,200)) / 500;
}

function ease(t) {
    t = Math.max(0, Math.min(1, t));
    return t*t*t*(10 + t*(6*t - 15));
}

// With an early reply, the two 200 ms ramps cancel exactly. The ring
// cruises until the last 50 ms. From a standstill take 360 ms, with a
// lower peak speed and a wider brake. Both profiles travel exactly 90°.
function tailBrake(reply) {
    return 50 + 110*ease((reply-brake)/200);
}

function finishTime(reply) {
    return Math.max(brake,reply) + 200 + tailBrake(reply);
}

function successArc(age, reply) {
    var t = age - Math.max(brake,reply);
    var width = tailBrake(reply);
    if (t >= 200+width) return 1;
    var extra = (ramp(t,200) - ramp(t-200,width)) / (100+width/2);
    return waiting(age) + .25*extra;
}

function tintStart(reply) {
    if (reply >= stopped) return reply;
    var low = Math.max(brake,reply), high = stopped;
    for (var i=0; i<10; ++i) {
        var mid = (low+high)/2;
        if (successArc(mid,reply) > .75) high = mid;
        else low = mid;
    }
    return high;
}

function frame(job, now) {
    var age = Math.max(0, now - job.start);
    var reply = job.reply;
    if (reply === undefined || age < reply)
        return {arc:waiting(age), opacity:1, color:0};

    if (!job.ok) {
        // A failure in motion needs a short brake before reversing. Retrace
        // the original stroke rather than restarting an unrelated easing.
        var t = age - reply;
        var turn = 84;
        var cursor = reply >= stopped ? stopped-t : reply + t - 2*ramp(t,turn);
        if (cursor <= 0) return null;
        return {arc:waiting(cursor), opacity:ease(cursor/70), color:0};
    }
    var complete = age - finishTime(reply);
    if (complete >= 2300) return null;
    var arc = successArc(age,reply);
    var color = arc > .75 ? ease((age-job.tintStart)/330) * (1-ease((complete-2000)/300)) : 0;
    return {arc:arc, opacity:1-ease((complete-133)/185), color:color, complete:complete>=0};
}
