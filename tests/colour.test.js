// Colour.js under Node (SPEC §4 v0.7, criterion 2). Run by tests/test_colour.py.
const fs = require("fs"), path = require("path"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "Colour.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const module_ = { exports: {} }
new Function("module", src)(module_)
const C = module_.exports

const tests = {
  "hex: six digits, any case, # optional": () => {
    assert.strictEqual(C.parseHex("#C050FF"), "#c050ff")
    assert.strictEqual(C.parseHex("c050ff"), "#c050ff")
    assert.strictEqual(C.parseHex("  #c050ff \n"), "#c050ff")
  },
  "hex: three digits expand": () => assert.strictEqual(C.parseHex("#f80"), "#ff8800"),
  "hex: anything else is refused": () => {
    for (const bad of ["", "#", "#c050f", "#c050fff", "#gggggg", "red", "rgb(1,2,3)", "#c050ff; rm -rf ~", "<b>#fff</b>", null, undefined, 42])
      assert.strictEqual(C.parseHex(bad), "", String(bad))
  },
  "stored: exactly #rrggbb or nothing": () => {
    assert.strictEqual(C.stored("#C050FF"), "#c050ff")
    for (const bad of ["c050ff", "#fff", "", null, undefined, true, "#c050ff "]) assert.strictEqual(C.stored(bad), "", String(bad))
  },
  "picker: last line, validated": () => {
    assert.strictEqual(C.fromPicker("#C050FF\n"), "#c050ff")
    assert.strictEqual(C.fromPicker("[LOG] something\n#00FF7F"), "#00ff7f")
  },
  "picker: cancel or junk gives nothing": () => {
    for (const bad of ["", "\n", "[ERR] could not connect", "rgb(1, 2, 3)", "#zzzzzz"]) assert.strictEqual(C.fromPicker(bad), "", bad)
  },
  "hue/sat: primaries and white": () => {
    assert.strictEqual(C.fromHueSat(0, 1), "#ff0000")
    assert.strictEqual(C.fromHueSat(1 / 3, 1), "#00ff00")
    assert.strictEqual(C.fromHueSat(2 / 3, 1), "#0000ff")
    assert.strictEqual(C.fromHueSat(0.5, 0), "#ffffff")
    assert.strictEqual(C.fromHueSat(1, 1), "#ff0000")
  },
  "hue/sat: round trip": () => {
    for (const c of ["#ff0000", "#c050ff", "#00ff7f", "#ffffff", "#80c0ff"]) {
      const hs = C.toHueSat(c)
      const back = C.fromHueSat(hs.hue, hs.sat)
      const diff = [1, 3, 5].map(i => Math.abs(parseInt(back.substr(i, 2), 16) - parseInt(c.substr(i, 2), 16)))
      assert.ok(Math.max(...diff) <= 1, c + " -> " + back)
    }
  },
  "toHueSat: bad input is a safe red": () => assert.deepStrictEqual(C.toHueSat("nope"), { hue: 0, sat: 1 }),
}

let failed = 0
for (const [name, fn] of Object.entries(tests)) {
  try { fn(); console.log("ok   " + name) } catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message) }
}
process.exit(failed ? 1 : 0)
