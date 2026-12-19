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
  "long-run rate: 4 h of use and 4 points": () => {
    // 1 point per 40 min
    const drain = t => 90 - Math.floor(t / 40)
    assert.strictEqual(B.estimate(run(every(0, 200, 5, drain))), null)    // 3h20, 5 pts: too short
    const e = B.estimate(run(every(0, 245, 5, drain)))
    assert.ok(e && e.kind === "left", JSON.stringify(e))
    assert.ok(Math.abs(e.minutes - 84 * 40) < 400, String(e.minutes))       // ~84% at 1/40 per min
    assert.strictEqual(B.estimate(run(every(0, 300, 5, t => 90 - Math.floor(t / 100)))), null)   // 3 pts
  },
  "long-run rate stays put through a curve bend": () => {
    // 1 point/h for 10 h, then 3 points fast (the voltage knee), then 1/h again
    const rows = [...every(0, 600, 10, t => 90 - Math.floor(t / 60)),
                  [620, 79], [640, 78], [660, 77], ...every(670, 790, 10, t => 77 - Math.floor((t - 670) / 60))]
    // what the popup shows: through steady()
    const shown = []
    let s = [], held = null
    rows.forEach(([t, c]) => { s = B.record(s, { at: t * MIN, capacity: c, status: "Discharging", present: true }); held = B.steady(held, B.estimate(s)); if (held) shown.push(held.minutes) })
    assert.ok(Math.max(...shown) / Math.min(...shown) < 1.5, shown.join(","))
  },
  "the settle is left out per run": () => {
    // charged, unplugged: 100 -> 96 in the first 15 min (fake), then 1 per 40 min for 5 h
    const rows = [[0, 99, "Charging"], [5, 100, "Full"],
                  ...every(10, 25, 1, t => 100 - Math.floor((t - 10) * 4 / 15)),
                  ...every(26, 330, 5, t => 96 - Math.floor((t - 26) / 40))]
    const e = B.estimate(run(rows))
    assert.ok(e && e.minutes > 2800, JSON.stringify(e))   // ~89% at 1/40, not the fake fast start
  },
  "earlier runs count, across a charge": () => {
    // yesterday: 3 h, 6 points; charged; today 1.5 h, 2 points: 4.5 h and 8 points in all
    const rows = [...every(0, 180, 10, t => 80 - Math.floor(t / 30)), [190, 80, "Charging"], [230, 100, "Full"],
                  ...every(300, 390, 10, t => 100 - Math.floor((t - 300) / 45))]
    assert.ok(B.estimate(run(rows)), "expected an estimate from both runs")
  },
  "a restart in the middle keeps the history (readings from the file)": () => {
    const before = run(every(0, 150, 5, t => 90 - Math.floor(t / 40)))
    const reloaded = B.load(JSON.parse(JSON.stringify(before)))
    const after = run(every(155, 260, 5, t => 90 - Math.floor(t / 40)), true, reloaded)
    assert.ok(B.estimate(after), "estimate after a reload")
  },
  "steady: holds within 15%, moves past it": () => {
    const a = { kind: "left", minutes: 2400 }
    assert.strictEqual(B.steady(null, a), a)
    assert.strictEqual(B.steady(a, { kind: "left", minutes: 2700 }), a)
    const far = { kind: "left", minutes: 2000 }
    assert.strictEqual(B.steady(a, far), far)
    const full = { kind: "full", minutes: 2500 }
    assert.strictEqual(B.steady(a, full), full)
    assert.strictEqual(B.steady(a, null), null)
  },
  "load drops junk and sorts": () => {
    const l = B.load([{ at: 5, capacity: 50, status: "Discharging", present: true }, null, { at: "x" }, { at: 1, capacity: 51, status: "Discharging", present: 1 }, "nope"])
    assert.deepStrictEqual(l.map(s => s.at), [1, 5])
    assert.deepStrictEqual(B.load("nope"), [])
  },
  "record: only news, or every 10 min; keeps 14 days": () => {
    let s = run([[0, 90], [1, 90], [2, 90]])
    assert.strictEqual(s.length, 1)
    s = run([[10, 90]], true, s)
    assert.strictEqual(s.length, 2)
    s = run([[11, 89]], true, s)
    assert.strictEqual(s.length, 3)
    const long = run(every(0, 20 * 1440, 10, () => 90))
    assert.ok(long[long.length - 1].at - long[0].at <= 14 * 1440 * MIN)
    assert.ok(long[long.length - 1].at - long[0].at > 13 * 1440 * MIN)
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
    // 1 point per 40 min of use: 2.5 h, away 3 h, 2.5 h more
    let s = run(every(0, 150, 5, t => 90 - Math.floor(t / 40)))
    s = B.record(s, { at: 155 * MIN, capacity: -1, status: "", present: false })
    s = run(every(335, 485, 5, t => 87 - Math.floor((t - 335) / 40)), true, s)
    const e = B.estimate(s)
    assert.ok(e, "expected an estimate across the absence")
    // ~5 h of use, ~7 points: 1 per ~43 min -> ~3500 min; the 3 h away would make it ~5000
    assert.ok(e.minutes > 2800 && e.minutes < 4300, String(e.minutes))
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
  "the user's readings, 2026-12-16 then 12-18/19, stay steady": () => {
    const fx = n => JSON.parse(fs.readFileSync(path.join(__dirname, "fixtures", n), "utf8")).readings
    const day1 = fx("readings-2026-12-16.json"), day2 = fx("readings-2026-12-18.json")
    // a day apart, away in between (no charge: 85% then 79%)
    const off = day1[day1.length - 1].at + 24 * 60 * MIN
    const all = B.load([...day1, { at: off - MIN, capacity: -1, status: "", present: false }, ...day2.map(r => ({ ...r, at: r.at + off }))])
    assert.ok(B.estimate(B.load(day1)), "day 1 alone gives an estimate")
    let shown = null
    const seen = []
    all.forEach((r, i) => { shown = B.steady(shown, B.estimate(all.slice(0, i + 1))); if (r.at >= off && shown) seen.push(shown.minutes) })
    assert.ok(seen.length > 10, String(seen.length))
    assert.ok(Math.max(...seen) / Math.min(...seen) < 1.5, seen.join(","))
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
