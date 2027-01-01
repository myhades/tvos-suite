import QtQuick 2.9
import "../ui"
import "Network.js" as Network
import "Store.js" as Store

QtObject {
    id: device
    property var transport
    property bool watchingNetwork: false
    property bool watchingTimer: false
    property var outputs: []
    property string activeOutput: ''
    property var remoteOutputs: []
    property bool localEnabled: true
    property var outputVolumes: ({})
    readonly property int outputCount: remoteOutputs.length+(localEnabled ? 1 : 0)
    function showSlider(id) {
        return outputCount>=2 && isAirPlay(id) && remoteOutputs.indexOf(id)>=0;
    }
    function volumeOf(id) {
        var n=outputVolumes[id];
        return typeof n==='number' ? n : previewAudio ? 35 : -1;
    }
    function stepPreviewVolume(primary,delta) {
        if (!previewAudio) return volumeOf(primary);
        var levels=Object.assign({},outputVolumes);
        var before=volumeOf(primary);
        levels[primary]=Math.max(0,Math.min(100,before+delta));
        remoteOutputs.forEach(function(id){
            if (id!==primary) levels[id]=Math.max(0,Math.min(100,device.volumeOf(id)+levels[primary]-before));
        });
        outputVolumes=levels;
        return levels[primary];
    }
    function adjustSpeaker(id,delta) {
        if (!showSlider(id) || volumeOf(id)<0 || switchingAudio) return;
        var copy={};
        Object.keys(outputVolumes).forEach(function(k){copy[k]=device.outputVolumes[k];});
        copy[id]=Math.max(0,Math.min(100,volumeOf(id)+delta));
        outputVolumes=copy;
        if (!previewAudio && transport) {
            var token=Date.now()+':'+(delta>0?'up_':'down_')+id+':'+Math.floor(Math.random()*1000000);
            transport.call(settingsUri+'setSystemSettings',{app_id:'io.github.myhades.tvossuite',category:'tvos-suite',
                           settings:{audioRequest:token}},function(){});
            levelRefresh.restart();
        }
    }
    property Timer levelRefresh: Timer {
        interval: 450
        onTriggered: device.refreshAudio()
    }
    function mixGlyph(route) {
        if (route.indexOf("mastervolume_")===0) route=activeOutput || route;
        if (!remoteOutputs.length) return outputGlyph(route);
        var icons=remoteOutputs.map(function(k){ return device.outputGlyph(k); });
        if (!localEnabled && icons.length===1) return icons[0];
        var mini=icons.indexOf("homepodMini")>=0, pod=icons.indexOf("homepod")>=0;
        if (mini && pod) return "homepodMix";
        if (icons.length>=2 && icons.every(function(g){return g==="homepod";})) return "homepodPair";
        if (icons.length>=2 && icons.every(function(g){return g==="homepodMini";})) return "homepodMiniPair";
        if (localEnabled && /^(tv_speaker|internal_speaker|tv)$/.test(route) && (mini || pod)) return mini?"tvMini":"tvPod";
        if (mini || pod) return mini?"speakerMini":"speakerPod";
        if (icons.length===1 && /Pair$/.test(icons[0])) return icons[0];
        return "speakerPair";
    }
    readonly property var localRoutes: outputs.filter(function(r){return !device.isAirPlay(r.id);})
    readonly property var speakers: outputs.filter(function(r){return device.isAirPlay(r.id);})
    readonly property var pickerRoutes: localRoutes.filter(function(r){return r.id===device.activeOutput;}).concat(speakers)
    readonly property var centerRoutes: localRoutes.concat(speakers)
    function isAirPlay(id) { return id.indexOf("airplay_")===0; }
    function outputChecked(id) {
        return (localEnabled && id===activeOutput) || remoteOutputs.indexOf(id)>=0;
    }
    function outputGlyph(id) {
        if (isAirPlay(id)) {
            for (var i=0;i<speakers.length;i++) if (speakers[i].id===id) return speakers[i].glyph || "speaker";
        }
        if (/^(tv_speaker|internal_speaker|tv)$/i.test(id)) return "tv-speakers";
        return /bluetooth|(^|_)bt(_|$)/i.test(id) ? "bluetooth-speaker" : "speaker";
    }
    property var connectingOutputs: []
    readonly property string pendingOutput: switchingAudio ? audioRequest.split(':')[1] || '' : ''
    function outputPending(id) {
        return connectingOutputs.indexOf(id)>=0 || (!isAirPlay(id) && pendingOutput===id);
    }
    property Timer previewConnection: Timer {
        property var deadlines: ({})
        interval: 50; repeat: true
        onTriggered: {
            var now=Date.now();
            var done=device.connectingOutputs.filter(function(id){return now>=previewConnection.deadlines[id];});
            if (!done.length) return;
            device.remoteOutputs=device.remoteOutputs.concat(done);
            device.connectingOutputs=device.connectingOutputs.filter(function(id){return done.indexOf(id)<0;});
            if (!device.connectingOutputs.length) stop();
        }
    }
    property Timer connectionPoll: Timer {
        interval: 300; repeat: true
        running: !device.previewAudio && device.connectingOutputs.length>0
        onTriggered: if (!device.readingAudio) device.requestAudio('read')
    }
    function outputLabel() {
        var names=outputs.filter(function(r){return device.outputChecked(r.id);}).map(function(r){return r.label;});
        if (names.length) return names.join(' + ');
        return Ui.text(readingAudio ? 'Loading…' : 'Unavailable');
    }
    property bool readingAudio: false
    property bool switchingAudio: false
    property bool watchingAudio: false
    property bool audioPickerOpen: false
    property double audioReadAt: 0
    signal audioFailed(var result)
    property string audioRequest: ''
    property bool previewAudio: false
    function refreshAudio() {
        if (!watchingAudio || readingAudio || switchingAudio) return;
        if (previewAudio) {
            if (!activeOutput) activeOutput='tv_speaker';
            if (!outputs.length) outputs=[{id:'tv_speaker',label:Ui.text('TV Speakers')},{id:'external_arc',label:'HDMI ARC'},
                {id:'airplay_dining',label:Ui.text('Dining Room'),glyph:'homepodMiniPair'},
                {id:'airplay_homepod',label:'HomePod',glyph:'homepod'},
                {id:'airplay_mac',label:'MacBook Air',glyph:'laptop'}].concat(
                ['Backyard','Bedroom','Den','Family Room','Guest Room','Hallway','Kitchen','Library',
                 'Living Room','Office','Patio','Studio','Terrace','Workshop'].map(function(name,i) {
                    return {id:'airplay_demo_'+i,label:name,glyph:['homepodMini','homepod','speaker','homepodPair'][i%4]};
                }));
            return;
        }
        requestAudio('read');
    }
    function chooseOutput(index) {
        var route=centerRoutes[index];
        if (route) chooseOutputId(route.id);
    }
    function chooseOutputId(id) {
        var cancel=connectingOutputs.indexOf(id)>=0;
        if ((!cancel && switchingAudio) || (id===activeOutput && !remoteOutputs.length) ||
                !outputs.some(function(r){return r.id===id;})) return;
        if (isAirPlay(id)) {
            var join=!cancel && remoteOutputs.indexOf(id)<0;
            if (join) connectingOutputs=connectingOutputs.concat([id]);
            else if (cancel) connectingOutputs=connectingOutputs.filter(function(v){return v!==id;});
            if (!previewAudio) {
                requestAudio((join ? 'join_' : 'leave_')+id);
            } else if (join) {
                previewConnection.deadlines[id]=Date.now()+1500;
                if (!previewConnection.running) previewConnection.start();
            } else {
                if (!connectingOutputs.length) previewConnection.stop();
                remoteOutputs=remoteOutputs.filter(function(v){return v!==id;});
                if (!remoteOutputs.length) localEnabled=true;
            }
            return;
        }
        if (previewAudio) {
            if (activeOutput===id) localEnabled=!localEnabled;
            else { activeOutput=id; localEnabled=true; }
            return;
        }
        requestAudio(id);
    }
    function requestAudio(route) {
        if (!transport) return;
        var token=Date.now()+':'+route+':'+Math.floor(Math.random()*1000000);
        audioRequest=token; switchingAudio=route!=='read' && route!=='discover'; readingAudio=true;
        audioResult.stop();
        transport.call(settingsUri+'setSystemSettings',{app_id:'io.github.myhades.tvossuite',category:'tvos-suite',settings:{audioRequest:token}},function(r){
            if (device.audioRequest!==token) return;
            if (!r || !r.returnValue) { device.endAudio(null); return; }
            audioResult.deadline=Date.now()+12000; audioResult.restart();
        });
    }
    function endAudio(data) {
        var wasChanging=switchingAudio;
        var waiting=connectingOutputs;
        audioResult.stop(); readingAudio=false; switchingAudio=false; audioRequest='';
        if (data) {
            audioReadAt=Date.now();
            if (!levelRefresh.running) outputVolumes=data.volumes || {};
            var pending=data.connecting || [];
            if (JSON.stringify(pending)!==JSON.stringify(waiting)) connectingOutputs=pending;
            activeOutput=data.active || '';
            if (JSON.stringify(remoteOutputs)!==JSON.stringify(data.remote || [])) remoteOutputs=data.remote || [];
            localEnabled=data.local!==false;
            var next=Object.keys(data.routes || {}).map(function(id){
                var name=data.routes[id], label=({'tv_speaker':Ui.text('TV Speakers'),'external_arc':name ? name+' (HDMI ARC)' : 'HDMI ARC',
                    'bt_soundbar':name || 'Bluetooth','headphone':Ui.text('Headphones'),'external_optical':Ui.text('Optical')})[id];
                return {id:id,label:label || name || id,glyph:(data.glyphs || {})[id] || ''};
            });
            if (JSON.stringify(next)!==JSON.stringify(outputs)) outputs=next;
        }
        if (!data) connectingOutputs=[];
        if ((wasChanging && (!data || data.error)) || waiting.some(function(id) {
            return !device.outputPending(id) && !device.outputChecked(id);
        })) audioFailed({});
    }
    property Timer audioResult: Timer {
        property double deadline
        interval:180; repeat:false
        onTriggered: {
            var token=device.audioRequest;
            var req=new XMLHttpRequest();
            req.onreadystatechange=function(){
                if (req.readyState!==XMLHttpRequest.DONE || token!==device.audioRequest) return;
                var value=null;
                try { value=JSON.parse(req.responseText); } catch(e) {}
                if (value && value.token===token) device.endAudio(value);
                else if (Date.now()<audioResult.deadline) audioResult.restart();
                else device.endAudio(null);
            };
            req.open('GET','file:///var/lib/tvos-suite/audio-outputs.json'); req.send();
        }
    }
    // Opening Control Center already requests a snapshot. Reuse that result
    // on a quick drill-down without sending a second round of webOS calls.
    onAudioPickerOpenChanged: if (audioPickerOpen && (!outputs.length || Math.abs(Date.now()-audioReadAt)>=1000)) refreshAudio()
    onWatchingAudioChanged: if (watchingAudio) refreshAudio()
    property var network: ({ known:false })
    property int networkRequest: 0
    property int timerRequest: 0
    property var durations: []
    property int minutes: 0
    property double deadline: 0
    property double now: Date.now()
    property bool saving: false
    property bool nativeClock: false
    signal saved(int duration)
    signal failed(var result)
    readonly property int seconds: deadline ? Math.max(0,Math.ceil((deadline-now)/1000)) : 0
    readonly property bool endingSoon: minutes > 0 && seconds > 0 && seconds <= 20
    // Outside Control Center wake once, then verify the TV's remaining time.
    // A timer may have been changed in system settings while we were away.
    property Timer reminder: Timer {
        running: !device.watchingTimer && device.seconds > 20
        interval: Math.max(1, device.deadline - device.now - 20000)
        onTriggered: device.refreshTimer()
    }
    readonly property string timerText: minutes && deadline ? formatTime(seconds) : Ui.text(minutes ? 'Timer Active' : 'Sleep Timer')
    readonly property string settingsUri: 'luna://com.webos.settingsservice/'
    function formatTime(seconds) {
        function pad(n) { return n < 10 ? '0'+n : String(n); }
        var h=Math.floor(seconds/3600), m=Math.floor(seconds/60)%60;
        return (h ? h+':'+pad(m) : String(m))+':'+pad(seconds%60);
    }
    function refreshNetwork() {
        if (!transport) return;
        var seq=++networkRequest;
        transport.call('luna://com.webos.service.connectionmanager/getStatus',{},function(r) {
            if (seq!==networkRequest) return;
            if (!r || !r.returnValue) { device.network={known:false}; return; }
            device.transport.call('luna://com.webos.service.connectionmanager/getinfo',{},function(info) {
                if (seq!==networkRequest) return;
                device.transport.readRoutes(function(routes) {
                    if (seq===networkRequest) {
                        var next=Network.status(r,info,routes);
                        if (JSON.stringify(next)!==JSON.stringify(device.network)) device.network=next;
                    }
                });
            });
        });
    }
    function readChoices() {
        transport.call(settingsUri+'getSystemSettingDesc',{category:'time',keys:['sleepTimer']},function(r) {
            var desc=r && r.results && r.results[0];
            var values=desc && desc.values && desc.values.arrayExt;
            if (!values) return;
            var supported=values.filter(function(v){return v.active!==false && v.visible!==false && Number(v.value)>0;})
                                .map(function(v){return Number(v.value);});
            var list=[120,60,30,supported.indexOf(15)>=0 ? 15 : 10].filter(function(m){return supported.indexOf(m)>=0;});
            device.durations=list.length ? list : supported.sort(function(a,b){return b-a;});
        });
    }
    readonly property string sleepUri: 'luna://com.webos.service.tvReservationAgent/timer/sleep/'
    function refreshTimer() {
        if (!transport || saving) return;
        var seq=++timerRequest;
        transport.call(sleepUri+'getRemainTime',{},function(r) {
            if (seq!==timerRequest || !r || !r.returnValue) return;
            var remaining=Math.max(0,(Number(r.sleepTimeMinute)||0)*60+(Number(r.sleepTimeSecond)||0));
            var record=Store.get('sleepTimerDeadline',{});
            var checkedAt=Date.now();
            if (remaining) {
                var end=checkedAt+remaining*1000;
                var previousEnd=device.deadline;
                if (!device.deadline || Math.abs(end-device.deadline)>1500) device.deadline=end;
                var same=Math.abs(end-(record.end||0))<2500;
                device.minutes=same ? record.minutes : Math.max(Math.ceil(remaining/60),
                    device.nativeClock && Math.abs(end-previousEnd)<1500 ? device.minutes : 0);
            } else {
                device.minutes=0; device.deadline=0;
                if (record.end) Store.set('sleepTimerDeadline',{});
            }
            device.now=checkedAt;
            device.nativeClock=true;
        });
    }
    function setTimer(value) {
        if (saving || !transport || (value!==0 && durations.indexOf(value)<0)) return;
        ++timerRequest; saving=true;
        transport.call(sleepUri+'add',{sleepTimeMinute:value},function(r) {
            device.saving=false;
            if (!r || !r.returnValue) { device.failed(r); return; }
            device.now=Date.now(); device.minutes=value; device.deadline=value ? device.now+value*60000 : 0;
            Store.set('sleepTimerDeadline',value ? {minutes:value,end:device.deadline} : {});
            device.saved(value);
            device.refreshTimer();
        });
    }
    onWatchingNetworkChanged: if (watchingNetwork) refreshNetwork()
    onWatchingTimerChanged: if (watchingTimer && transport) { readChoices(); refreshTimer(); }
    property Timer poll: Timer {
        interval:device.audioPickerOpen && device.outputCount>=2 ? 1100 : 5000; running:device.watchingNetwork || device.watchingTimer || device.audioPickerOpen; repeat:true
        onTriggered: {
            if (device.audioPickerOpen) device.refreshAudio();
            if (device.watchingNetwork) device.refreshNetwork();
            if (device.watchingTimer) device.refreshTimer();
        }
    }
    property Timer ticker: Timer {
        interval:250; repeat:true; running:(device.watchingTimer || device.endingSoon) && device.deadline>0
        onTriggered: device.now=Date.now()
    }
}
