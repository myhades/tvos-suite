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
    function outputGlyph(id) {
        if (/^(tv_speaker|internal_speaker|tv)$/i.test(id)) return "tv-speakers";
        return /bluetooth|(^|_)bt(_|$)/i.test(id) ? "bluetooth-speaker" : "speaker";
    }
    property bool readingAudio: false
    property bool switchingAudio: false
    property bool watchingAudio: false
    property bool audioPickerOpen: false
    signal audioFailed(var result)
    property string audioRequest: ''
    property bool previewAudio: false
    function refreshAudio() {
        if (!watchingAudio || readingAudio || switchingAudio) return;
        if (previewAudio) { activeOutput='tv_speaker'; outputs=[{id:activeOutput,label:Ui.text('TV Speakers')}]; return; }
        requestAudio('read');
    }
    function chooseOutput(index) {
        var route=outputs[index];
        if (!route || switchingAudio || route.id===activeOutput || previewAudio) return;
        requestAudio(route.id);
    }
    function requestAudio(route) {
        if (!transport) return;
        var token=Date.now()+':'+route+':'+Math.floor(Math.random()*1000000);
        audioRequest=token; switchingAudio=route!=='read'; readingAudio=true;
        audioResult.stop();
        transport.call(settingsUri+'setSystemSettings',{app_id:'com.myhades.tvossuite',category:'tvos-suite',settings:{audioRequest:token}},function(r){
            if (device.audioRequest!==token) return;
            if (!r || !r.returnValue) { device.endAudio(null); return; }
            audioResult.deadline=Date.now()+12000; audioResult.restart();
        });
    }
    function endAudio(data) {
        var wasChanging=switchingAudio;
        audioResult.stop(); readingAudio=false; switchingAudio=false; audioRequest='';
        if (data) {
            activeOutput=data.active || '';
            outputs=Object.keys(data.routes || {}).map(function(id){
                var name=data.routes[id], label=({'tv_speaker':Ui.text('TV Speakers'),'external_arc':name ? name+' (HDMI ARC)' : 'HDMI ARC',
                    'bt_soundbar':name || 'Bluetooth','headphone':Ui.text('Headphones'),'external_optical':Ui.text('Optical')})[id];
                return {id:id,label:label || name || id};
            });
        }
        if (wasChanging && (!data || data.error)) audioFailed({});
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
    onAudioPickerOpenChanged: if (audioPickerOpen && !outputs.length) refreshAudio()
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
            device.now=Date.now();
            if (remaining) {
                var end=device.now+remaining*1000;
                var previousEnd=device.deadline;
                if (!device.deadline || Math.abs(end-device.deadline)>1500) device.deadline=end;
                var same=Math.abs(end-(record.end||0))<2500;
                device.minutes=same ? record.minutes : Math.max(Math.ceil(remaining/60),
                    device.nativeClock && Math.abs(end-previousEnd)<1500 ? device.minutes : 0);
            } else {
                device.minutes=0; device.deadline=0;
                if (record.end) Store.set('sleepTimerDeadline',{});
            }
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
        interval:5000; running:device.watchingNetwork || device.watchingTimer; repeat:true
        onTriggered: {
            if (device.audioPickerOpen) device.refreshAudio();
            if (device.watchingNetwork) device.refreshNetwork();
            if (device.watchingTimer) device.refreshTimer();
        }
    }
    property Timer ticker: Timer {
        interval:250; repeat:true; running:device.watchingTimer && device.deadline>0
        onTriggered: device.now=Date.now()
    }
}
