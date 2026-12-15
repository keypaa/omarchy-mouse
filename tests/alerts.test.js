// Alerts.js under Node (SPEC §4 v0.5, criterion 4). Run by tests/test_alerts.py.
const fs = require("fs"), path = require("path"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "Alerts.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const module_ = { exports: {} }
new Function("module", src)(module_)
const A = module_.exports

const ON = { threshold: 15, notifyLow: true, notifyConnection: true, announceDisconnect: true }
function run(readings, settings = ON) {
  let state = A.initialState(), out = []
  readings.forEach((r, i) => {
    const res = A.step(state, Object.assign({ at: i * 10000, status: "Discharging", present: true }, r), settings)
    state = res.state
    res.events.forEach(e => out.push(e.kind + (e.capacity !== undefined ? ":" + e.capacity : "")))
  })
  return out
}
const caps = list => list.map(c => ({ capacity: c }))

const tests = {
  "discharge alerts at 15 and 5, once each": () =>
    assert.deepStrictEqual(run(caps([40, 20, 16, 15, 14, 10, 6, 5, 4, 3])), ["low:15", "critical:5"]),
  "flicker around the threshold says it once": () =>
    assert.deepStrictEqual(run(caps([16, 15, 14, 15, 14, 15, 14])), ["low:15"]),
  "charging re-arms": () =>
    assert.deepStrictEqual(run([{ capacity: 14 }, { capacity: 15, status: "Charging" }, { capacity: 14 }]), ["low:14", "low:14"]),
  "climbing 5 above the threshold re-arms": () =>
    assert.deepStrictEqual(run(caps([14, 19, 14, 20, 15])), ["low:14", "low:15"]),
  "already low at start: one alert": () =>
    assert.deepStrictEqual(run(caps([12, 12, 11])), ["low:12"]),
  "jump straight to critical: only critical": () =>
    assert.deepStrictEqual(run(caps([30, 4, 3])), ["critical:4"]),
  "notifyLow false: silent": () =>
    assert.deepStrictEqual(run(caps([20, 14, 5]), Object.assign({}, ON, { notifyLow: false })), []),
  "threshold setting is used": () =>
    assert.deepStrictEqual(run(caps([40, 31, 30]), Object.assign({}, ON, { threshold: 30 })), ["low:30"]),
  "full while plugged: silent": () =>
    assert.deepStrictEqual(run([{ capacity: 3, status: "Charging" }, { capacity: 100, status: "Full" }]), []),
  "unknown capacity: silent": () =>
    assert.deepStrictEqual(run(caps([-1, -1])), []),
  "nothing announced for the state at start": () =>
    assert.deepStrictEqual(run([{ present: false }, { present: false }]), []),
  "connect announced after holding 10 s": () =>
    assert.deepStrictEqual(run([{ present: false }, { capacity: 50 }, { capacity: 50 }]), ["connected:50"]),
  "flicker under 10 s announced as nothing": () =>
    assert.deepStrictEqual(run([{ capacity: 50 }, { present: false }, { capacity: 50 }, { capacity: 50 }]), []),
  "disconnect announced only when allowed": () => {
    const seq = [{ capacity: 50 }, { present: false }, { present: false }]
    assert.deepStrictEqual(run(seq), ["disconnected"])
    assert.deepStrictEqual(run(seq, Object.assign({}, ON, { announceDisconnect: false })), [])
  },
  "notifyConnection false: no toasts": () =>
    assert.deepStrictEqual(run([{ present: false }, { capacity: 50 }, { capacity: 50 }], Object.assign({}, ON, { notifyConnection: false })), []),
}
let failed = 0
for (const [name, fn] of Object.entries(tests)) {
  try { fn(); console.log("ok   " + name) } catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message.split("\n").join("\n     ")) }
}
process.exit(failed ? 1 : 0)
