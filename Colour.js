.pragma library

// Your own colour (SPEC §4 v0.7). Pure: no QML, so tests/colour.test.js runs
// it under Node. Every colour that leaves here is "#rrggbb", lower case,
// or "" when the input isn't one.

// "#rrggbb" or "#rgb", with or without "#", spaces around allowed.
function parseHex(text) {
  var s = String(text === undefined || text === null ? "" : text).trim().toLowerCase()
  if (s.charAt(0) === "#") s = s.slice(1)
  if (/^[0-9a-f]{3}$/.test(s)) s = s.charAt(0) + s.charAt(0) + s.charAt(1) + s.charAt(1) + s.charAt(2) + s.charAt(2)
  return /^[0-9a-f]{6}$/.test(s) ? "#" + s : ""
}

// A setting read back from shell.json: exactly "#rrggbb", else "".
function stored(value) {
  return typeof value === "string" && /^#[0-9a-fA-F]{6}$/.test(value) ? value.toLowerCase() : ""
}

// hyprpicker -f hex prints the colour on its last line (e.g. "#C050FF");
// cancelling prints nothing. Anything else is ignored.
function fromPicker(output) {
  var lines = String(output || "").trim().split("\n")
  var last = lines[lines.length - 1].trim()
  return /^#[0-9a-fA-F]{6}$/.test(last) ? last.toLowerCase() : ""
}

function hex2(x) {
  var s = Math.round(Math.max(0, Math.min(255, x))).toString(16)
  return s.length < 2 ? "0" + s : s
}

// hue 0..1 around the wheel, sat 0..1 from white to the full hue; value is
// always full: the LED's brightness isn't ours to set here.
function fromHueSat(hue, sat) {
  var h = ((hue % 1) + 1) % 1 * 6, s = Math.max(0, Math.min(1, sat))
  var i = Math.floor(h), f = h - i
  var p = 1 - s, q = 1 - s * f, t = 1 - s * (1 - f)
  var rgb = [[1, t, p], [q, 1, p], [p, 1, t], [p, q, 1], [t, p, 1], [1, p, q]][i % 6]
  return "#" + hex2(rgb[0] * 255) + hex2(rgb[1] * 255) + hex2(rgb[2] * 255)
}

// Back the other way, for where the strips' markers sit. Dark colours keep
// their hue; their darkness isn't shown.
function toHueSat(hex) {
  var c = parseHex(hex)
  if (c === "") return { hue: 0, sat: 1 }
  var r = parseInt(c.slice(1, 3), 16) / 255, g = parseInt(c.slice(3, 5), 16) / 255, b = parseInt(c.slice(5, 7), 16) / 255
  var max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min
  var hue = 0
  if (d > 0) {
    if (max === r) hue = ((g - b) / d) % 6
    else if (max === g) hue = (b - r) / d + 2
    else hue = (r - g) / d + 4
    hue = ((hue / 6) % 1 + 1) % 1
  }
  return { hue: hue, sat: max === 0 ? 0 : d / max }
}

// For Node (tests); QML ignores it.
if (typeof module !== "undefined") module.exports = { parseHex: parseHex, stored: stored, fromPicker: fromPicker, fromHueSat: fromHueSat, toHueSat: toHueSat }
