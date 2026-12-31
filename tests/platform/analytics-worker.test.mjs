import {DatabaseSync} from "node:sqlite"
import {readFileSync} from "node:fs"
import {gunzipSync} from "node:zlib"
import assert from "node:assert/strict"
import worker from "../../tools/release/analytics-worker/worker.mjs"

const db = new DatabaseSync(":memory:")
db.exec(readFileSync(new URL("../../tools/release/analytics-worker/schema.sql",import.meta.url),"utf8"))
const env = {RATE:{limit:()=>({success:true})},DB:{prepare:q=>({bind:(...args)=>({
  run:()=>db.prepare(q).run(...args.map(x=>x instanceof ArrayBuffer ? new Uint8Array(x) : x))
})})}}
const day = new Date(Date.now()-86400000).toISOString().slice(0,10)
async function submit(id, mode, ...rows) {
  const body = JSON.stringify({day,id:String(id).padStart(32,"0"),mode,rows})
  const request = new Request("https://example.invalid/v1/reports",{method:"POST",body,
    headers:{"content-type":"application/json","content-length":String(Buffer.byteLength(body))}})
  return (await worker.fetch(request,env)).status
}
const issue = {event:"home/stall",durationBucketMs:500,occurrences:4}
assert.equal(await submit(1,"limited",{...issue,time:123}),400)
assert.equal(await submit(1,"limited",{...issue,app:"App"}),400)
assert.equal(await submit(1,"limited",issue),204)
assert.equal(await submit(1,"limited",issue),204)
assert.equal(db.prepare("SELECT reports FROM usage_daily").get().reports,1)
const event = {event:"open",time:123,app:"App"}
assert.equal(await submit(2,"full",event),204)
assert.deepEqual(JSON.parse(gunzipSync(db.prepare("SELECT timeline FROM reports WHERE mode='full'").get().timeline)),[event])
db.exec("UPDATE usage_daily SET reports=1000")
assert.equal(await submit(3,"limited",issue),429)
assert.equal(await submit(1,"limited",issue),204)
db.exec("UPDATE usage_daily SET reports=2,bytes=5000000")
assert.equal(await submit(3,"full",event),429)
assert.equal(db.prepare("SELECT count(*) AS n FROM reports").get().n,2)
db.exec("UPDATE reports SET received=0")
await worker.scheduled(null,env)
assert.equal(db.prepare("SELECT count(*) AS n FROM reports").get().n,0)
db.close()
