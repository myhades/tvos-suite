import QtQuick 2.9
import QtTest 1.2
import "../../app/settings" as Launcher

TestCase {
    name: "IconRefreshController"
    Launcher.IconRefreshController { id: job; monitorWorker: false }
    SignalSpy { id: starts; target: job; signalName: "requested" }
    SignalSpy { id: finishes; target: job; signalName: "completed" }

    function test_workerOutcome_data() {
        return [{tag: 'success', state: 'updated'}, {tag: 'partial', state: 'partial'}, {tag: 'failure', state: 'failed'}];
    }
    function test_workerOutcome(data) {
        starts.clear(); finishes.clear();
        job.begin();
        var token = job.requestId;
        job.begin();
        compare(starts.count, 1);
        job.inspect(token, '*:older updated');
        job.finish('*:older', 'failed');
        job.inspect(token, token + ' running');
        verify(job.busy && job.workerSeen);
        compare(finishes.count, 0);
        job.inspect(token, token + ' ' + data.state);
        job.finish(token, 'timeout');
        verify(!job.busy);
        compare(finishes.count, 1);
        compare(finishes.signalArguments[0][0], data.state);
    }
}
