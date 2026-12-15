.pragma library

// What the service should announce, decided from one battery reading at a
// time (SPEC §4 v0.5). Pure: no QML, no clock, so tests/alerts.test.js runs
// it under Node. The service keeps `state` between calls.
//
//   state    from initialState(), then whatever step() returned
//   reading  { present, capacity, status, at }   at = ms since epoch
//   settings { threshold, notifyLow, notifyConnection, announceDisconnect }
//
// step() returns { state, events }, events being any of
//   { kind: "low" | "critical", capacity }
//   { kind: "connected", capacity } | { kind: "disconnected" }

var CRITICAL = 5
var REARM_MARGIN = 5        // points above the threshold that re-arm
var HOLD_MS = 10000         // a connection change must last this long

function initialState() {
  return { armedLow: true, armedCritical: true,
           shown: null,          // last announced presence; null = not yet known
           pending: null, pendingSince: 0 }
}

function copy(o) {
  var out = {}
  for (var k in o) out[k] = o[k]
  return out
}

function step(state, reading, settings) {
  var s = copy(state || initialState())
  var events = []
  var threshold = Math.max(CRITICAL + 1, Math.min(90, settings.threshold | 0 || 15))
  var present = !!reading.present && reading.capacity >= 0

  // Connection: announce a change only once it has held HOLD_MS, and never
  // the state found at start.
  if (s.shown === null) {
    s.shown = present
    s.pending = null
  } else if (present === s.shown) {
    s.pending = null
  } else if (s.pending !== present) {
    s.pending = present
    s.pendingSince = reading.at
  } else if (reading.at - s.pendingSince >= HOLD_MS) {
    s.shown = present
    s.pending = null
    if (settings.notifyConnection) {
      if (present) events.push({ kind: "connected", capacity: reading.capacity })
      else if (settings.announceDisconnect) events.push({ kind: "disconnected" })
    }
  }

  if (!present) return { state: s, events: events }

  // Low battery: once per discharge, re-armed by charging or by climbing
  // REARM_MARGIN points above the threshold (so 15, 14, 15, 14 says it once).
  var cap = reading.capacity
  var charging = reading.status === "Charging" || reading.status === "Full"
  if (charging || cap >= threshold + REARM_MARGIN) {
    s.armedLow = true
    s.armedCritical = true
  }
  if (!charging && reading.status === "Discharging") {
    if (cap <= CRITICAL && s.armedCritical) {
      s.armedCritical = false
      s.armedLow = false
      if (settings.notifyLow) events.push({ kind: "critical", capacity: cap })
    } else if (cap <= threshold && s.armedLow) {
      s.armedLow = false
      if (settings.notifyLow) events.push({ kind: "low", capacity: cap })
    }
  }
  return { state: s, events: events }
}

// For Node (tests); QML ignores it.
if (typeof module !== "undefined") module.exports = { initialState: initialState, step: step, CRITICAL: CRITICAL, HOLD_MS: HOLD_MS }
