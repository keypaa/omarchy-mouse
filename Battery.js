.pragma library

// Battery time left (SPEC §4 v0.8). Pure: no QML, so tests/battery.test.js
// runs it under Node. The widget keeps the readings, in memory only.
//
//   sample { at, capacity, status, present }   at = ms since epoch

var KEEP_MS = 6 * 3600 * 1000
var SETTLE_MS = 15 * 60 * 1000      // % reads high just after a charge
var MIN_SPAN_MS = 30 * 60 * 1000
var MIN_POINTS = 3
var MAX_MINUTES = 99 * 60

function mode(s) {
  if (!s.present || s.capacity < 0) return "absent"
  if (s.status === "Charging") return "charging"
  if (s.status === "Discharging" || s.status === "Not charging") return "discharging"
  return "other"   // Full, Unknown: nothing to estimate
}

// A copy with `s` added and anything older than 6 h dropped.
function add(samples, s) {
  var out = []
  for (var i = 0; i < samples.length; i++) if (s.at - samples[i].at <= KEEP_MS) out.push(samples[i])
  out.push({ at: s.at, capacity: s.capacity, status: s.status, present: !!s.present })
  return out
}

// { kind: "left" | "full", minutes } or null.
function estimate(samples) {
  if (!samples.length) return null
  var last = samples[samples.length - 1]
  var m = mode(last)
  if (m !== "charging" && m !== "discharging") return null
  // The current run: back to the last sample in another mode.
  var start = samples.length - 1
  while (start > 0 && mode(samples[start - 1]) === m) start--
  var runStart = samples[start].at
  var from = start
  if (m === "discharging") while (from < samples.length && samples[from].at - runStart < SETTLE_MS) from++
  if (from >= samples.length) return null
  var first = samples[from]
  var span = last.at - first.at
  var change = m === "discharging" ? first.capacity - last.capacity : last.capacity - first.capacity
  if (span < MIN_SPAN_MS || change < MIN_POINTS) return null
  var perMinute = change / (span / 60000)
  var minutes = m === "discharging" ? last.capacity / perMinute : (100 - last.capacity) / perMinute
  if (!(minutes > 0) || minutes > MAX_MINUTES) return null
  return { kind: m === "discharging" ? "left" : "full", minutes: Math.round(minutes) }
}

// Rounded for reading: under 90 min in 5 min steps, else whole hours.
function rounded(minutes) {
  if (minutes < 90) return { unit: "min", value: Math.max(5, Math.round(minutes / 5) * 5) }
  return { unit: "h", value: Math.round(minutes / 60) }
}

if (typeof module !== "undefined") module.exports = { add: add, estimate: estimate, rounded: rounded, mode: mode }
