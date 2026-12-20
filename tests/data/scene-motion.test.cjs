const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const m = {};
vm.runInNewContext(fs.readFileSync(require.resolve("../../app/controlcenter/SceneMotion.js"), "utf8"), m);
assert.equal(m.frame({start:0},4000).color,0);
assert.equal(m.frame({start:0},4000).arc,.75);
for (const reply of [110,180,250,284,285,330,450,483,484,500,1300,4999,5000]) {
    const job={start:0,reply,ok:false};
    const stop=m.frame(job,reply).arc;
    assert.ok(stop<=.75 && stop===m.waiting(reply));
    assert.ok(m.frame(job,reply+180).arc<stop);
    for(let ms=0;ms<reply+600;ms+=4) {
        const f=m.frame(job,ms);
        if(f) assert.equal(f.color,0);
    }
    assert.equal(m.frame(job,reply+600),null);
    if(reply===5000) continue;
    job.ok=true;
    job.tintStart=m.tintStart(reply);
    const finish=m.finishTime(reply);
    let last=0, tintedBeforeFull=false;
    for(let ms=0;ms<finish;ms++) {
        const f=m.frame(job,ms);
        if (ms<reply || f.arc<=.75) assert.equal(f.color,0);
        if (f.arc<1 && f.color>.1) tintedBeforeFull=true;
        assert.ok(f.arc>=last && f.arc<=1);
        last=f.arc;
    }
    assert.ok(tintedBeforeFull);
    assert.equal(m.frame(job,finish).arc,1);
    assert.equal(m.frame(job,finish+130).opacity,1);
    assert.equal(m.frame(job,finish+2000).color,1);
    assert.equal(m.frame(job,finish+2150).color,.5);
    assert.equal(m.frame(job,finish+2300),null);
    for (const t of [18,284,484,reply,finish-m.tailBrake(reply),finish]) {
        const h=.01;
        const pos=i=>m.frame(job,t+i*h).arc;
        const accel=i=>(pos(i+1)-2*pos(i)+pos(i-1))/(h*h);
        assert.ok(Math.abs(accel(1)-accel(-1))<1e-6);
    }
}
console.log("PASS: continuous acceleration, gated tint, two-second hold, rollback and timeout");

assert.equal(m.finishTime(80),534);
assert.equal(m.finishTime(1500)-1500,360);
for(let t=20;t<=484;t+=4)
    assert.ok(Math.abs(m.successArc(t,110)-(t-9)/500)<1e-8);
for(let delay=110;delay<=550;delay+=2) {
    let prev=0;
    for(let ms=delay;ms<m.finishTime(delay);ms++) {
        const pos=m.successArc(ms,delay);
        assert.ok(pos>=prev && pos<=1);
        prev=pos;
    }
}
