import QtQuick
import Qt.labs.folderlistmodel
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The mouse's battery, read from the files the kernel's logitech-hidpp
// driver keeps in /sys/class/power_supply/hidpp_battery_N/ (v0.0), and a
// popup with what the mouse says about itself over HID++ (v0.1), from
// `bin/mouse info --json`. That process runs only when the popup opens.
BarWidget {
  id: root
  moduleName: "keypaa.mouse"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // What the widget shows. refresh() fills these; a preview can set them.
  property bool present: false
  property int capacity: -1
  property string batteryStatus: ""
  property real voltage: 0
  property string model: ""

  // Off in previews (--set live=false ...), so set values stay as given.
  property bool live: true

  // The power_supply entry in use, like /sys/class/power_supply/hidpp_battery_0.
  property string batteryPath: ""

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

  function requestLed(effect, colour) {
    if (!root.live || ledProcess.running) return
    root.ledError = ""
    if (colour !== "") root.ledColour = colour
    var cmd = ["python3", "-I", "-B", root.mouseBin, "led", "set", effect]
    if (colour !== "") cmd.push(colour)
    cmd.push("--json")
    ledProcess.command = cmd
    ledProcess.running = true
  }

  function applyLed(output) {
    var data = parseJson(output)
    if (data && data.effect !== undefined && data.error === undefined) root.ledNow = data
    else root.ledError = data && data.message ? String(data.message).slice(0, 200) : "no answer from bin/mouse led"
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

  readonly property int lowThreshold: root.setting("lowThreshold", 15)
  // omarchy bar set keypaa.mouse showPercent false: icon only; the tooltip
  // still says the percentage. A preview can set it directly.
  property var showPercentOverride: undefined
  readonly property bool showPercent: showPercentOverride !== undefined
    ? !!showPercentOverride : root.setting("showPercent", true) !== false
  readonly property bool charging: batteryStatus === "Charging" || batteryStatus === "Full"
  readonly property bool low: present && !charging && capacity >= 0 && capacity <= lowThreshold

  readonly property string glyphMouse: "\u{F037D}"     // md-mouse
  readonly property string glyphMouseOff: "\u{F037E}"  // md-mouse_off
  readonly property string glyphCharging: "\u{F140B}"  // md-lightning_bolt

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // One small file, read synchronously.
  FileView {
    id: reader
    printErrors: false
    preload: false
    blockAllReads: true
  }

  function readFile(path) {
    reader.path = path
    reader.reload()
    var text = reader.text()
    return text ? String(text).trim() : ""
  }

  // The kernel numbers entries hidpp_battery_0, _1, ... and the number grows
  // each time the receiver is plugged in again, so list them rather than guess.
  FolderListModel {
    id: supplies
    folder: "file:///sys/class/power_supply"
    showFiles: false
    showDirs: true
    showDotAndDotDot: false
    showHidden: false
    onStatusChanged: if (status === FolderListModel.Ready) root.refresh(false)
  }

  function rescan() {
    supplies.folder = ""
    supplies.folder = "file:///sys/class/power_supply"
  }

  // Prefer a G Pro; otherwise any Logitech battery that belongs to a device.
  function findBattery() {
    var fallback = ""
    for (var i = 0; i < supplies.count; i++) {
      var name = String(supplies.get(i, "fileName"))
      if (name.indexOf("hidpp_battery_") !== 0) continue
      var path = "/sys/class/power_supply/" + name
      if (readFile(path + "/model_name").indexOf("G Pro") !== -1) return path
      if (!fallback && readFile(path + "/scope") === "Device") fallback = path
    }
    return fallback
  }

  function clear() {
    root.present = false
    root.capacity = -1
    root.batteryStatus = ""
    root.voltage = 0
  }

  // allowRescan: list the folder again when no battery is found. Only the
  // timer and a click ask for it; the listing itself must not, or a missing
  // battery would list the folder forever.
  function refresh(allowRescan) {
    if (!root.live) return
    if (!root.batteryPath || readFile(root.batteryPath + "/type") === "") {
      root.batteryPath = findBattery()
      if (!root.batteryPath) {
        root.clear()
        root.model = ""
        if (allowRescan) root.rescan()
        return
      }
    }
    root.model = readFile(root.batteryPath + "/model_name")
    if (readFile(root.batteryPath + "/online") !== "1") {
      root.clear()
      return
    }
    var cap = parseInt(readFile(root.batteryPath + "/capacity"), 10)
    var microvolts = parseInt(readFile(root.batteryPath + "/voltage_now"), 10)
    root.capacity = isNaN(cap) ? -1 : Math.max(0, Math.min(100, cap))
    root.batteryStatus = readFile(root.batteryPath + "/status")
    root.voltage = isNaN(microvolts) ? 0 : microvolts / 1000000
    root.present = root.capacity >= 0
  }

  // sysfs sends no change events, so look once a minute.
  Timer {
    interval: 60000
    repeat: true
    running: true
    onTriggered: root.refresh(true)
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
      root.refresh(true)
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
      ledNow: root.ledNow
      ledColour: root.ledColour
      onLedRequested: function(effect, colour) { root.requestLed(effect, colour) }
    }
  }
}
