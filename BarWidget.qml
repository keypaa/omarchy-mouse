import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Colour.js" as Colour
import "Battery.js" as Estimate

// The mouse's battery, read from the files the kernel's logitech-hidpp
// driver keeps in /sys/class/power_supply/hidpp_battery_N/ (v0.0), and a
// popup with what the mouse says about itself over HID++ (v0.1), from
// `bin/mouse info --json`. That process runs only when the popup opens.
BarWidget {
  id: root
  moduleName: "keypaa.mouse"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // What the widget shows, from MouseBattery; a preview sets them instead.
  property bool present: battery.present
  property int capacity: battery.capacity
  property string batteryStatus: battery.batteryStatus
  property real voltage: battery.voltage
  property string model: battery.model

  // Off in previews (--set live=false ...), so set values stay as given.
  property bool live: true

  // Popup. On open: `mouse status` (v0.2); if something is missing, the
  // setup checklist, else `mouse info` (v0.1). Kept until the mouse reconnects.
  property bool popupOpen: false
  property string infoState: "loading"   // loading|ok|setup|settingup|asleep|nomouse|error
  property var info: ({})
  property var setupStatus: ({})
  property string infoError: ""
  property string setupError: ""
  property bool infoFetched: false
  property bool setupCopied: false

  function close() { popupOpen = false }

  function localPath(relative) {
    return decodeURIComponent(Qt.resolvedUrl(relative).toString().replace(/^file:\/\//, ""))
  }

  readonly property string mouseBin: localPath("bin/mouse")
  // The fallback for when no password dialog can show: a terminal line.
  readonly property string setupCommand: "'" + mouseBin + "' setup --sudo"

  onPresentChanged: if (present) infoFetched = false

  function parseJson(output) {
    try {
      var data = JSON.parse(String(output || ""))
      return data && typeof data === "object" ? data : null
    } catch (e) { return null }
  }

  // Setup status is asked on every open: it changes outside the popup
  // (`mouse uninstall`, a new rule). Only the mouse's details are cached.
  property bool infoForce: false

  function fetchInfo(force) {
    if (!root.live || statusProcess.running || infoProcess.running || setupProcess.running) return
    root.infoForce = !!force
    if (!root.infoFetched) root.infoState = "loading"
    statusProcess.running = true
  }

  function applyStatus(output) {
    var data = parseJson(output)
    if (!data) {
      root.infoState = "error"
      root.infoError = "no answer from bin/mouse status"
      return
    }
    root.setupStatus = data
    if (!data.ready) {
      root.infoState = "setup"
      return
    }
    if (root.infoFetched && !root.infoForce) {
      root.infoState = "ok"
      root.readDpi()   // details stay cached; DPI moves with the mouse's button
      return
    }
    infoProcess.running = true
    infoTimeout.restart()
  }

  function applyInfo(output) {
    infoTimeout.stop()
    var data = parseJson(output)
    if (!data) {
      root.infoState = "error"
      root.infoError = "no answer from bin/mouse info"
      return
    }
    if (data.error !== undefined) {
      root.infoState = ({ 2: "nomouse", 3: "setup", 4: "asleep" })[data.error] || "error"
      root.infoError = String(data.message || "").slice(0, 200)
      root.infoFetched = false
      return
    }
    root.info = data
    root.infoState = "ok"
    root.infoFetched = true
    root.setupError = ""
  }

  // DPI (v0.3): the card asks, the widget writes once the user pauses, so
  // stepping through values sends one write, not one per step.
  property int pendingDpi: 0
  property string dpiError: ""

  function requestDpi(value) {
    root.dpiError = ""
    root.pendingDpi = value
    dpiDebounce.restart()
  }

  function applyDpi(output) {
    var data = parseJson(output)
    var wanted = root.pendingDpi
    if (data && data.current !== undefined && data.error === undefined) {
      var next = JSON.parse(JSON.stringify(root.info))
      if (next.dpi) next.dpi.current = data.current
      root.info = next
    } else {
      root.dpiError = data && data.message ? String(data.message).slice(0, 200) : "no answer from bin/mouse dpi"
    }
    // A newer value asked for while this one was being written goes next.
    if (dpiProcess.sentValue !== wanted) dpiDebounce.restart()
    else root.pendingDpi = 0
  }

  // v0.5.1: the DPI button under the mouse changes the DPI without telling
  // us, so re-read it when the popup opens and every 2 s while it's open.
  // Never over a choice still waiting to be written.
  function readDpi() {
    if (!root.live || !root.popupOpen || root.infoState !== "ok") return
    if (statusProcess.running || infoProcess.running || setupProcess.running) return
    if (dpiProcess.running || dpiDebounce.running || root.pendingDpi > 0 || dpiReadProcess.running) return
    dpiReadProcess.running = true
  }

  function applyDpiRead(output) {
    var data = parseJson(output)
    if (!data || data.error !== undefined || data.current === undefined) return
    if (dpiProcess.running || dpiDebounce.running || root.pendingDpi > 0) return
    if (!root.info || !root.info.dpi) return
    var next = JSON.parse(JSON.stringify(root.info))
    next.dpi = data
    root.info = next
  }

  Process {
    id: dpiReadProcess
    running: false
    command: ["python3", "-I", "-B", root.mouseBin, "dpi", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyDpiRead(text)
    }
  }

  Timer {
    interval: 2000
    repeat: true
    running: root.live && root.popupOpen && root.infoState === "ok"
    onTriggered: root.readDpi()
  }

  Timer {
    id: dpiDebounce
    interval: 400
    onTriggered: {
      if (!root.live || root.pendingDpi <= 0) return
      if (dpiProcess.running) { restart(); return }
      dpiProcess.sentValue = root.pendingDpi
      dpiProcess.running = true
    }
  }

  Process {
    id: dpiProcess
    property int sentValue: 0
    running: false
    command: ["python3", "-I", "-B", root.mouseBin, "dpi", "set", String(sentValue), "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyDpi(text)
    }
  }

  // Lighting (v0.4): one click, one write.
  property var ledNow: null
  property string ledColour: ""
  property string ledError: ""

  // keepMode: a Theme-mode write; any other lighting choice leaves the mode.
  function requestLed(effect, colour, keepMode) {
    if (!root.live || ledProcess.running) return false
    if (!keepMode && root.themeMode) root.saveSetting("lightingMode", "")
    root.ledError = ""
    if (colour !== "") root.ledColour = colour
    var cmd = ["python3", "-I", "-B", root.mouseBin, "led", "set", effect]
    if (colour !== "") cmd.push(colour)
    cmd.push("--json")
    ledProcess.command = cmd
    ledProcess.running = true
    return true
  }

  function applyLed(output) {
    var data = parseJson(output)
    if (data && data.effect !== undefined && data.error === undefined) root.ledNow = data
    else root.ledError = data && data.message ? String(data.message).slice(0, 200) : "no answer from bin/mouse led"
  }

  // Your own colour (v0.7). Remembered as customColour on the bar entry;
  // savedColour covers the moment between saving and shell.json reloading.
  property string savedColour: ""
  readonly property string customColour: root.savedColour !== "" ? root.savedColour
    : Colour.stored(root.setting("customColour", ""))

  function saveColour(hex) {
    var c = Colour.stored(hex)
    if (c === "" || !root.live) return
    root.savedColour = c
    root.saveSetting("customColour", c)
  }

  // v0.8: Theme mode. lightingMode "theme" on the bar entry; the service
  // follows theme changes while it's set. savedMode covers the reload gap.
  property string savedMode: "-"
  readonly property bool themeMode: (root.savedMode !== "-" ? root.savedMode : String(root.setting("lightingMode", ""))) === "theme"

  function chooseTheme() {
    if (root.requestLed("fixed", root.hex(Commons.Color.accent), true)) root.saveSetting("lightingMode", "theme")
  }

  function hex(c) {
    function h(x) { var s = Math.round(x * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }

  // Settings writes, one at a time, in order (omarchy bar set, no shell).
  property var settingQueue: []
  function saveSetting(key, value) {
    if (!root.live) return
    if (key === "lightingMode") root.savedMode = value
    root.settingQueue = root.settingQueue.concat([["omarchy", "bar", "set", "keypaa.mouse", key, value]])
    root.nextSetting()
  }
  function nextSetting() {
    if (settingProcess.running || root.settingQueue.length === 0) return
    settingProcess.command = root.settingQueue[0]
    root.settingQueue = root.settingQueue.slice(1)
    settingProcess.running = true
  }

  Process {
    id: settingProcess
    running: false
    onExited: root.nextSetting()
  }

  // v0.9.3: battery time left, from the readings the service keeps in
  // $XDG_STATE_HOME/omarchy-mouse/battery.json (one keeper for all bars).
  property var batterySamples: []
  FileView {
    id: readingsView
    path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") || "") + "/.local/state") + "/omarchy-mouse/battery.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var parsed = null
      try { parsed = JSON.parse(text()) } catch (e) { parsed = null }
      root.batterySamples = Estimate.load(parsed && parsed.readings)
    }
    onLoadFailed: root.batterySamples = []
    onFileChanged: reload()
  }
  // The file may not exist yet when this starts; look again with the battery.
  Connections {
    target: battery
    function onRefreshed() { if (root.live) readingsView.reload() }
  }
  // v0.9.5: what's shown only moves when a new estimate is >15% off.
  property var estimate: null
  onBatterySamplesChanged: root.estimate = Estimate.steady(root.estimate, Estimate.estimate(root.batterySamples))
  // v0.8.1: short, no sentence; the battery glyph says charging or not.
  readonly property string timeText: {
    if (!root.estimate) return ""
    var r = Estimate.rounded(root.estimate.minutes)
    return strings.t(r.unit === "d" ? "time.days" : r.unit === "h" ? "time.hours" : "time.minutes").arg(Commons.I18n.formatNumber(r.value))
  }
  // Which the popup shows, % or time; kept while the shell runs.
  property bool showTime: false


  // hyprpicker's overlay takes the pointer, so the popup closes; it opens
  // again with the picked colour in the picker. Cancelling just ends.
  function runEyedropper() {
    if (!root.live || eyedropperProcess.running) return
    eyedropperProcess.running = true
  }

  Process {
    id: eyedropperProcess
    running: false
    command: ["hyprpicker", "-f", "hex", "-l", "-q"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var c = Colour.fromPicker(text)
        if (c === "") return
        card.takePicked(c)
        root.popupOpen = true
      }
    }
  }

  Process {
    id: ledProcess
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyLed(text)
    }
  }

  function runSetup() {
    if (!root.live || setupProcess.running) return
    root.setupError = ""
    root.infoState = "settingup"
    setupProcess.outDone = false
    setupProcess.exitCode = -1
    setupProcess.running = true
  }

  // Exit 0: set up, read the mouse. 5: the dialog was dismissed, back to the
  // checklist as it was. Anything else: the checklist, with the reason.
  function finishSetup() {
    var code = setupProcess.exitCode
    var data = parseJson(setupOut.text)
    if (data) root.setupStatus = data
    if (code === 0) {
      root.infoFetched = false
      root.fetchInfo(true)
      return
    }
    root.infoState = "setup"
    if (code !== 5) {
      var lines = String(setupErr.text || "").trim().split("\n")
      root.setupError = (lines[lines.length - 1] || ("exit " + code)).slice(0, 200)
    }
  }

  Process {
    id: statusProcess
    running: false
    command: ["python3", "-I", "-B", root.mouseBin, "status", "--json", "--no-bar"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
  }

  Process {
    id: infoProcess
    running: false
    command: ["python3", "-I", "-B", root.mouseBin, "info", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyInfo(text)
    }
  }

  Timer {
    id: infoTimeout
    interval: 3000
    onTriggered: {
      if (!infoProcess.running) return
      infoProcess.running = false
      root.infoState = "error"
      root.infoError = "bin/mouse took longer than 3s"
    }
  }

  // No timeout: it waits on the password dialog.
  Process {
    id: setupProcess
    property bool outDone: false
    property int exitCode: -1
    running: false
    command: ["python3", "-I", "-B", root.mouseBin, "setup", "--json"]
    stdout: StdioCollector {
      id: setupOut
      waitForEnd: true
      onStreamFinished: { setupProcess.outDone = true; setupProcess.settle() }
    }
    stderr: StdioCollector { id: setupErr; waitForEnd: true }
    onExited: function(code) { setupProcess.exitCode = code; setupProcess.settle() }
    function settle() { if (outDone && exitCode !== -1) root.finishSetup() }
  }

  Process {
    id: copyProcess
    running: false
    command: ["wl-copy", "--", root.setupCommand]
    onExited: function(exitCode) { root.setupCopied = exitCode === 0 }
  }

  // `omarchy bar set` stores "false" (text) unless given --json; take both.
  function flag(value, fallback) {
    if (value === false || value === "false") return false
    if (value === true || value === "true") return true
    return fallback
  }

  readonly property int lowThreshold: {
    var t = parseInt(root.setting("lowThreshold", 15), 10)
    return isNaN(t) ? 15 : t
  }
  // Read by the service too (v0.5); shown in the popup.
  readonly property bool notifyLow: root.flag(root.setting("notifyLow", true), true)
  // omarchy bar set keypaa.mouse showPercent false: icon only; the tooltip
  // still says the percentage. A preview can set it directly.
  property var showPercentOverride: undefined
  readonly property bool showPercent: showPercentOverride !== undefined
    ? !!showPercentOverride : root.flag(root.setting("showPercent", true), true)
  readonly property bool charging: batteryStatus === "Charging" || batteryStatus === "Full"
  readonly property bool low: present && !charging && capacity >= 0 && capacity <= lowThreshold

  readonly property string glyphMouse: "\u{F037D}"     // md-mouse
  readonly property string glyphMouseOff: "\u{F037E}"  // md-mouse_off
  readonly property string glyphCharging: "\u{F140B}"  // md-lightning_bolt

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The battery, read by the component the service shares (v0.5).
  MouseBattery {
    id: battery
    live: root.live
  }

  function statusText() {
    switch (root.batteryStatus) {
      case "Charging": return strings.t("status.charging")
      case "Full": return strings.t("status.full")
      case "Discharging": return strings.t("status.discharging")
      default: return strings.t("status.unknown")
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: !root.present
      ? root.glyphMouseOff
      : root.glyphMouse
        + (root.showPercent ? " " + strings.t("label.percent").arg(Commons.I18n.formatNumber(root.capacity)) : "")
        + (root.charging ? " " + root.glyphCharging : "")
    dimmed: !root.present
    active: root.low
    tooltipText: !root.present
      ? strings.t("tooltip.absent")
      : strings.t("tooltip.present")
          .arg(root.model || strings.t("model.unknown"))
          .arg(Commons.I18n.formatNumber(root.capacity))
          .arg(root.statusText())
          .arg(Commons.I18n.formatNumber(root.voltage, 2))

    onPressed: function(mouseButton) {
      battery.refresh(true)
      if (mouseButton === Qt.RightButton) {
        root.fetchInfo(true)
      } else if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.fetchInfo(false)
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(card.implicitHeight)

    InfoCard {
      id: card
      width: parent.width
      infoState: root.infoState
      info: root.info
      errorText: root.infoError
      fallbackName: root.model
      setupCopied: root.setupCopied
      setupStatus: root.setupStatus
      setupError: root.setupError
      batteryPercent: root.present ? root.capacity : -1
      charging: root.charging
      batteryText: root.present
        ? strings.t("card.battery").arg(Commons.I18n.formatNumber(root.capacity)).arg(root.statusText())
        : strings.t("tooltip.absent")
      onCopySetupRequested: if (!copyProcess.running) copyProcess.running = true
      onSetupRequested: root.runSetup()
      pendingDpi: root.pendingDpi
      dpiBusy: dpiProcess.running
      dpiError: root.dpiError
      onDpiRequested: function(value) { root.requestDpi(value) }
      ledBusy: ledProcess.running
      ledError: root.ledError
      customColour: root.customColour
      eyedropperBusy: eyedropperProcess.running
      onCustomColourSaved: function(colour) { root.saveColour(colour) }
      onEyedropperRequested: root.runEyedropper()
      themeMode: root.themeMode
      onThemeRequested: root.chooseTheme()
      timeText: root.timeText
      showTime: root.showTime
      onTimeToggled: root.showTime = !root.showTime
      ledNow: root.ledNow
      ledColour: root.ledColour
      onLedRequested: function(effect, colour) { root.requestLed(effect, colour) }
    }
  }
}
