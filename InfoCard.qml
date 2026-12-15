import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The popup's content (SPEC §4 v0.1, scope 6), apart from the PopupCard so
// tests/look-card.sh can render each state on its own.
// All device text is untrusted: every Text here is PlainText.
Column {
  id: root

  // loading | ok | setup | settingup | asleep | nomouse | error
  property string infoState: "loading"
  property var info: ({})
  property string batteryText: ""
  // v0.5: one dim line saying when the service will warn; "" hides it.
  property string alertsText: ""
  property string errorText: ""
  property string fallbackName: ""
  property bool setupCopied: false
  property var setupStatus: ({})
  property string setupError: ""
  property color foreground: Commons.Color.popups.text

  signal copySetupRequested()
  signal setupRequested()
  signal dpiRequested(int value)
  signal ledRequested(string effect, string colour)

  // Lighting (v0.4). ledNow is what this session set ({effect, colour}),
  // since the mouse doesn't report its live effect.
  property bool ledBusy: false
  property string ledError: ""
  property var ledNow: null
  property string ledColour: ""
  readonly property var ledZone: {
    var zs = root.info && root.info.led ? root.info.led.zones : []
    for (var i = 0; i < (zs ? zs.length : 0); i++) if (zs[i].writable) return zs[i]
    return null
  }
  readonly property string accentHex: root.hex(Commons.Color.accent)
  readonly property string colourShown: root.ledColour !== "" ? root.ledColour : root.accentHex
  readonly property var swatches: [root.accentHex, "#ff0000", "#ff8000", "#00ff00", "#0080ff", "#ffffff"]

  function hex(c) {
    function h(x) { var s = Math.round(x * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }
  function hasEffect(name) {
    if (!root.ledZone) return false
    for (var i = 0; i < root.ledZone.effects.length; i++) if (root.ledZone.effects[i].name === name) return true
    return false
  }
  function pickColour(c) {
    root.ledColour = c
    var breathing = root.ledNow && !root.ledNow["default"] && root.ledNow.effect === "breathe"
    root.ledRequested(breathing ? "breathe" : "fixed", c)
  }

  // DPI (v0.3). pendingDpi is what the user is stepping to; the widget
  // writes it once they pause.
  property int pendingDpi: 0
  property bool dpiBusy: false
  property string dpiError: ""
  readonly property var dpiInfo: root.info && root.info.dpi ? root.info.dpi : null
  readonly property var dpiRange: {
    var s = root.dpiInfo && root.dpiInfo.supported ? root.dpiInfo.supported : []
    for (var i = 0; i < s.length; i++) if (s[i].step) return s[i]
    return null
  }
  readonly property var dpiLevels: {
    var o = root.dpiInfo && root.dpiInfo.onboard ? root.dpiInfo.onboard.levels : []
    var out = []
    for (var i = 0; i < (o ? o.length : 0); i++) if (o[i]) out.push(o[i])
    return out
  }
  readonly property int dpiShown: root.pendingDpi > 0 ? root.pendingDpi : (root.dpiInfo ? root.dpiInfo.current : 0)

  function stepDpi(direction) {
    if (!root.dpiRange || root.dpiBusy) return
    var next = root.dpiShown + direction * root.dpiRange.step
    next = Math.max(root.dpiRange.min, Math.min(root.dpiRange.max, next))
    if (next !== root.dpiShown) root.dpiRequested(next)
  }

  readonly property bool settingUp: root.infoState === "settingup"
  readonly property bool inSetup: root.infoState === "setup" || root.settingUp
  readonly property bool cliReady: root.setupStatus.cli === "ready" || root.setupStatus.cli === "taken"
  readonly property bool accessReady: root.setupStatus.rule === "ready"
    && (root.setupStatus.access === "ready" || root.setupStatus.access === "nomouse")

  spacing: Style.space(6)

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var features: root.info && root.info.features ? root.info.features : []
  readonly property var mainFirmware: {
    var fw = root.info && root.info.firmware ? root.info.firmware : []
    for (var i = 0; i < fw.length; i++) if (fw[i].type === "main") return fw[i]
    return fw.length ? fw[0] : null
  }
  // Public features only: hidden and engineering ones, and the two every
  // HID++ 2.0 device has, are left out of both the count and the list.
  readonly property var publicFeatures: {
    var out = []
    for (var i = 0; i < root.features.length; i++) {
      var f = root.features[i]
      if (f.flags && (f.flags.indexOf("hidden") !== -1 || f.flags.indexOf("engineering") !== -1)) continue
      if (f.id === "0x0000" || f.id === "0x0001") continue
      out.push(String(f.name))
    }
    return out
  }
  readonly property string featureList: root.publicFeatures.join(" · ")

  component Line: Text {
    width: root.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Dim: Line {
    opacity: 0.65
    font.pixelSize: Style.font.bodySmall
  }

  Line {
    text: (root.infoState === "ok" && root.info.name) ? String(root.info.name)
      : (root.fallbackName || strings.t("model.unknown"))
    font.pixelSize: Style.font.subtitle
    font.bold: true
    elide: Text.ElideRight
    wrapMode: Text.NoWrap
  }

  Line {
    visible: root.batteryText !== ""
    text: root.batteryText
  }

  Dim {
    visible: root.alertsText !== "" && root.batteryText !== ""
    text: root.alertsText
  }

  // ok -------------------------------------------------------------------
  Dim {
    visible: root.infoState === "ok" && root.mainFirmware !== null
    text: root.mainFirmware
      ? strings.t("card.firmware").arg(String(root.mainFirmware.name) + " " + String(root.mainFirmware.version))
          .arg(String(root.mainFirmware.build)).arg(String(root.info.protocol || "?"))
      : ""
  }

  // DPI (v0.3) -------------------------------------------------------------
  Item {
    visible: root.infoState === "ok" && root.dpiInfo !== null
    width: root.width
    height: Style.space(8)
  }

  Row {
    visible: root.infoState === "ok" && root.dpiInfo !== null
    spacing: Style.space(8)

    Line {
      width: implicitWidth
      anchors.verticalCenter: parent.verticalCenter
      text: strings.t("dpi.label")
      font.bold: true
    }

    Button {
      text: "\u2212"
      bordered: true
      enabled: !root.dpiBusy && root.dpiRange !== null && root.dpiShown > root.dpiRange.min
      foreground: root.foreground
      tooltipText: strings.t("dpi.down")
      onClicked: root.stepDpi(-1)
    }

    Line {
      id: dpiValue
      width: Style.space(64)
      horizontalAlignment: Text.AlignHCenter
      anchors.verticalCenter: parent.verticalCenter
      text: Commons.I18n.formatNumber(root.dpiShown)
      font.pixelSize: Style.font.subtitle + Style.space(4)
      font.bold: true
      opacity: root.dpiBusy ? 0.6 : 1

      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) { root.stepDpi(event.angleDelta.y > 0 ? 1 : -1) }
      }
    }

    Button {
      text: "+"
      bordered: true
      enabled: !root.dpiBusy && root.dpiRange !== null && root.dpiShown < root.dpiRange.max
      foreground: root.foreground
      tooltipText: strings.t("dpi.up")
      onClicked: root.stepDpi(1)
    }
  }

  Flow {
    visible: root.infoState === "ok" && root.dpiLevels.length > 0
    width: root.width
    spacing: Style.space(4)

    Repeater {
      model: root.dpiLevels
      delegate: Button {
        required property var modelData
        text: Commons.I18n.formatNumber(modelData)
        selected: modelData === root.dpiShown
        bordered: true
        enabled: !root.dpiBusy
        foreground: root.foreground
        fontSize: Style.font.bodySmall
        onClicked: if (modelData !== root.dpiShown) root.dpiRequested(modelData)
      }
    }
  }

  Line {
    visible: root.infoState === "ok" && root.dpiError !== ""
    text: strings.t("dpi.failed").arg(root.dpiError)
  }

  Dim {
    visible: root.infoState === "ok" && root.dpiInfo !== null
    text: root.dpiLevels.length > 0 ? strings.t("dpi.note") : strings.t("dpi.noteNoLevels")
  }

  // Lighting (v0.4) ---------------------------------------------------------
  Item {
    visible: root.infoState === "ok" && root.ledZone !== null
    width: root.width
    height: Style.space(4)
  }

  Line {
    visible: root.infoState === "ok" && root.ledZone !== null
    text: strings.t("led.title")
    font.bold: true
  }

  Flow {
    visible: root.infoState === "ok" && root.ledZone !== null
    width: root.width
    spacing: Style.space(4)

    Repeater {
      model: [["default", "led.default"], ["off", "led.off"], ["fixed", "led.fixed"], ["breathe", "led.breathe"], ["cycle", "led.cycle"]]
      delegate: Button {
        required property var modelData
        visible: modelData[0] === "default" ? root.ledZone !== null && !!root.ledZone.powerOn : root.hasEffect(modelData[0])
        text: strings.t(modelData[1])
        selected: root.ledNow !== null && (modelData[0] === "default" ? !!root.ledNow["default"]
                                                                       : (!root.ledNow["default"] && root.ledNow.effect === modelData[0]))
        bordered: true
        enabled: !root.ledBusy
        foreground: root.foreground
        fontSize: Style.font.bodySmall
        onClicked: root.ledRequested(modelData[0], modelData[0] === "fixed" || modelData[0] === "breathe" ? root.colourShown : "")
      }
    }
  }

  Row {
    visible: root.infoState === "ok" && root.ledZone !== null && root.hasEffect("fixed")
    spacing: Style.space(8)

    Repeater {
      model: root.swatches
      delegate: Rectangle {
        required property var modelData
        required property int index
        width: Style.space(20)
        height: width
        radius: width / 2
        color: modelData
        opacity: root.ledBusy ? 0.5 : 1
        border.width: modelData === root.colourShown ? Style.space(3) : 1
        border.color: modelData === root.colourShown ? root.foreground : Qt.darker(root.foreground, 2.2)

        MouseArea {
          anchors.fill: parent
          enabled: !root.ledBusy
          cursorShape: Qt.PointingHandCursor
          onClicked: root.pickColour(parent.modelData)
        }
      }
    }
  }

  Line {
    visible: root.infoState === "ok" && root.ledZone !== null && root.ledError !== ""
    text: strings.t("led.failed").arg(root.ledError)
  }

  Dim {
    visible: root.infoState === "ok" && root.ledZone !== null
    text: strings.t("led.note")
  }

  Line {
    visible: root.infoState === "ok"
    topPadding: Style.space(4)
    text: strings.tn("card.features", root.publicFeatures.length).arg(Commons.I18n.formatNumber(root.publicFeatures.length))
    font.bold: true
  }

  Dim {
    visible: root.infoState === "ok" && root.featureList !== ""
    text: root.featureList
  }

  // other states ---------------------------------------------------------
  Dim {
    visible: root.infoState === "loading"
    text: strings.t("card.loading")
  }

  Line {
    visible: root.infoState === "asleep"
    text: strings.t("card.asleep")
  }

  Line {
    visible: root.infoState === "nomouse"
    text: strings.t("card.nomouse")
  }

  Line {
    visible: root.infoState === "error"
    text: strings.t("card.error").arg(root.errorText)
  }

  // setup (v0.2) ----------------------------------------------------------
  Line {
    visible: root.inSetup
    text: strings.t("setup.intro")
  }

  component Check: Line {
    property bool done: false
    property string label: ""
    text: (done ? "\u{F012C}  " : "\u{F0130}  ") + label   // md-check / md-checkbox_blank_circle_outline
    opacity: done ? 0.65 : 1
  }

  Check {
    visible: root.inSetup
    done: root.cliReady
    label: strings.t("setup.cli")
  }

  Check {
    visible: root.inSetup
    done: root.accessReady
    label: root.setupStatus.rule === "outdated" ? strings.t("setup.ruleOutdated") : strings.t("setup.rule")
  }

  Button {
    visible: root.inSetup
    enabled: !root.settingUp
    text: root.settingUp ? strings.t("setup.running") : strings.t("setup.button")
    iconText: "\u{F0565}"  // md-shield_check
    bordered: true
    foreground: root.foreground
    onClicked: root.setupRequested()
  }

  Line {
    visible: root.inSetup && root.setupError !== ""
    text: strings.t("setup.failed").arg(root.setupError)
  }

  Dim {
    visible: root.inSetup && !root.settingUp
    text: strings.t(root.accessReady ? "setup.noPassword" : "setup.password")
  }

  Button {
    visible: root.inSetup && !root.settingUp
    text: root.setupCopied ? strings.t("card.copied") : strings.t("setup.copyTerminal")
    iconText: "\u{F018F}"  // md-content_copy
    foreground: root.foreground
    fontSize: Style.font.bodySmall
    onClicked: root.copySetupRequested()
  }
}
