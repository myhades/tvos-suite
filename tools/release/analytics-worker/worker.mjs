// No read route, installation identifier or request logging.
const operations = new Set(["pickerReady", "homePrep", "home", "startupArtwork", "open", "close", "center", "centerExit", "tasks", "tasksExit", "settings", "audio", "sleepTimer", "playback", "screenSaverAssets", "screenSaverRemoval", "externalSaverStart", "saverStart", "saverReady", "saverPlaying", "saverStop", "background", "foreground", "iconPack", "noticeShow", "noticeHide", "volumeShow", "volumeHide", "airplayChange", "outputChange", "warmupInterrupted", "warmupReady", "sessionStart", "sessionEnd", "arrangement", "modelReady", "iconsReady", "postersReady", "warmup", "inputDelay", "gestureWait", "centerLoad", "tasksLoad", "settingsLoad", "posterCache", "iconCache", "softwareDownload", "componentDownload", "saverPlayback", "aerialDownload", "airplayConnect", "aerialRemoval", "shellDispatch"])
const reasons = new Set(["timeout", "longFrame", "repeatedDrops", "slowTransition", "slowPreparation", "slowInput", "fallback", "lowFrameRate", "unavailable", "network", "verification", "busy", "cancelled", "storage", "other"])
const numbers = new Set(["time", "uptimeMs", "airplay", "snapshotMs", "ms", "frames", "firstMs", "worstGapMs", "over33", "over50", "over100", "hits", "misses", "rebuilds", "fps", "sourceFrames", "count", "elapsedMs", "loaded", "late"])
const flags = new Set(["external","warmed","media","localAudio","hit","hybrid"])
const buckets = {durationBucketMs:[250,5000], gapBucketMs:[50,1000], slowFrames:[1,5], count:[1,65535]}
const integer = n => Number.isSafeInteger(n) && n >= 0
const record = x => x && typeof x === "object" && !Array.isArray(x)
const matches = (x, re) => typeof x === "string" && re.test(x)

function valid(row, full) {
  if (!record(row) || typeof row.event !== "string") return false
  const {event} = row
  const [op,...parts] = event.split("/")
  const suffix = parts.join("/")
  const normal = operations.has(op) && (["stall","failure"].includes(suffix) ||
    full && ["","icon","free","interrupted","icon/interrupted","free/interrupted"].includes(suffix))
  if (!normal && !["rapidRestart","service","airplayBuffer","resourcePressure"].includes(event)
      && !(full && ["resources","environment"].includes(event))) return false
  if (!full && (!integer(row.occurrences) || !row.occurrences || row.occurrences > 1000000)) return false
  return Object.entries(row).every(([key,v]) => {
    if (key === "event" || (!full && key === "occurrences")) return true
    if (key === "version") return matches(v,/^[0-9.]{1,24}$/)
    if (key === "time" && full) return integer(v)
    if (!full && key === "sdkMajor") return matches(v,/^\d{1,3}$/)
    if (event === "service")
      return key === "service" && ["audio","apps","maintenance","snoopy","home","shell"].includes(v)
          || key === "state" && ["inactive","failed","active"].includes(v)
          || key === "reason" && ["recovered","signal","core-dump","timeout","exit-code","oom-kill","restart"].includes(v)
          || full && key === "restarts" && integer(v)
    if (event === "resourcePressure") return key === "reason" && ["rssMiB","handles","threads"].includes(v)
    if (event === "airplayBuffer") return full
      ? ["underflows","dropped","queueDeviationMs","renderMs","videoDelayMs"].includes(key) && Number.isSafeInteger(v)
      : key === "reason" && ["drop","queueDeviation"].includes(v)
    if (event === "resources") return ["rssMiB","cpuMs","handles","threads"].includes(key) && integer(v)
    if (event === "environment") return ["modelName","sdkVersion","firmwareVersion"].includes(key) && matches(v,/^[a-zA-Z0-9._ -]{1,48}$/)
    if (!normal) return false
    if (key === "reason") return reasons.has(v) || matches(v,/^code-?\d{1,5}$/)
    if (!full) {
      if (!Object.hasOwn(buckets,key)) return false
      const [step,max] = buckets[key]
      return integer(v) && v <= max && v % step === 0
    }
    if (key === "app") return ["open","close"].includes(op) && matches(v,/^[^\x00-\x1f\x7f]{0,96}$/u)
    if (key === "gaps") return Array.isArray(v) && v.length === 6 && v.every(n => integer(n) && n <= 65535)
    return numbers.has(key) && integer(v) || flags.has(key) && typeof v === "boolean"
  })
}

const response = status => new Response(null, {status})
const now = () => Math.floor(Date.now()/1000)
export default {
  async fetch(req, env) {
    if (req.method !== "POST" || new URL(req.url).pathname !== "/v1/reports") return response(404)
    if (!(await env.RATE.limit({key:req.headers.get("cf-connecting-ip") || "unknown"})).success) return response(429)
    if (req.headers.get("content-type") !== "application/json" || req.headers.has("content-encoding")) return response(415)
    const size = Number(req.headers.get("content-length"))
    if (!(size > 0 && size <= 131072)) return response(413)
    let data
    try { data = await req.json() } catch { return response(400) }
    if (!record(data) || Object.keys(data).length !== 4) return response(400)
    const {id, day, mode, rows} = data
    const age = typeof day === "string" ? Date.now() - Date.parse(day) : NaN
    const full = mode === "full"
    if (!matches(id,/^[a-f0-9]{32}$/) || !matches(day,/^\d{4}-\d\d-\d\d$/) ||
        !(age >= 0 && age < 9*86400000) || new Date(day).toISOString().slice(0,10) !== day ||
        (!full && mode !== "limited") || !Array.isArray(rows) || !rows.length || rows.length > 1024 ||
        !rows.every(row => row?.event === "firstRun"
          ? rows.length === 1 && Object.keys(row).every(k => k === "event" ||
              k === "version" && matches(row.version,/^[0-9.]{1,24}$/))
          : valid(row,full))) return response(400)
    const counts = Object.create(null)
    for (const row of rows) counts[row.event] = (counts[row.event] || 0) + (row.occurrences || 1)
    const summary = JSON.stringify(full ? {counts, version:rows[0].version} : {counts, rows})
    const timeline = full ? await new Response(new Response(JSON.stringify(rows)).body
      .pipeThrough(new CompressionStream("gzip"))).arrayBuffer() : null
    try {
      await env.DB.prepare("INSERT INTO reports VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING")
        .bind(id,now(),day,mode,summary,timeline).run()
      return response(204)
    } catch (error) {
      return response(/CHECK constraint failed/.test(error.message) ? 429 : 503)
    }
  },
  async scheduled(_, env) {
    await env.DB.prepare("DELETE FROM reports WHERE received <= ?").bind(now()-30*86400+3600).run()
    await env.DB.prepare("DELETE FROM usage_daily WHERE day < ?").bind(Math.floor(now()/86400)-30).run()
  }
}
