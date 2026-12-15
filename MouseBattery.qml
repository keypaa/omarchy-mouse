import QtQuick
import Qt.labs.folderlistmodel
import Quickshell.Io

// The mouse's battery, from the files the kernel's logitech-hidpp driver
// keeps in /sys/class/power_supply/hidpp_battery_N/ (v0.0). Shared by the
// bar widget and the service (v0.5) so both read it the same way.
Item {
  id: battery
  visible: false

  property bool present: false
  property int capacity: -1
  property string batteryStatus: ""
  property real voltage: 0
  property string model: ""

  // Off in previews, so values set by hand stay as given.
  property bool live: true
  // sysfs sends no change events, so look this often.
  property int interval: 60000

  // After every look, whatever it found (the service decides from here).
  signal refreshed()

  // The power_supply entry in use, like /sys/class/power_supply/hidpp_battery_0.
  property string batteryPath: ""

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
    onStatusChanged: if (status === FolderListModel.Ready) battery.refresh(false)
  }

  function rescan() {
    supplies.folder = ""
    supplies.folder = "file:///sys/class/power_supply"
  }

  // Prefer a G Pro, then any Logitech battery that belongs to a device; an
  // online one first. With the cable in, the G Pro has two entries: the
  // wireless one goes offline and a second one charges (v0.5 log).
  function findBattery() {
    var best = "", bestScore = 0
    for (var i = 0; i < supplies.count; i++) {
      var name = String(supplies.get(i, "fileName"))
      if (name.indexOf("hidpp_battery_") !== 0) continue
      var path = "/sys/class/power_supply/" + name
      var score = readFile(path + "/model_name").indexOf("G Pro") !== -1 ? 2
                : (readFile(path + "/scope") === "Device" ? 1 : 0)
      if (score && readFile(path + "/online") === "1") score += 10
      if (score > bestScore) { best = path; bestScore = score }
    }
    return best
  }

  function clear() {
    battery.present = false
    battery.capacity = -1
    battery.batteryStatus = ""
    battery.voltage = 0
  }

  // allowRescan: list the folder again when no battery is found. Only the
  // timer and a click ask for it; the listing itself must not, or a missing
  // battery would list the folder forever.
  function refresh(allowRescan) {
    battery.look(allowRescan)
    if (battery.live) battery.refreshed()
  }

  function look(allowRescan) {
    if (!battery.live) return
    if (!battery.batteryPath || readFile(battery.batteryPath + "/type") === "") {
      battery.batteryPath = findBattery()
      if (!battery.batteryPath) {
        battery.clear()
        battery.model = ""
        if (allowRescan) battery.rescan()
        return
      }
    }
    if (readFile(battery.batteryPath + "/online") !== "1") {
      // Maybe another entry for the same mouse is online (the cable's).
      var other = findBattery()
      if (other) battery.batteryPath = other
    }
    battery.model = readFile(battery.batteryPath + "/model_name")
    if (readFile(battery.batteryPath + "/online") !== "1") {
      battery.clear()
      // The cable's entry is new (hidpp_battery_N+1) and not in the last
      // listing: list again, and the listing's refresh picks it up.
      if (allowRescan) battery.rescan()
      return
    }
    var cap = parseInt(readFile(battery.batteryPath + "/capacity"), 10)
    var microvolts = parseInt(readFile(battery.batteryPath + "/voltage_now"), 10)
    battery.capacity = isNaN(cap) ? -1 : Math.max(0, Math.min(100, cap))
    battery.batteryStatus = readFile(battery.batteryPath + "/status")
    battery.voltage = isNaN(microvolts) ? 0 : microvolts / 1000000
    battery.present = battery.capacity >= 0
  }

  // sysfs sends no change events, so look once a minute.
  Timer {
    // While no mouse shows, look every 10 s, so a cable plugged in shows
    // charging within seconds.
    interval: battery.present ? battery.interval : Math.min(battery.interval, 10000)
    repeat: true
    running: true
    onTriggered: battery.refresh(true)
  }

}
