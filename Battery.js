.pragma library

// Battery time left (SPEC §4 v0.8, reworked in v0.9.3). Pure: no QML, so
// tests/battery.test.js runs it under Node. The service keeps the readings
// in a state file; the widgets read them.
//
//   reading { at, capacity, status, present }   at = ms since epoch

var KEEP_MS = 24 * 3600 * 1000
var EVERY_MS = 10 * 60 * 1000       // a reading at least this often
var SETTLE_MS = 15 * 60 * 1000      // % reads high just after a charge
var MAX_MINUTES = 14 * 24 * 60

var NEED = {
  discharging: { spanMs: 60 * 60 * 1000, points: 1 },
  charging: { spanMs: 15 * 60 * 1000, points: 2 }
}

function mode(s) {
  if (!s || !s.present || s.capacity < 0) return "absent"
  if (s.status === "Charging") return "charging"
  if (s.status === "Discharging" || s.status === "Not charging") return "discharging"
  if (s.status === "Full") return "full"
  return "other"
}

function clean(s) {
  return { at: Number(s.at), capacity: Number(s.capacity), status: String(s.status || ""), present: !!s.present }
}

// Readings from the state file: well-formed ones only, oldest first.
function load(list) {
  if (!Array.isArray(list)) return []
  var out = []
  for (var i = 0; i < list.length; i++) {
    var s = list[i]
    if (s && isFinite(s.at) && isFinite(s.capacity)) out.push(clean(s))
  }
  out.sort(function(a, b) { return a.at - b.at })
  return out
}

// The readings with `s` added if it says something new (%, status, presence)
// or the last one is 10 min old; older than 24 h dropped. Returns the same
// array when nothing changes, so the caller knows not to save.
function record(samples, s) {
  var last = samples.length ? samples[samples.length - 1] : null
  var news = !last || last.capacity !== s.capacity || last.status !== s.status
    || last.present !== !!s.present || s.at - last.at >= EVERY_MS
  if (!news) return samples
  var out = []
  for (var i = 0; i < samples.length; i++) if (s.at - samples[i].at <= KEEP_MS) out.push(samples[i])
  out.push(clean(s))
  return out
}

// Least-squares slope of capacity over time, in points per minute.
function slope(points) {
  var n = points.length, t0 = points[0].at, sx = 0, sy = 0, sxx = 0, sxy = 0
  for (var i = 0; i < n; i++) {
    var x = (points[i].at - t0) / 60000, y = points[i].capacity
    sx += x; sy += y; sxx += x * x; sxy += x * y
  }
  var d = n * sxx - sx * sx
  return d === 0 ? 0 : (n * sxy - sx * sy) / d
}

// The readings while the mouse was there, on a clock that leaves out the
// time it was away (v0.9.4: it sleeps or is switched off every so often).
// An absence counts as 1 minute; `gapBefore` marks the reading after one.
var AWAY_MS = 60 * 1000
function present(samples) {
  var out = [], shift = 0, prev = null, away = false
  for (var i = 0; i < samples.length; i++) {
    var s = samples[i]
    if (mode(s) === "absent") { away = true; continue }
    if (prev && away) shift += Math.max(0, s.at - prev.at - AWAY_MS)
    out.push({ at: s.at - shift, capacity: s.capacity, status: s.status, present: true, gapBefore: !!(prev && away) })
    away = false
    prev = s
  }
  return out
}

// { kind: "left" | "full", minutes } or null. Minutes are of use: time
// away isn't counted.
function estimate(all) {
  if (!all.length || mode(all[all.length - 1]) === "absent") return null   // not here now
  var samples = present(all)
  if (!samples.length) return null
  var last = samples[samples.length - 1]
  var m = mode(last)
  if (m !== "charging" && m !== "discharging") return null
  // The current run: back to another mode, or a rise across an absence
  // (it charged somewhere while away).
  var start = samples.length - 1
  while (start > 0 && mode(samples[start - 1]) === m
         && !(samples[start].gapBefore && samples[start].capacity - samples[start - 1].capacity > 1)) start--
  var from = start
  // Settle only after a real unplug, not after a restart or a wake-up.
  var before = start > 0 ? mode(samples[start - 1]) : ""
  if (m === "discharging" && (before === "charging" || before === "full"))
    while (from < samples.length && samples[from].at - samples[start].at < SETTLE_MS) from++
  var run = samples.slice(from)
  if (run.length < 2) return null
  var span = last.at - run[0].at
  var change = m === "discharging" ? run[0].capacity - last.capacity : last.capacity - run[0].capacity
  if (span < NEED[m].spanMs || change < NEED[m].points) return null
  var k = slope(run)
  var perMinute = m === "discharging" ? -k : k
  if (!(perMinute > 0)) return null
  var minutes = m === "discharging" ? last.capacity / perMinute : (100 - last.capacity) / perMinute
  if (!(minutes > 0) || minutes > MAX_MINUTES) return null
  return { kind: m === "discharging" ? "left" : "full", minutes: Math.round(minutes) }
}

// Rounded for reading: minutes in 5s under 90 min, hours under 48 h, days.
function rounded(minutes) {
  if (minutes < 90) return { unit: "min", value: Math.max(5, Math.round(minutes / 5) * 5) }
  if (minutes < 48 * 60) return { unit: "h", value: Math.round(minutes / 60) }
  return { unit: "d", value: Math.round(minutes / 1440) }
}

if (typeof module !== "undefined") module.exports = { load: load, record: record, estimate: estimate, rounded: rounded, mode: mode, slope: slope, present: present }
