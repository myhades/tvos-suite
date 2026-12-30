import QtQuick 2.9
import QtQuick.Window 2.3
import "../data/Store.js" as Store
import "../data/Catalog.js" as Cat
import "../data/Tmdb.js" as Tmdb

// Created only after opt-in by LauncherSession. Observe the actual animation
// boundaries, without changing their clocks or requesting additional frames.
Item {
    id: stats
    visible: false
    property bool full: false
    property bool stopped: false
    property var sample: null
    property var queue: []
    property int epoch: Store.analyticsEpoch()
    property bool starting: true
    property double lastProbe: 0
    property double lastAudio: 0
    property double preparingAt: 0
    property double choiceAt: 0
    property string release: session.version
    readonly property string scope: full ? "full" : "limited"

    property double started: Date.now()
    property double frameWait: 0

    // Resolve only the installed package's title, never the focused poster,
    // a user-named HDMI input, folder, launch arguments or media metadata.
    function appName(entry) {
        if (!full || !entry || !entry.id || entry.input || entry.folder) return "";
        var id = entry.id;
        var known = Cat.knownApp(id);
        var installed = session.installed && Object.prototype.hasOwnProperty.call(session.installed,id) && session.installed[id];
        var title = installed && installed.title || (known && known.name);
        if (!title && id === Cat.SETTINGS_ID) title = "Settings";
        if (!title && installed && /^[a-z0-9._-]{1,96}$/i.test(id)) title = id;
        return title ? String(title).replace(/[\x00-\x1f\x7f]/g," ").trim().slice(0,96) : "";
    }

    // Keep only an unsaved batch here. The local worker owns the daily journal.
    function record(key, value, reason, detail) {
        if (stopped) return;
        var event = {event:key};
        if (reason) event.reason = reason;
        if (full) {
            event.time = Date.now();
            event.uptimeMs = event.time - started;
            event.external = session.away;
            event.warmed = warmup.finished;
            event.media = session.mediaActive;
            event.airplay = device.remoteOutputs.length;
            event.localAudio = device.localEnabled;
            if (value) {
                if (value.app) event.app = value.app;
                if (value.frameWait) event.snapshotMs = value.frameWait;
                event.ms = value.duration;
                if (value.frames) {
                    event.frames = value.frames;
                    event.firstMs = value.first;
                    event.worstGapMs = value.worst;
                    event.over33 = value.slow;
                    event.over50 = value.over50;
                    event.over100 = value.stalls;
                    event.gaps = value.gaps;
                }
            }
            if (detail) Object.assign(event,detail);
        } else if (value) {
            event.durationBucketMs = Math.min(5000,Math.ceil(value.duration/250)*250);
            event.gapBucketMs = Math.min(1000,Math.ceil((value.worst || 0)/50)*50);
            event.slowFrames = Math.min(5,value.slow || 0);
        }
        // Coalesce bursts without discarding distinct failures or timings.
        var last=queue[queue.length-1];
        if (last && last.event===key && last.reason===event.reason && !value && !detail)
            last.count=Math.min(65535,(last.count || 1)+1);
        else {
            if (queue.length===128) queue.shift();
            queue.push(event);
        }
        if (!saveLater.running) saveLater.start();
    }
    function trace(key) { if (full) record(key); }
    function preparation(key, elapsed) {
        var issue = elapsed >= 1500 ? "slowPreparation" : "";
        if (full || issue) record(key + (full ? "" : "/stall"),
            {duration:elapsed,frames:0,slow:0,stalls:0,worst:0},issue);
    }
    function begin(kind) {
        if (stopped) return;
        if (sample) end(false);
        var now = Date.now();
        sample = {kind:kind, start:now, last:now, worst:0, slow:0, over50:0, stalls:0, frames:0, gaps:[0,0,0,0,0,0]};
        if (full && (kind === "open" || kind === "close")) {
            sample.route = appMotion.untargeted ? "free" : "icon";
            sample.app = appName(appMotion.app);
        }
        deadline.restart();
    }
    function frame() {
        var s = sample;
        if (!s) return;
        var now = Date.now(), gap = now - s.last;
        if (gap < 0 || gap > 10000) { end(false); return; }
        if (!s.frames) s.first = gap;
        s.last = now;
        s.frames++;
        // Counts for <=17, <=25, <=33, <50, <100 and >=100 ms.
        s.gaps[gap<=17 ? 0 : gap<=25 ? 1 : gap<=33 ? 2 : gap<50 ? 3 : gap<100 ? 4 : 5]++;
        if (gap > s.worst) s.worst = gap;
        if (gap > 33) s.slow++;
        if (gap >= 50) s.over50++;
        if (gap > 100) s.stalls++;
    }
    function end(complete, timeout) {
        var s = sample;
        if (!s) return;
        deadline.stop();
        sample = null;

        s.duration = Date.now() - s.start;
        if (stopped || s.duration < 0 || s.duration > 10000) return;
        s.worst = Math.max(s.worst,s.duration - (s.last - s.start));
        var issue = timeout ? "timeout" : s.worst >= 80 ? "longFrame" :
                    s.over50 >= 2 || s.slow >= 4 ? "repeatedDrops" :
                    s.duration >= 1500 ? "slowTransition" : "";
        if (full) record(s.kind + (s.route ? "/" + s.route : "") + (complete ? "" : "/interrupted"),s,issue);
        else if (complete && issue) record(s.kind + "/stall",s,issue);
    }
    function cancel(kind) { if (sample && sample.kind === kind) end(false); }
    function finish(kind) { if (sample && sample.kind === kind) end(true); }
    function failure(kind, result) {
        if (sample && sample.kind === kind) end(false);
        // Numeric platform codes are useful. Never copy errorText or the request.
        var code = result && result.errorCode;
        record(kind + "/failure",null,typeof code === "number" && Math.abs(code) <= 65535 ? "code" + code : "");
    }
    property var reached: ({})
    function milestone(name) {
        if (!preparingAt || reached[name]) return;
        reached[name]=true;
        preparation(name, Date.now()-preparingAt);
    }
    property var loads: ({})
    function created(name) {
        if (!full) return;
        var count=loads[name] || 0;
        loads[name]=count+1;
        record(name,null,"",{rebuilds:count,loaded:1});
    }
    function use(name, ready) {
        if (full) record(name,null,"",{hit:ready});
    }

    // Sample navigation through the next real swap. Never retain the key,
    // target, focused item or text, or request frames on otherwise idle screens.
    property double inputAt: 0
    property int inputCount: 0
    property int inputTotal: 0
    property int inputWorst: 0
    function dispatchTime(at) {
        var elapsed=Date.now()-Number(at);
        if (elapsed>=0 && elapsed<10000 && (full || elapsed>=300))
            record(elapsed>=300 ? "shellDispatch/stall" : "shellDispatch",{duration:elapsed},
                   elapsed>=300 ? "slowInput" : "");
    }
    function input(at) {
        if (inputAt || stopped) return;
        inputAt=at;
        abandonInput.restart();
    }
    Timer { id: abandonInput; interval:1000; onTriggered:stats.inputAt=0 }
    Connections {
        target:stats.inputAt ? session.Window.window : null
        onFrameSwapped: {
            var elapsed=Date.now()-stats.inputAt;
            stats.inputAt=0;
            abandonInput.stop();
            if (elapsed<0 || elapsed>1000) return;
            if (elapsed>=100) stats.record("inputDelay/stall",{duration:elapsed},"slowInput");
            if (stats.full) {
                ++stats.inputCount;
                stats.inputTotal+=elapsed;
                stats.inputWorst=Math.max(stats.inputWorst,elapsed);
                if (!saveLater.running) saveLater.start();
            }
        }
    }
    property double gestureAt: 0
    Connections {
        target:session.remote
        onHomePressedChanged: if (session.remote.homePressed && !session.remote.homeSecond) stats.gestureAt=Date.now()
        onGesture: if (stats.gestureAt) {
            var elapsed=Date.now()-stats.gestureAt;
            if (elapsed>=0 && elapsed<2000) stats.preparation("gestureWait",elapsed);
            stats.gestureAt=0;
        }
    }

    // Count resolved artwork references, never their paths or media identifiers.
    Connections {
        target:stats.full ? session.shelfLibrary : null
        onCacheRequested: {
            var images=target.localImages, paths=JSON.parse(request).images, hits=0;
            for (var i=0;i<paths.length;i++) if (images[Tmdb.IMG+paths[i]]) ++hits;
            if (paths.length) stats.record("posterCache",null,"",{hits:hits,misses:paths.length-hits});
        }
    }
    function iconCoverage() {
        var hits=0, misses=0;
        session.apps.forEach(function(entry) {
            if (!entry || entry.folder || entry.input || entry.gap || entry.iconSource==="Custom" ||
                    entry.tileSource==="Built-in") return;
            if (entry.tileSource==="App Store") ++hits;
            else ++misses;
        });
        if (hits+misses) record("iconCache",null,"",{hits:hits,misses:misses});
    }

    property var transfers: ({})
    function startTransfer(kind) {
        if (!transfers[kind]) transfers[kind]=Date.now();
    }
    function transferEnded(kind, result, at) {
        var start=at || transfers[kind];
        delete transfers[kind];
        if (!start) return;
        var elapsed=Math.max(0,Date.now()-start);
        var error=!result ? "unavailable" : result.cancelled ? "cancelled" : result.error;
        if (error && error!=="cancelled") {
            var reason=/timeout/i.test(error) ? "timeout" : /network|http|download/i.test(error) ? "network" :
                       /sign|digest|verif|hash/i.test(error) ? "verification" : /disk|space/i.test(error) ? "storage" :
                       error==="busy" ? "busy" : "other";
            record(kind+"/failure",{duration:elapsed},reason);
        } else if (full) record(kind,{duration:elapsed},error || "");
    }
    Connections {
        target:maintenancePages
        onJobChanged: {
            if (maintenancePages.job==="download") stats.startTransfer("componentDownload");
            if (maintenancePages.job==="update") stats.startTransfer("softwareDownload");
        }
    }
    Connections {
        target:maintenancePages.software
        onDownloadingChanged: {
            if (target.downloading) stats.startTransfer("softwareDownload");
            else Qt.callLater(function() {
                if (!stats.stopped && !maintenancePages.software.downloading && !maintenancePages.software.ready)
                    delete stats.transfers.softwareDownload;
            });
        }
        onReadyChanged: if (target.ready) stats.transferEnded("softwareDownload",{})
    }
    Connections {
        target:iconRefresh
        onRequested: stats.startTransfer("iconPack")
        onCompleted: stats.transferEnded("iconPack",{error:outcome==="failed" ? "other" : ""})
    }

    // Playback's source clock is independent of the UI render loop.
    property int playhead: -1
    property double playAt: 0
    property bool hybrid: true
    function saverEnded(reason) {
        if (["status-unavailable","player-ended","startup-timeout","start-failed"].indexOf(reason)>=0)
            record("saverPlayback/failure",null,reason==="startup-timeout" ? "timeout" : "unavailable");
    }
    function saverClock(index, hardware) {
        if (stopped || saver.phase!=="playing") return;
        var now=Date.now();
        if (playhead<0 || index<playhead || hybrid!==hardware) {
            if (!hardware) record("saverPlayback/failure",null,"fallback");
            playhead=index; playAt=now; hybrid=hardware;
        } else if (now-playAt>=5000) {
            var fps=Math.round(1000*(index-playhead)/(now-playAt));
            if (fps<21 || full) record(fps<21 ? "saverPlayback/stall" : "saverPlayback",null,
                fps<21 ? "lowFrameRate" : "",{fps:fps,hybrid:hardware,sourceFrames:index-playhead});
            playhead=index; playAt=now;
        }
    }
    function flush(closingSession) {
        if (stopped) return;
        if (!closingSession && sample) { saveLater.restart(); return; }
        var now=Date.now();
        var probe=lastProbe===0 || now-lastProbe>=240000 || now<lastProbe;
        var audio=device.remoteOutputs.length>0 && (now-lastAudio>=10000 || now<lastAudio);
        if (inputCount) {
            record("inputDelay",null,"",{count:inputCount,ms:inputTotal,worstGapMs:inputWorst});
            inputCount=inputTotal=inputWorst=0;
        }
        if (full && probe && !closingSession && session.prefs.storeIcons!==false) iconCoverage();
        if (!queue.length && !probe && !audio && !starting) return;
        var packet=JSON.stringify({scope:scope,epoch:epoch,version:release,start:starting,
                                   probe:probe,audio:audio,events:queue});
        if (typeof previewHost!=="undefined") previewHost.diagnostics(packet);
        else if (session.onTv) {
            var req=new XMLHttpRequest();
            req.open("POST",Cat.LOCAL_API+"/ui/diagnostics");
            req.setRequestHeader("Content-Type","application/json");
            req.send(packet);
        }
        if (probe) lastProbe=now;
        if (audio) lastAudio=now;
        starting=false;
        queue=[];
    }
    function stop() {
        stopped = true;
        saveLater.stop();
        deadline.stop();
        sample = null;
        queue = [];
    }
    Timer { id: saveLater; interval: 5000; onTriggered: stats.flush() }
    Timer { interval: 300000; running:!stats.stopped; repeat:true; onTriggered: stats.flush() }
    Timer { interval: 15000; running:!stats.stopped && device.remoteOutputs.length>0; repeat:true; onTriggered:stats.flush() }
    Timer { id: deadline; interval: 5000; onTriggered: stats.end(true,true) }
    function finishSession() {
        if (stopped) return;
        trace("sessionEnd");
        flush(true);
        stop();
    }
    // PyQt may destroy the QML engine before its children on desktop exit.
    Connections {
        target: typeof previewHost !== "undefined" ? previewHost : null
        onFinishing: stats.finishSession()
    }
    Component.onDestruction: finishSession()
    Connections {
        target: !stats.sample ? null : (stats.sample.kind === "center" || stats.sample.kind === "centerExit") && controlCenter.external
                ? controlCenter.externalWindow : session.Window.window
        onFrameSwapped: stats.frame()
    }

    // Stop startup timing at the first usable screen. Time spent choosing
    // a profile must never be reported as a slow Home launch.
    // Background launches, setup and update handoffs have different lifetimes.
    Component.onCompleted: {
        trace("sessionStart");
        saveLater.start();
        // Device installs keep the small appinfo file at the IPK root.
        if (!release && session.onTv) {
            var info = new XMLHttpRequest();
            info.onreadystatechange = function() {
                if (info.readyState !== XMLHttpRequest.DONE || stats.stopped) return;
                try { stats.release = JSON.parse(info.responseText).version || ""; } catch (e) {}
            };
            info.open("GET",Qt.resolvedUrl("../../appinfo.json"),true);
            info.send();
        }
        var entry = (session.launchParams || {}).activateType;
        if (arrival.waiting && !session.coveredStartup && (!entry || entry==="home")) {
            // Preview and the fallback reader have no early artwork index.
            var index=session.initialIndex;
            preparingAt=index && index.preparingAt || started;
            if (entry==="home" && session.launchParams.t) dispatchTime(session.launchParams.t);
            if (index && index.arrangedAt) preparation("arrangement",index.arrangedAt-preparingAt);
            if (session.apps.length) milestone("modelReady");
            if (arrival.iconsReady) milestone("iconsReady");
            if (arrival.ready) milestone("postersReady");
        }
    }
    Connections {
        target: arrival
        onIconsReadyChanged: if (arrival.iconsReady) stats.milestone("iconsReady")
        onReadyChanged: if (arrival.ready) stats.milestone("postersReady")
        onPosterTimedOutChanged: if (arrival.posterTimedOut && !session.choosingProfile) stats.failure("postersReady")
        onWaitingChanged: if (!arrival.waiting && !arrival.finished && !session.away) {
            var elapsed = Date.now() - (stats.choiceAt || stats.preparingAt);
            if (stats.preparingAt && elapsed >= 0 && elapsed < 30000) {
                stats.preparation("homePrep",elapsed);
            }
            stats.preparingAt = 0;
            stats.begin("home");
        }
        onArtworkExpiredChanged: if (arrival.artworkExpired) stats.failure("startupArtwork")
        onFinishedChanged: if (arrival.finished) stats.finish("home")
    }
    Connections {
        target: appMotion
        onPhaseChanged: {
            if (appMotion.phase === "opening") stats.begin("open");
            else if (appMotion.phase === "closing") stats.begin("close");
            else { stats.finish("open"); stats.finish("close"); }
        }
        onShowingFailureChanged: if (appMotion.showingFailure) stats.failure("open")
        onWaitingForReturnFrameChanged: {
            if (appMotion.waitingForReturnFrame) stats.frameWait = Date.now();
            else if (stats.frameWait && stats.sample && stats.sample.kind === "close")
                stats.sample.frameWait = Date.now() - stats.frameWait;
        }
    }
    // Ignore error text, filenames, stream URLs, PINs and user content.
    Connections {
        target: device
        onRemoteOutputsChanged: {
            stats.trace("airplayChange");
            if (!device.remoteOutputs.length) stats.lastAudio=0;
        }
        onConnectingOutputsChanged: {
            if (device.connectingOutputs.length) stats.startTransfer("airplayConnect");
            else stats.transferEnded("airplayConnect",{});
        }
        onActiveOutputChanged: stats.trace("outputChange")
    }
    Connections {
        target: device
        onAudioFailed: {
            stats.transferEnded("airplayConnect",{error:"other"});
            stats.failure("audio",result);
        }
        onFailed: stats.failure("sleepTimer",result)
    }
    Connections { target: kodiPlayback; onFailed: stats.failure("playback") }
    Connections {
        target: saver.aerials
        onRemovalFailed: stats.failure("aerialRemoval")
    }
    property var packages: ({})
    function packageChanges() {
        var source=saver.snoopy;
        if (!source || !source.available || !source.packageInfo) return;
        Object.keys(saver.snoopyPackages).forEach(function(key) {
            var state=source.packageInfo(key);
            if (state.busy && !state.deleting && !packages[key]) packages[key]=Date.now();
            if (packages[key] && !state.busy) {
                if (state.ready && full)
                    record("screenSaverAssets",{duration:Date.now()-packages[key]});
                delete packages[key];
            }
        });
    }
    property double saverAt: 0
    Connections {
        target: saver
        onChanged: stats.packageChanges()
        onSnoopyFailed: stats.failure("screenSaverAssets")
        onSnoopyRemovalFinished: if (error) stats.failure("screenSaverRemoval")
        onPhaseChanged: {
            if (saver.phase === "loading") {
                stats.saverAt = Date.now();
                stats.playhead=-1;
                stats.trace(saver.external ? "externalSaverStart" : "saverStart");
            } else if (saver.phase === "entering" && stats.saverAt) {
                var elapsed = Date.now() - stats.saverAt;
                if (elapsed >= 0 && elapsed < 30000) stats.preparation("saverReady",elapsed);
            } else if (saver.phase === "playing") stats.trace("saverPlaying");
            else if (saver.phase === "idle") stats.trace("saverStop");
        }
    }
    Connections {
        target: session
        onInteractiveChanged: if (session.pickerFirst && session.pickerOpen && session.interactive) {
            stats.milestone("pickerReady");
        }
        onChoosingProfileChanged: if (session.pickerFirst && stats.preparingAt && !session.choosingProfile && arrival.waiting)
            stats.choiceAt=Date.now()
        onAppsChanged: if (session.apps.length) stats.milestone("modelReady")
        onPackFailedChanged: if (session.packFailed) stats.failure("iconPack")
        onAwayChanged: stats.trace(session.away ? "background" : "foreground")
    }
    Connections {
        target: stats.full ? passive : null
        onNoticeActiveChanged: stats.trace(passive.noticeActive ? "noticeShow" : "noticeHide")
        onVolumeVisibleChanged: stats.trace(passive.volumeVisible ? "volumeShow" : "volumeHide")
    }
    Connections {
        target: warmup
        onFinishedChanged: if (warmup.finished)
            stats.preparation(warmup.interrupted ? "warmupInterrupted" : "warmupReady",Date.now()-stats.started)
    }
    Connections {
        target: session.settingsHost
        onStatusChanged: if (target.status === Loader.Error) stats.failure("settings")
        onLoaded: stats.created("settingsLoad")
    }
    Connections {
        target: controlCenter
        onLoaded: stats.created("centerLoad")
        onRequestedChanged: {
            if (controlCenter.requested) { stats.use("centerLoad",!!controlCenter.item); stats.begin("center"); }
            else stats.cancel("center");
        }
        onOpenedChanged: {
            if (controlCenter.opened) {
                if (!stats.sample || stats.sample.kind !== "center") stats.begin("center");
            } else if (controlCenter.blocking) stats.begin("centerExit");
        }
        onBlockingChanged: if (!controlCenter.blocking) stats.finish("centerExit")
        onFailedChanged: if (controlCenter.failed) stats.failure("center")
    }
    readonly property bool centerShown: !!controlCenter.item && controlCenter.item.reveal >= 1
    onCenterShownChanged: if (centerShown) finish("center")
    Connections {
        target: recentTasks
        onLoaded: stats.created("tasksLoad")
        onStatusChanged: if (target.status === Loader.Error) stats.failure("tasks")
        onVisibleChanged: {
            if (recentTasks.visible) stats.begin("tasks");
            else { stats.cancel("tasks"); stats.finish("tasksExit"); }
        }
        onExitingChanged: if (recentTasks.exiting) stats.begin("tasksExit")
    }
    readonly property bool tasksShown: !!recentTasks.item && recentTasks.item.reveal >= 1
    onTasksShownChanged: if (tasksShown) finish("tasks")
}
