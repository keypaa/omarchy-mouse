import QtQuick
import Qt.labs.folderlistmodel
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// v0.0: the mouse's battery, read from the files the kernel's
// logitech-hidpp driver keeps in /sys/class/power_supply/hidpp_battery_N/.
// Reads files only; starts no process.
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

  readonly property int lowThreshold: root.setting("lowThreshold", 15)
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
      : root.glyphMouse + " " + strings.t("label.percent").arg(Commons.I18n.formatNumber(root.capacity))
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
    onPressed: function(mouseButton) { root.refresh(true) }
  }
}
