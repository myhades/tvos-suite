import QtQuick 2.9

// A host can deliver a cached or synchronous first frame while it is being
// mounted. Reveal only after the center has been prepared in its final parent.
QtObject {
    id: session
    property string phase: "closed"
    readonly property bool active: phase !== "closed"
    readonly property bool waitingForFrame: active && phase !== "shown"
    property bool hasFrame: false

    signal mount()
    signal prepare()
    signal reveal()
    signal discard()

    function present(primed) {
        if (active) return;
        hasFrame = primed;
        phase = "mounting";
        mount();
        if (!active) return;
        prepare();
        if (!active) return;
        phase = "waiting";
        if (hasFrame) frameReady();
    }
    function frameReady() {
        if (!waitingForFrame) return;
        hasFrame = true;
        if (phase !== "waiting") return;
        phase = "shown";
        reveal();
    }
    function close() {
        if (!active) return;
        var pending = waitingForFrame;
        phase = "closed";
        if (pending) discard();
    }
}
