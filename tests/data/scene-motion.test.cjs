const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const m = {};
vm.runInNewContext(fs.readFileSync(require.resolve("../../app/controlcenter/SceneMotion.js"), "utf8"), m);
// Early and late responses must both settle and release the pending scene.
for (const reply of [110, 1500]) {
    const job = {start: 0, reply, ok: false};
    assert.equal(m.frame(job, reply).color, 0);
    assert.equal(m.frame(job, reply + 600), null);
    job.ok = true;
    job.tintStart = m.tintStart(reply);
    const finish = m.finishTime(reply);
    assert.equal(m.frame(job, finish).arc, 1);
    assert.equal(m.frame(job, finish + 1000).color, 1);
    assert.equal(m.frame(job, finish + 2500), null);
}
