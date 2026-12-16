import QtQuick 2.9
import "SceneMotion.js" as Motion

// Keep requests by entity across focus moves, catalog updates and page changes.
QtObject {
    id: feedback
    property var jobs: ({})
    property double now: 0
    property bool active: true
    property int visit: 0
    property var failures: ({})
    onActiveChanged: if (!active) {
        visit++;
        failures = {};
    }

    function record(key,job) {
        // A late reply may finish the request, but cannot mark a new visit.
        if (!active || job.visit !== visit) return;
        var next = Object.assign({},failures);
        if (job.ok) delete next[key];
        else next[key] = true;
        failures = next;
    }

    function start(scene, send) {
        var key = scene.id || scene.title;
        var previous = jobs[key];
        if (previous && !previous.finished) return;
        now = Date.now();
        var job = {start:now,visit:visit};
        var copy = Object.assign({},jobs);
        copy[key] = job;
        jobs = copy;
        function reply(ok) {
            if (jobs[key] !== job || job.reply !== undefined) return;
            var elapsed = Date.now() - job.start;
            job.reply = Math.max(110, Math.min(5000, elapsed));
            job.ok = ok === true && elapsed < 5000;
            feedback.record(key,job);
            if (job.ok) job.tintStart = Motion.tintStart(job.reply);
        }
        if (send) send(scene.id, reply);
        else reply(true);
    }

    function frame(scene) {
        var job = jobs[scene.id || scene.title];
        return job ? Motion.frame(job, now) : null;
    }

    property Timer clock: Timer {
        interval: 16
        repeat: true
        running: Object.keys(feedback.jobs).length > 0
        onTriggered: {
            feedback.now = Date.now();
            var copy = null;
            Object.keys(feedback.jobs).forEach(function(key) {
                var job = feedback.jobs[key];
                if (job.reply === undefined && feedback.now-job.start >= 5000) {
                    job.reply = 5000;
                    job.ok = false;
                    feedback.record(key,job);
                }
                var f = Motion.frame(job,feedback.now);
                if (f && f.complete) job.finished = true;
                if (!f) {
                    if (!copy) copy = Object.assign({},feedback.jobs);
                    delete copy[key];
                }
            });
            if (copy) feedback.jobs = copy;
        }
    }
}
