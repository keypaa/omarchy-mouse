// Battery.js and Follow.js under Node (SPEC §4 v0.8, criterion 2). Run by tests/test_v08.py.
const fs = require("fs"), path = require("path"), assert = require("assert")
function load(f) {
  const src = fs.readFileSync(path.join(__dirname, "..", f), "utf8").replace(/^\.pragma library\s*$/m, "")
  const m = { exports: {} }; new Function("module", src)(m); return m.exports
}
const B = load("Battery.js"), F = load("Follow.js")
const MIN = 60000
// readings: [[minute, capacity, status], ...], recorded as the service would
function run(rows, present = true, samples = []) {
  let s = samples
  rows.forEach(([t, c, st]) => { s = B.record(s, { at: t * MIN, capacity: c, status: st || "Discharging", present }) })
  return s
}
const every = (from, to, step, cap, st) => { const r = []; for (let t = from; t <= to; t += step) r.push([t, cap(t), st]); return r }

const tests = {
  "the G Pro case: 1 point in an hour is enough": () => {
    const e = B.estimate(run(every(0, 60, 1, t => (t < 30 ? 95 : 94))))
    assert.ok(e && e.kind === "left", JSON.stringify(e))
    assert.ok(e.minutes > 3000 && e.minutes < 14 * 1440, String(e.minutes))   // days, not hidden
  },
  "under an hour, or no drop: nothing": () => {
    assert.strictEqual(B.estimate(run(every(0, 50, 1, t => (t < 25 ? 95 : 94)))), null)
    assert.strictEqual(B.estimate(run(every(0, 120, 1, () => 94))), null)
    assert.strictEqual(B.estimate([]), null)
  },
  "a least-squares fit, not first and last": () => {
    // 1 point per 10 min, with a spurious +2 bump in the middle
    const e = B.estimate(run(every(0, 120, 5, t => 80 - Math.floor(t / 10) + (t === 60 ? 2 : 0))))
    assert.ok(Math.abs(e.minutes - 680) < 80, String(e.minutes))   // ~68% left at 0.1/min
  },
  "settle after a real unplug only": () => {
    // charged to 100, unplugged: reads 100 then falls fast to 96 in 15 min, then 1 per 10 min
    const rows = [[0, 99, "Charging"], [5, 100, "Full"],
                  ...every(10, 25, 1, t => 100 - Math.floor((t - 10) * 4 / 15)),
                  ...every(26, 100, 1, t => 96 - Math.floor((t - 26) / 10))]
    const e = B.estimate(run(rows))
    assert.ok(e && e.minutes > 700, JSON.stringify(e))   // ~89% at 0.1/min, not the fake fast start
  },
  "no settle after a restart: the run starts at once": () => {
    // first reading ever is already discharging (a shell restart): 61 min, 1 point
    const e = B.estimate(run(every(0, 61, 1, t => (t < 40 ? 94 : 93))))
    assert.ok(e, "expected an estimate")
  },
  "a restart in the middle keeps the run (readings from the file)": () => {
    const before = run(every(0, 40, 1, t => (t < 30 ? 95 : 94)))
    const reloaded = B.load(JSON.parse(JSON.stringify(before)))
    const after = run(every(45, 65, 1, () => 94), true, reloaded)
    assert.ok(B.estimate(after), "estimate after a reload")
  },
  "load drops junk and sorts": () => {
    const l = B.load([{ at: 5, capacity: 50, status: "Discharging", present: true }, null, { at: "x" }, { at: 1, capacity: 51, status: "Discharging", present: 1 }, "nope"])
    assert.deepStrictEqual(l.map(s => s.at), [1, 5])
    assert.deepStrictEqual(B.load("nope"), [])
  },
  "record: only news, or every 10 min; keeps 24 h": () => {
    let s = run([[0, 90], [1, 90], [2, 90]])
    assert.strictEqual(s.length, 1)
    s = run([[10, 90]], true, s)
    assert.strictEqual(s.length, 2)
    s = run([[11, 89]], true, s)
    assert.strictEqual(s.length, 3)
    const long = run(every(0, 30 * 60, 10, () => 90))
    assert.ok(long[long.length - 1].at - long[0].at <= 24 * 60 * MIN)
  },
  "charging: 15 min and 2 points": () => {
    assert.strictEqual(B.estimate(run(every(0, 10, 1, t => 50 + Math.floor(t / 2), "Charging"))), null)
    const e = B.estimate(run(every(0, 20, 1, t => 50 + Math.floor(t / 2), "Charging")))
    assert.strictEqual(e.kind, "full")
    assert.ok(Math.abs(e.minutes - 80) < 10, String(e.minutes))   // 60% at 0.5/min
  },
  "a status flip starts a new run": () => {
    const rows = [...every(0, 120, 5, t => 80 - Math.floor(t / 10)), [125, 68, "Charging"], [130, 70, "Charging"]]
    assert.strictEqual(B.estimate(run(rows)), null)
  },
  "full, absent: nothing": () => {
    assert.strictEqual(B.estimate(run(every(0, 120, 5, () => 100, "Full"))), null)
    assert.strictEqual(B.estimate(run(every(0, 120, 5, t => 90 - Math.floor(t / 10)), false)), null)
  },
  "over 14 days: nothing": () => {
    // 1 point in 23 h at 99%: ~95 days
    const rows = every(0, 23 * 60, 30, t => (t < 23 * 60 ? 100 : 99))
    assert.strictEqual(B.estimate(run(rows)), null)
  },
  "short forms": () => {
    assert.deepStrictEqual(B.rounded(42), { unit: "min", value: 40 })
    assert.deepStrictEqual(B.rounded(2), { unit: "min", value: 5 })
    assert.deepStrictEqual(B.rounded(845), { unit: "h", value: 14 })
    assert.deepStrictEqual(B.rounded(47 * 60), { unit: "h", value: 47 })
    assert.deepStrictEqual(B.rounded(94 * 60), { unit: "d", value: 4 })
  },
  "absences don't end a run, and time away isn't counted": () => {
    // 1 point per 40 min of use, with a 2 h absence in the middle
    const rows = [...every(0, 40, 5, t => 90 - Math.floor(t / 40))]
    let s = run(rows)
    s = B.record(s, { at: 45 * MIN, capacity: -1, status: "", present: false })
    s = run(every(165, 205, 5, t => 89 - Math.floor((t - 165) / 40)), true, s)
    const e = B.estimate(s)
    assert.ok(e, "expected an estimate across the absence")
    // ~85 min of use, 2 points: about 0.024/min -> ~3700 min, not stretched by the 2 h away
    assert.ok(e.minutes > 2500 && e.minutes < 5500, String(e.minutes))
  },
  "a rise across an absence starts a new run": () => {
    let s = run(every(0, 70, 5, t => 80 - Math.floor(t / 30)))
    s = B.record(s, { at: 75 * MIN, capacity: -1, status: "", present: false })
    s = run(every(200, 230, 5, () => 95), true, s)   // charged elsewhere, back at 95
    assert.strictEqual(B.estimate(s), null)          // the new run is only 30 min
  },
  "not here now: nothing": () => {
    let s = run(every(0, 90, 5, t => 90 - Math.floor(t / 30)))
    s = B.record(s, { at: 95 * MIN, capacity: -1, status: "", present: false })
    assert.strictEqual(B.estimate(s), null)
  },
  "the user's readings of 2026-12-16 give an estimate": () => {
    const fx = JSON.parse(fs.readFileSync(path.join(__dirname, "fixtures", "readings-2026-12-16.json"), "utf8"))
    const e = B.estimate(B.load(fx.readings))
    assert.ok(e && e.kind === "left", JSON.stringify(e))
    assert.ok(e.minutes > 90 * 60 && e.minutes < 130 * 60, String(e.minutes))
  },
  "follow: mode off never writes": () => {
    let s = F.initialState("#111111")
    let r = F.step(s, { mode: "", accent: "#222222", present: true })
    assert.strictEqual(r.write, "")
    r = F.step(r.state, { mode: "theme", accent: "#222222", present: true })   // turning it on isn't a change
    assert.strictEqual(r.write, "")
  },
  "follow: a change writes once": () => {
    let r = F.step(F.initialState("#111111"), { mode: "theme", accent: "#222222", present: true })
    assert.strictEqual(r.write, "#222222")
    r = F.step(r.state, { mode: "theme", accent: "#222222", present: true })
    assert.strictEqual(r.write, "")
  },
  "follow: mouse away gets the latest on return": () => {
    let r = F.step(F.initialState("#111111"), { mode: "theme", accent: "#222222", present: false })
    assert.strictEqual(r.write, "")
    r = F.step(r.state, { mode: "theme", accent: "#333333", present: false })
    assert.strictEqual(r.write, "")
    r = F.step(r.state, { mode: "theme", accent: "#333333", present: true })
    assert.strictEqual(r.write, "#333333")
    r = F.step(r.state, { mode: "theme", accent: "#333333", present: true })
    assert.strictEqual(r.write, "")
  },
  "follow: leaving the mode drops what waits": () => {
    let r = F.step(F.initialState("#111111"), { mode: "theme", accent: "#222222", present: false })
    r = F.step(r.state, { mode: "", accent: "#222222", present: true })
    assert.strictEqual(r.write, "")
    r = F.step(r.state, { mode: "theme", accent: "#222222", present: true })
    assert.strictEqual(r.write, "")
  },
  "follow: a failed write is retried, a newer one wins": () => {
    let s = F.failed({ last: "#222222", pending: "" }, "#222222")
    assert.strictEqual(F.step(s, { mode: "theme", accent: "#222222", present: true }).write, "#222222")
    s = F.failed({ last: "#333333", pending: "#333333" }, "#222222")
    assert.strictEqual(F.step(s, { mode: "theme", accent: "#333333", present: true }).write, "#333333")
  },
}
let failed = 0
for (const [name, fn] of Object.entries(tests)) {
  try { fn(); console.log("ok   " + name) } catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message) }
}
process.exit(failed ? 1 : 0)
