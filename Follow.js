.pragma library

// Theme mode (SPEC §4 v0.8): when the logo should get the theme's accent.
// Pure, for tests/follow.test.js. The service keeps `state`.
//
//   state   { last, pending }   last = accent last seen; pending = to send
//   now     { mode, accent, present }
//
// step() returns { state, write } with write = "#rrggbb" to send, or "".
// One write per accent change; a mouse away gets the latest on return.

function initialState(accent) {
  return { last: accent, pending: "" }
}

function step(state, now) {
  var s = { last: state.last, pending: state.pending }
  if (now.mode !== "theme") return { state: { last: now.accent, pending: "" }, write: "" }
  if (now.accent !== s.last) { s.last = now.accent; s.pending = now.accent }
  if (s.pending !== "" && now.present) {
    var w = s.pending
    s.pending = ""
    return { state: s, write: w }
  }
  return { state: s, write: "" }
}

// A write that failed: send it again next time, unless a newer one waits.
function failed(state, colour) {
  return { last: state.last, pending: state.pending !== "" ? state.pending : colour }
}

if (typeof module !== "undefined") module.exports = { initialState: initialState, step: step, failed: failed }
