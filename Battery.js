.pragma library

// Battery time left (SPEC §4 v0.8, reworked in v0.9.3). Pure: no QML, so
// tests/battery.test.js runs it under Node. The service keeps the readings
// in a state file; the widgets read them.
//
//   reading { at, capacity, status, present }   at = ms since epoch

var KEEP_MS = 14 * 24 * 3600 * 1000   // v0.9.5: enough for a long-run rate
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

// The runs in present-clock readings: stretches of one mode (charging or
// discharging), ended by another mode or a rise across an absence (it
// charged somewhere while away). Each is { mode, from, to } as indexes,
// `from` past the 15-min settle when the run follows a real unplug.
function runs(samples) {
  var out = [], start = 0
  for (var i = 1; i <= samples.length; i++) {
    var ends = i === samples.length || mode(samples[i]) !== mode(samples[start])
      || (samples[i].gapBefore && samples[i].capacity - samples[i - 1].capacity > 1)
    if (!ends) continue
    var m = mode(samples[start])
    if (m === "charging" || m === "discharging") {
      var from = start
      var before = start > 0 ? mode(samples[start - 1]) : ""
      if (m === "discharging" && (before === "charging" || before === "full"))
        while (from < i && samples[from].at - samples[start].at < SETTLE_MS) from++
      if (from < i) out.push({ mode: m, from: from, to: i - 1 })
    }
    start = i
  }
  return out
}

// v0.9.5: the long-run drain, points per minute of use, over every
// discharging run kept. The %'s bounces and the voltage curve's bends
// average out over days. null until 4 h of use and 4 points.
var LONG_MIN_MINUTES = 4 * 60
var LONG_MIN_POINTS = 4
function longRate(samples) {
  var rs = runs(samples), points = 0, minutes = 0
  for (var i = 0; i < rs.length; i++) {
    if (rs[i].mode !== "discharging") continue
    points += samples[rs[i].from].capacity - samples[rs[i].to].capacity
    minutes += (samples[rs[i].to].at - samples[rs[i].from].at) / 60000
  }
  if (minutes < LONG_MIN_MINUTES || points < LONG_MIN_POINTS) return null
  return points / minutes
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
  var minutes = NaN
  if (m === "discharging") {
    // Only the long-run rate: the current run's fit swung too much (v0.9.5).
    var long = longRate(samples)
    if (!long) return null
    minutes = last.capacity / long
  } else {
    // Charging: the current run's fit (short and steady).
    var rs = runs(samples)
    var r = rs.length ? rs[rs.length - 1] : null
    if (!r || r.mode !== m || r.to !== samples.length - 1) return null
    var run = samples.slice(r.from, r.to + 1)
    if (run.length < 2) return null
    var span = last.at - run[0].at
    var change = m === "discharging" ? run[0].capacity - last.capacity : last.capacity - run[0].capacity
    if (span < NEED[m].spanMs || change < NEED[m].points) return null
    var k = slope(run)
    var perMinute = m === "discharging" ? -k : k
    if (!(perMinute > 0)) return null
    minutes = m === "discharging" ? last.capacity / perMinute : (100 - last.capacity) / perMinute
  }
  if (!(minutes > 0) || minutes > MAX_MINUTES) return null
  return { kind: m === "discharging" ? "left" : "full", minutes: Math.round(minutes) }
}

// v0.9.5: what a popup shows. It keeps `shown` unless `next` differs by
// more than 15%, changes kind, or there was nothing; no estimate clears it.
var STEADY = 0.15
function steady(shown, next) {
  if (!next) return null
  if (!shown || shown.kind !== next.kind) return next
  return Math.abs(next.minutes - shown.minutes) / shown.minutes > STEADY ? next : shown
}

// Rounded for reading: minutes in 5s under 90 min, hours under 48 h, days.
function rounded(minutes) {
  if (minutes < 90) return { unit: "min", value: Math.max(5, Math.round(minutes / 5) * 5) }
  if (minutes < 48 * 60) return { unit: "h", value: Math.round(minutes / 60) }
  return { unit: "d", value: Math.round(minutes / 1440) }
}

if (typeof module !== "undefined") module.exports = { load: load, record: record, estimate: estimate, rounded: rounded, mode: mode, slope: slope, present: present, runs: runs, longRate: longRate, steady: steady }
