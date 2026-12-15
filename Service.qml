import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Alerts.js" as Alerts
import "Follow.js" as Follow
import "Battery.js" as Readings

// The plugin's service (v0.5): one for the whole shell, however many bars,
// so each event notifies once. It reads the battery like the widget does
// and announces what Alerts.js decides. Reads sysfs and shell.json.
// v0.8: while the user has chosen Theme lighting (lightingMode "theme"),
// it sends the logo the theme's accent when the theme changes, and only
// then (Follow.js). That is its one write to the mouse.
Item {
  id: root
  visible: false

  readonly property string home: Quickshell.env("HOME") || ""

  // Settings live on the widget's bar entry (omarchy bar set keypaa.mouse
  // <key> <value>); read here, never written. Defaults when it isn't on a bar.
  property var settings: ({ threshold: 15, notifyLow: true, notifyConnection: false, lightingMode: "" })

  FileView {
    id: shellJson
    path: root.home + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readSettings(text())
  }

  function readSettings(text) {
    var entry = null
    try {
      var layout = JSON.parse(text).bar.layout
      for (var section in layout) {
        var list = layout[section]
        for (var i = 0; Array.isArray(list) && i < list.length; i++)
          if (list[i] && list[i].id === "keypaa.mouse") { entry = list[i]; break }
        if (entry) break
      }
    } catch (e) {
      return   // half-written file: keep the last good settings
    }
    // `omarchy bar set` stores "false" (text) unless given --json; take both.
    function flag(value, fallback) {
      if (value === false || value === "false") return false
      if (value === true || value === "true") return true
      return fallback
    }
    var t = entry ? parseInt(entry.lowThreshold, 10) : NaN
    root.settings = {
      threshold: isNaN(t) ? 15 : t,
      notifyLow: flag(entry ? entry.notifyLow : undefined, true),
      notifyConnection: flag(entry ? entry.notifyConnection : undefined, false),
      lightingMode: entry && entry.lightingMode === "theme" ? "theme" : ""
    }
    root.follow()
  }

  PersistentProperties {
    id: persisted
    reloadableId: "keypaa.mouse.alerts"
    property string state: ""
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  MouseBattery {
    id: battery
    // Look more often only when a connection change must be timed.
    interval: root.settings.notifyConnection ? 10000 : 60000
    onRefreshed: { root.decide(); root.follow(); root.keepReading() }
  }

  function decide() {
    var state = null
    try { state = persisted.state ? JSON.parse(persisted.state) : null } catch (e) { state = null }
    var result = Alerts.step(state, {
      present: battery.present, capacity: battery.capacity,
      status: battery.batteryStatus, at: Date.now()
    }, {
      threshold: root.settings.threshold, notifyLow: root.settings.notifyLow,
      notifyConnection: root.settings.notifyConnection,
      announceDisconnect: root.announceDisconnect
    })
    persisted.state = JSON.stringify(result.state)
    for (var i = 0; i < result.events.length; i++) root.announce(result.events[i])
  }

  // Battery readings (v0.9.3) -------------------------------------------------
  // The one keeper: recorded on news or every 10 min, 24 h kept, saved for
  // the widgets' time left. Readings only; never the plugin folder.
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/omarchy-mouse"
  property var readings: []
  property bool readingsLoaded: false

  Process {
    id: makeStateDir
    command: ["mkdir", "-p", root.stateDir]
    running: true
    onExited: readingsFile.path = root.stateDir + "/battery.json"
  }

  FileView {
    id: readingsFile
    printErrors: false
    atomicWrites: true
    onLoaded: {
      var parsed = null
      try { parsed = JSON.parse(text()) } catch (e) { parsed = null }
      root.readings = Readings.load(parsed && parsed.readings)
      root.readingsLoaded = true
    }
    onLoadFailed: { root.readings = []; root.readingsLoaded = true }
  }

  function keepReading() {
    if (!root.readingsLoaded) return
    var next = Readings.record(root.readings, {
      at: Date.now(), capacity: battery.capacity, status: battery.batteryStatus, present: battery.present
    })
    if (next === root.readings) return
    root.readings = next
    readingsFile.setText(JSON.stringify({ version: 1, readings: next }) + "\n")
  }

  // Theme mode (v0.8) --------------------------------------------------------
  function localPath(relative) {
    return decodeURIComponent(Qt.resolvedUrl(relative).toString().replace(/^file:\/\//, ""))
  }
  readonly property string mouseBin: localPath("bin/mouse")

  function hex(c) {
    function h(x) { var s = Math.round(x * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }
  readonly property string accent: root.hex(Commons.Color.accent)

  PersistentProperties {
    id: followSaved
    reloadableId: "keypaa.mouse.follow"
    property string state: ""
  }

  // A theme switch can pass through more than one accent; wait for it to settle.
  onAccentChanged: followSettle.restart()
  Timer {
    id: followSettle
    interval: 1500
    onTriggered: root.follow()
  }

  function follow() {
    if (followSettle.running || followProcess.running) return
    var state = null
    try { state = followSaved.state ? JSON.parse(followSaved.state) : null } catch (e) { state = null }
    if (!state) state = Follow.initialState(root.accent)   // a fresh start is not a change
    var r = Follow.step(state, { mode: root.settings.lightingMode, accent: root.accent, present: battery.present })
    followSaved.state = JSON.stringify(r.state)
    if (r.write === "") return
    followProcess.colour = r.write
    followProcess.command = ["python3", "-I", "-B", root.mouseBin, "led", "set", "fixed", r.write, "--json"]
    followProcess.running = true
  }

  Process {
    id: followProcess
    property string colour: ""
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var ok = false
        try { var d = JSON.parse(text); ok = d && d.effect !== undefined && d.error === undefined } catch (e) { ok = false }
        if (!ok) {
          var state = null
          try { state = JSON.parse(followSaved.state) } catch (e2) { state = Follow.initialState(root.accent) }
          followSaved.state = JSON.stringify(Follow.failed(state, followProcess.colour))
        }
      }
    }
  }

  // Decided from the sleep check (SPEC §4 v0.5, step 1).
  // Sleep leaves the entry online; power-off sets online=0 (2026-12-15).
  readonly property bool announceDisconnect: true

  function modelName() {
    return battery.model ? battery.model.trim() : strings.t("model.unknown")
  }

  // One notification slot per kind, so a repeat replaces instead of piling up.
  property var ids: ({})

  function announce(event) {
    var n = root.text(event)
    var cmd = ["omarchy-notification-send", "--app-name", "keypaa.mouse", "-p",
               "-g", n.glyph, "-u", n.urgency]
    if (n.timeout > 0) cmd.push("-t", String(n.timeout))
    else cmd.push("--sticky")
    if (root.ids[n.slot]) cmd.push("-r", String(root.ids[n.slot]))
    if (n.transient) cmd.push("--transient")
    cmd.push(n.headline, n.body)
    var p = sender.createObject(root, { command: cmd, slot: n.slot })
    p.running = true
  }

  function text(event) {
    var name = root.modelName()
    var pct = event.capacity !== undefined ? Commons.I18n.formatNumber(event.capacity) : ""
    switch (event.kind) {
      case "critical": return { slot: "low", glyph: "\u{F10CD}", urgency: "critical", timeout: 0, transient: false,
                                headline: strings.t("notify.criticalTitle"), body: strings.t("notify.criticalBody").arg(name).arg(pct) }
      case "low": return { slot: "low", glyph: "\u{F0083}", urgency: "normal", timeout: 30000, transient: false,
                           headline: strings.t("notify.lowTitle"), body: strings.t("notify.lowBody").arg(name).arg(pct) }
      case "connected": return { slot: "link", glyph: "\u{F037D}", urgency: "low", timeout: 4000, transient: true,
                                 headline: strings.t("notify.connectedTitle"), body: pct !== "" ? strings.t("notify.connectedBody").arg(name).arg(pct) : name }
      default: return { slot: "link", glyph: "\u{F037E}", urgency: "low", timeout: 4000, transient: true,
                        headline: strings.t("notify.disconnectedTitle"), body: name }
    }
  }

  Component {
    id: sender
    Process {
      id: proc
      property string slot: ""
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: {
          var id = parseInt(String(text).trim(), 10)
          if (!isNaN(id)) {
            var next = {}
            for (var k in root.ids) next[k] = root.ids[k]
            next[proc.slot] = id
            root.ids = next
          }
        }
      }
      onExited: destroy()
    }
  }

  // `mouse notify-test <kind>` lands here (omarchy-shell keypaa.mouse
  // notifyTest <kind>): the real path and wording, no battery needed.
  ShellIpc {
    target: "keypaa.mouse"

    function notifyTest(kind: string): string {
      var k = ["low", "critical", "connected", "disconnected"].indexOf(kind) !== -1 ? kind : ""
      if (!k) return "unknown kind: " + kind
      var cap = k === "critical" ? 4 : (k === "low" ? root.settings.threshold : (battery.present ? battery.capacity : 57))
      root.announce({ kind: k, capacity: k === "disconnected" ? undefined : cap })
      return "sent " + k
    }

    function settings(): string {
      return JSON.stringify(root.settings)
    }
  }
}
