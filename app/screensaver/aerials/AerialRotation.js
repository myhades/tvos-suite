.pragma library

function dueAt(frequency, last) {
    if (!last) return 0;
    var next = new Date(Number(last));
    if (frequency === 'Monthly') {
        var day = next.getDate();
        next.setDate(1);
        next.setMonth(next.getMonth() + 1);
        var end = new Date(next.getFullYear(), next.getMonth() + 1, 0).getDate();
        next.setDate(Math.min(day, end));
    } else {
        next.setDate(next.getDate() + (frequency === 'Weekly' ? 7 : 1));
    }
    return next.getTime();
}

function candidates(catalog, installed, hidden, played, now) {
    var counts = {};
    catalog.forEach(function(item) {
        if (installed[item.id] && hidden.indexOf(item.id) < 0)
            counts[item.group] = (counts[item.group] || 0) + 1;
    });
    var cutoff = now - 7 * 24 * 60 * 60 * 1000;
    return catalog.filter(function(item) {
        return !installed[item.id] && hidden.indexOf(item.id) < 0 && !(played[item.id] > cutoff);
    }).map(function(item) {
        return {id: item.id, coverage: counts[item.group] || 0, tie: Math.random()};
    }).sort(function(a, b) {
        return a.coverage - b.coverage || a.tie - b.tie;
    }).slice(0, 8).map(function(item) { return item.id; });
}

function victim(automatic, played, hidden) {
    var ids = Object.keys(automatic);
    if (ids.length < 2) return '';
    var omitted = ids.filter(function(id) { return hidden.indexOf(id) >= 0; });
    if (omitted.length) ids = omitted;
    return ids.reduce(function(oldest, id) { return (played[id] || 0) < (played[oldest] || 0) ? id : oldest; });
}
