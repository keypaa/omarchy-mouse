// Battery.js and Follow.js under Node (SPEC §4 v0.8, criterion 2). Run by tests/test_v08.py.
const fs = require("fs"), path = require("path"), assert = require("assert")
function load(f) {
  const src = fs.readFileSync(path.join(__dirname, "..", f), "utf8").replace(/^\.pragma library\s*$/m, "")
  const m = { exports: {} }; new Function("module", src)(m); return m.exports
}
const B = load("Battery.js"), F = load("Follow.js")
const MIN = 60000
// readings every 5 min: [[minute, capacity, status], ...]
function run(rows, present = true) {
  let s = []
  rows.forEach(([t, c, st]) => { s = B.add(s, { at: t * MIN, capacity: c, status: st || "Discharging", present }) })
  return s
}
const steady = (from, n, cap, perStep, st) => Array.from({ length: n }, (_, i) => [from + i * 5, cap - i * perStep, st])

const tests = {
  "steady drain: 1% per 10 min at 60% is 600 min": () => {
    const rows = Array.from({ length: 13 }, (_, i) => [i * 5, 66 - Math.floor(i / 2), "Discharging"])  // 60 min, 66 -> 60
    const e = B.estimate(run(rows))
    assert.strictEqual(e.kind, "left")
    assert.ok(Math.abs(e.minutes - 600) <= 70, String(e.minutes))
  },
  "too little data: nothing": () => {
    assert.strictEqual(B.estimate(run([[0, 60], [5, 60], [10, 59]])), null)
    assert.strictEqual(B.estimate(run(Array.from({ length: 13 }, (_, i) => [i * 5, 60]))), null)  // no drop
    assert.strictEqual(B.estimate([]), null)
  },
  "the first 15 min after unplugging are ignored": () => {
    // charging, then unplug at 100 with a fake high start: 91 -> 60 in the first 15 min
    const rows = [[0, 80, "Charging"], [5, 85, "Charging"], [10, 91, "Discharging"], [15, 70, "Discharging"], [20, 62, "Discharging"],
                  ...Array.from({ length: 8 }, (_, i) => [25 + i * 5, 60 - Math.floor(i / 2)])]  // 25..60: 60 -> 57
    const e = B.estimate(run(rows))
    assert.ok(e && e.minutes > 300, JSON.stringify(e))   // ~ 57% at 1%/10min, not the fake 91->57 slope
  },
  "charging: full in": () => {
    const rows = Array.from({ length: 7 }, (_, i) => [i * 5, 50 + i * 2, "Charging"])  // 30 min, +12
    const e = B.estimate(run(rows))
    assert.strictEqual(e.kind, "full")
    assert.strictEqual(e.minutes, Math.round((100 - 62) / (12 / 30)))
  },
  "a status flip starts a new run": () => {
    const rows = [...Array.from({ length: 13 }, (_, i) => [i * 5, 70 - i, "Discharging"]), [65, 58, "Charging"], [70, 60, "Charging"]]
    assert.strictEqual(B.estimate(run(rows)), null)
  },
  "full, unknown or absent: nothing": () => {
    assert.strictEqual(B.estimate(run(Array.from({ length: 13 }, (_, i) => [i * 5, 100, "Full"]))), null)
    assert.strictEqual(B.estimate(run(Array.from({ length: 13 }, (_, i) => [i * 5, 60 - i]), false)), null)
  },
  "over 99 h: nothing": () => {
    const rows = Array.from({ length: 13 }, (_, i) => [i * 5, i < 6 ? 99 : 96, "Discharging"])  // 3 in 60 min at 96% = 32 h: fine
    assert.ok(B.estimate(run(rows)))
    const slow = Array.from({ length: 73 }, (_, i) => [i * 5, i < 72 ? 99 : 96, "Discharging"])  // 3 in 6 h at 96% = 192 h
    assert.strictEqual(B.estimate(run(slow)), null)
  },
  "keeps 6 h": () => {
    const s = run(Array.from({ length: 100 }, (_, i) => [i * 5, 90]))
    assert.ok(s[s.length - 1].at - s[0].at <= 6 * 60 * MIN)
  },
  "rounding": () => {
    assert.deepStrictEqual(B.rounded(42), { unit: "min", value: 40 })
    assert.deepStrictEqual(B.rounded(2), { unit: "min", value: 5 })
    assert.deepStrictEqual(B.rounded(845), { unit: "h", value: 14 })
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
