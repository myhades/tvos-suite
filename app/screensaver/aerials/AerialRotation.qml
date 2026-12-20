import QtQuick 2.9
import "AerialRotation.js" as Plan

Item {
    id: rotation
    property var library
    property double lastInput: Date.now()
    property string candidate: ''
    property string victim: ''
    property var choices: []
    property bool staged: false

    function activity() { lastInput = Date.now(); }
    function endRound() {
        candidate = '';
        victim = '';
        choices = [];
        staged = false;
        if (library.frequency !== 'Never') library.host.setPref('saverAerialLastRotation', Date.now());
    }
    function tick(now) {
        if (!library.automaticReady || library.jobs.length) return;
        if (staged && (library.frequency === 'Never' || library.hidden.indexOf(candidate) >= 0 || library.installed[candidate])) {
            library.enqueue('discard-stage');
            return;
        }
        if (library.frequency === 'Never' && candidate) { endRound(); return; }
        if (library.frequency === 'Never' || !library.rotationIdle || now - lastInput < 45000) return;
        var prefs = library.host.prefs;
        if (staged) {
            victim = Plan.victim(library.automatic, prefs.saverAerialHistory || {}, library.hidden);
            library.enqueue('publish-' + candidate + (victim ? '--' + victim : ''));
        } else {
            if (!candidate && !choices.length) {
                if (now < Plan.dueAt(library.frequency, prefs.saverAerialLastRotation)) return;
                // Refresh the local index at the start of a new rotation, never mid-download.
                if (library.catalogLoading) return;
                if (!library.catalog.length || now - library.catalogReadAt > 60000) {
                    library.loadCatalog();
                    return;
                }
                choices = Plan.candidates(library.catalog, library.installed, library.hidden, prefs.saverAerialHistory || {}, now);
                if (!choices.length) { endRound(); return; }
            }
            choices = choices.filter(function(id) {
                return !library.installed[id] && library.hidden.indexOf(id) < 0;
            });
            if (!choices.length) { endRound(); return; }
            candidate = choices[0];
            choices = choices.slice(1);
            library.enqueue('stage-' + candidate);
        }
    }

    function jobFinished(job, state) {
        if (job === 'stage-' + candidate) {
            if (state === 'ready') staged = true;
            else if (state !== 'skipped' || !choices.length || library.frequency === 'Never') endRound();
        } else if (job.indexOf('publish-') === 0 || (job === 'discard-stage' && candidate) ||
                   (job === 'remove-all' && state === 'ready')) endRound();
    }
    Timer {
        interval: 10000; repeat: true
        running: !!rotation.library && (rotation.library.frequency !== 'Never' || !!rotation.candidate)
        onTriggered: rotation.tick(Date.now())
    }
}
