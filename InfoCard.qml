import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Colour.js" as Colour

// The popup's content (SPEC §4 v0.1, scope 6), apart from the PopupCard so
// tests/look-card.sh can render each state on its own.
// All device text is untrusted: every Text here is PlainText.
Column {
  id: root

  // loading | ok | setup | settingup | asleep | nomouse | error
  property string infoState: "loading"
  property var info: ({})
  property string batteryText: ""
  // v0.6: the title line's battery; -1 hides it.
  property int batteryPercent: -1
  property bool charging: false
  readonly property string batteryGlyph: root.charging ? "\u{F0084}"  // md-battery_charging
    : root.batteryPercent >= 95 ? "\u{F0079}"                          // md-battery
    : root.batteryPercent < 10 ? "\u{F008E}"                           // md-battery_outline
    : String.fromCodePoint(0xF007A + Math.floor(root.batteryPercent / 10) - 1)  // md-battery_10 … _90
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
  // v0.7: your own colour. The widget saves it, and runs the eyedropper.
  signal customColourSaved(string colour)
  signal eyedropperRequested()
  // v0.8: Theme mode (the widget saves it; the service follows the theme).
  property bool themeMode: false
  signal themeRequested()
  // v0.8.1: "14h", "50min", or "" (no estimate). A click on the battery
  // swaps the % for it; the widget remembers which.
  property string timeText: ""
  property bool showTime: false
  signal timeToggled()
  readonly property bool timeShown: root.showTime && root.timeText !== ""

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
  // v0.8: the theme's accent left the swatches for the Theme button.
  readonly property var swatches: ["#ff0000", "#ff8000", "#00ff00", "#0080ff", "#ffffff"]
  readonly property var swatchKeys: ["led.colour.red", "led.colour.orange", "led.colour.green", "led.colour.blue", "led.colour.white"]
  // v0.6: icon buttons, only those this zone can do.
  readonly property var ledButtons: {
    var all = [
      { effect: "default", icon: "\u{F099B}" },  // md-restore
      { effect: "off", icon: "\u{F0E50}" },      // md-lightbulb_off_outline
      { effect: "theme", icon: "\ue900", font: "omarchy" },  // Omarchy's logo, as its menu button
      { effect: "fixed", icon: "\u{F03D8}" },    // md-palette
      { effect: "breathe", icon: "\u{F1853}" },  // md-circle_opacity
      { effect: "cycle", icon: "\u{F04E6}" }     // md-sync
    ]
    var out = []
    for (var i = 0; i < all.length; i++) {
      var e = all[i].effect
      var ok = e === "default" ? (root.ledZone !== null && !!root.ledZone.powerOn)
        : e === "theme" ? root.hasEffect("fixed") : root.hasEffect(e)
      if (ok) out.push(all[i])
    }
    return out
  }
  function ledKey(effect) {
    return { off: "led.off", fixed: "led.fixed", breathe: "led.breathe", cycle: "led.cycle" }[effect] || "led.fixed"
  }

  function hex(c) {
    function h(x) { var s = Math.round(x * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }
  function hasEffect(name) {
    if (!root.ledZone) return false
    for (var i = 0; i < root.ledZone.effects.length; i++) if (root.ledZone.effects[i].name === name) return true
    return false
  }
  // Your own colour (v0.7). customColour is the remembered one ("" = none);
  // the picker's draft changes nothing on the mouse until Set.
  property string customColour: ""
  property bool eyedropperBusy: false
  property bool pickerOpen: false
  property real draftHue: 0
  property real draftSat: 1
  property string draftText: ""
  readonly property string draftHex: Colour.parseHex(root.draftText)
  readonly property bool draftBad: root.draftText.trim() !== "" && root.draftHex === ""

  function setDraft(hex, fromField) {
    var c = Colour.parseHex(hex)
    if (c === "") return
    var hs = Colour.toHueSat(c)
    root.draftHue = hs.hue
    root.draftSat = hs.sat
    if (!fromField) root.draftText = c
  }
  function dragDraft(hue, sat) {
    root.draftHue = Math.max(0, Math.min(1, hue))
    root.draftSat = Math.max(0, Math.min(1, sat))
    root.draftText = Colour.fromHueSat(root.draftHue, root.draftSat)
  }
  function togglePicker() {
    if (!root.pickerOpen) root.setDraft(root.customColour !== "" ? root.customColour : root.colourShown, false)
    root.pickerOpen = !root.pickerOpen
  }
  // The eyedropper's colour arrives here (the popup may have closed and
  // reopened meanwhile).
  function takePicked(hex) {
    var c = Colour.parseHex(hex)
    if (c === "") return
    root.setDraft(c, false)
    root.pickerOpen = true
  }
  function setOwn() {
    if (root.draftHex === "" || root.ledBusy) return
    root.pickColour(root.draftHex)
    root.customColourSaved(root.draftHex)
    root.pickerOpen = false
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

  // Title line (v0.6): name on the left; in the ok state the battery sits
  // on the right as a glyph and %. Other states keep the battery line below.
  Item {
    width: root.width
    height: titleName.implicitHeight

    Line {
      id: titleName
      width: root.width - (titleBattery.visible ? titleBattery.implicitWidth + Style.space(8) : 0)
      text: (root.infoState === "ok" && root.info.name) ? String(root.info.name)
        : (root.fallbackName || strings.t("model.unknown"))
      font.pixelSize: Style.font.subtitle
      font.bold: true
      elide: Text.ElideRight
      wrapMode: Text.NoWrap
    }

    Line {
      id: titleBattery
      visible: root.infoState === "ok" && root.batteryPercent >= 0
      width: implicitWidth
      anchors.right: parent.right
      anchors.verticalCenter: titleName.verticalCenter
      wrapMode: Text.NoWrap
      opacity: 0.8
      text: root.batteryGlyph + " " + (root.timeShown ? root.timeText
        : strings.t("card.percent").arg(Commons.I18n.formatNumber(root.batteryPercent)))

      MouseArea {
        id: batteryMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.timeText !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.timeText !== "") root.timeToggled()
      }

      PanelToolTip {
        visible: batteryMouse.containsMouse
        text: root.timeText === "" ? strings.t(root.charging ? "time.noneCharging" : "time.none")
          : strings.t(root.timeShown ? "time.showPercent" : "time.showTime")
      }
    }
  }

  Line {
    visible: root.infoState !== "ok" && root.batteryText !== ""
    text: root.batteryText
  }

  component Header: Item {
    property string label: ""
    property string value: ""
    width: root.width
    height: headerLabel.implicitHeight
    Dim { id: headerLabel; width: implicitWidth; text: parent.label; font.bold: true; opacity: 0.8 }
    Dim { width: implicitWidth; anchors.right: parent.right; text: parent.value; wrapMode: Text.NoWrap }
  }

  // DPI (v0.3; laid out in v0.6) -------------------------------------------
  Item {
    visible: root.infoState === "ok" && root.dpiInfo !== null
    width: root.width
    height: Style.space(4)
  }

  Item {
    visible: root.infoState === "ok" && root.dpiInfo !== null
    width: root.width
    height: Math.max(dpiLabel.implicitHeight, stepper.implicitHeight)

    Dim {
      id: dpiLabel
      width: implicitWidth
      anchors.verticalCenter: parent.verticalCenter
      text: strings.t("dpi.label")
      font.bold: true
      opacity: 0.8
    }

    Row {
      id: stepper
      anchors.right: parent.right
      spacing: Style.space(4)

      Button {
        iconText: "\u{F0374}"  // md-minus
        enabled: !root.dpiBusy && root.dpiRange !== null && root.dpiShown > root.dpiRange.min
        foreground: root.foreground
        horizontalPadding: Style.space(4)
        tooltipText: strings.t("dpi.down")
        onClicked: root.stepDpi(-1)
      }

      Line {
        width: Style.space(52)
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.NoWrap
        text: Commons.I18n.formatNumber(root.dpiShown)
        font.bold: true
        opacity: root.dpiBusy ? 0.6 : 1

        WheelHandler {
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          onWheel: function(event) { root.stepDpi(event.angleDelta.y > 0 ? 1 : -1) }
        }
      }

      Button {
        iconText: "\u{F0415}"  // md-plus
        enabled: !root.dpiBusy && root.dpiRange !== null && root.dpiShown < root.dpiRange.max
        foreground: root.foreground
        horizontalPadding: Style.space(4)
        tooltipText: strings.t("dpi.up")
        onClicked: root.stepDpi(1)
      }
    }
  }

  Row {
    visible: root.infoState === "ok" && root.dpiLevels.length > 0
    spacing: Style.space(4)

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: function(event) { root.stepDpi(event.angleDelta.y > 0 ? 1 : -1) }
    }

    Repeater {
      model: root.dpiLevels
      delegate: Button {
        required property var modelData
        required property int index
        width: (root.width - (root.dpiLevels.length - 1) * Style.space(4)) / root.dpiLevels.length
        horizontalPadding: 0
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

  // Lighting (v0.4; icons in v0.6) ------------------------------------------
  Item {
    visible: root.infoState === "ok" && root.ledZone !== null
    width: root.width
    height: Style.space(4)
  }

  Header {
    visible: root.infoState === "ok" && root.ledZone !== null
    label: strings.t("led.title")
    value: root.themeMode ? strings.t("led.theme") : root.ledNow === null ? "" : root.ledNow["default"] ? strings.t("led.default") : strings.t(root.ledKey(root.ledNow.effect))
  }

  Row {
    visible: root.infoState === "ok" && root.ledZone !== null
    spacing: Style.space(4)

    // Sets the height for all six: Omarchy's font has shorter line metrics,
    // so the Theme button would otherwise come out lower than the rest.
    Button {
      id: ledRef
      visible: false
      iconText: "\u{F04E6}"
      bordered: true
    }

    Repeater {
      model: root.ledButtons
      delegate: Button {
        required property var modelData
        width: (root.width - (root.ledButtons.length - 1) * Style.space(4)) / root.ledButtons.length
        horizontalPadding: 0
        iconText: modelData.icon
        fontFamily: modelData.font ? modelData.font : Style.font.family
        iconSize: modelData.font ? Style.font.icon - Style.space(2) : Style.font.icon
        height: ledRef.implicitHeight
        selected: modelData.effect === "theme" ? root.themeMode
          : !root.themeMode && root.ledNow !== null && (modelData.effect === "default" ? !!root.ledNow["default"]
                                                                                       : (!root.ledNow["default"] && root.ledNow.effect === modelData.effect))
        bordered: true
        enabled: !root.ledBusy
        foreground: root.foreground
        tooltipText: strings.t("led.tip." + modelData.effect)
        onClicked: modelData.effect === "theme" ? root.themeRequested()
          : root.ledRequested(modelData.effect, modelData.effect === "fixed" || modelData.effect === "breathe" ? root.colourShown : "")
      }
    }
  }

  component Dot: Rectangle {
    id: dot
    property string tip: ""
    property bool chosen: false
    signal picked()
    width: Style.space(20)
    height: width
    radius: width / 2
    opacity: root.ledBusy ? 0.5 : 1
    border.width: dot.chosen ? Style.space(3) : 1
    border.color: dot.chosen ? root.foreground : Qt.darker(root.foreground, 2.2)

    MouseArea {
      id: dotMouse
      anchors.fill: parent
      enabled: !root.ledBusy
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: dot.picked()
    }

    PanelToolTip {
      visible: dotMouse.containsMouse && dot.tip !== ""
      text: dot.tip
    }
  }

  Row {
    visible: root.infoState === "ok" && root.ledZone !== null && root.hasEffect("fixed")
    spacing: Style.space(8)

    Repeater {
      model: root.swatches
      delegate: Dot {
        required property var modelData
        required property int index
        color: modelData
        chosen: !root.themeMode && modelData === root.colourShown
        tip: strings.t(root.swatchKeys[index])
        onPicked: root.pickColour(modelData)
      }
    }

    Dot {
      visible: root.customColour !== ""
      color: root.customColour !== "" ? root.customColour : "transparent"
      chosen: !root.themeMode && root.customColour === root.colourShown
      tip: strings.t("led.colour.own").arg(root.customColour)
      onPicked: root.pickColour(root.customColour)
    }

    Dot {
      color: root.pickerOpen ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.15) : "transparent"
      chosen: root.pickerOpen
      border.color: root.foreground
      tip: strings.t("led.colour.pick")
      onPicked: root.togglePicker()

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u{F0415}"  // md-plus
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  // The picker (v0.7) -------------------------------------------------------
  component Strip: Item {
    id: strip
    property real at: 0
    property color markerColour: "white"
    default property alias fill: track.data
    signal moved(real at)
    width: root.width
    height: Style.space(14)

    Rectangle {
      id: track
      anchors.fill: parent
      radius: Style.space(3)
    }

    Rectangle {
      x: strip.width * strip.at - width / 2
      y: -Style.space(2)
      width: Style.space(6)
      height: strip.height + Style.space(4)
      radius: 2
      color: "transparent"
      border.width: 2
      border.color: strip.markerColour
    }

    MouseArea {
      anchors.fill: parent
      anchors.margins: -Style.space(3)
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { strip.moved(Math.max(0, Math.min(1, (mouse.x - Style.space(3)) / strip.width))) }
      onPositionChanged: function(mouse) { if (pressed) strip.moved(Math.max(0, Math.min(1, (mouse.x - Style.space(3)) / strip.width))) }
    }
  }

  Rectangle {
    visible: root.infoState === "ok" && root.pickerOpen
    width: root.width
    height: 1
    color: root.foreground
    opacity: 0.15
  }

  Strip {
    visible: root.infoState === "ok" && root.pickerOpen
    at: root.draftHue
    onMoved: function(at) { root.dragDraft(at, root.draftSat) }
    Rectangle {
      anchors.fill: parent
      radius: Style.space(3)
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#ff0000" }
        GradientStop { position: 0.1667; color: "#ffff00" }
        GradientStop { position: 0.3333; color: "#00ff00" }
        GradientStop { position: 0.5; color: "#00ffff" }
        GradientStop { position: 0.6667; color: "#0000ff" }
        GradientStop { position: 0.8333; color: "#ff00ff" }
        GradientStop { position: 1.0; color: "#ff0000" }
      }
    }
  }

  Strip {
    visible: root.infoState === "ok" && root.pickerOpen
    at: root.draftSat
    markerColour: "#202020"
    onMoved: function(at) { root.dragDraft(root.draftHue, at) }
    Rectangle {
      anchors.fill: parent
      radius: Style.space(3)
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#ffffff" }
        GradientStop { position: 1.0; color: Colour.fromHueSat(root.draftHue, 1) }
      }
    }
  }

  Row {
    visible: root.infoState === "ok" && root.pickerOpen
    spacing: Style.space(6)

    Rectangle {
      width: Style.space(28)
      height: hexField.height
      radius: Style.space(3)
      anchors.verticalCenter: parent.verticalCenter
      color: root.draftHex !== "" ? root.draftHex : "transparent"
      border.width: 1
      border.color: Qt.darker(root.foreground, 2.2)
    }

    TextField {
      id: hexField
      width: Style.space(96)
      foreground: root.draftBad ? Commons.Color.urgent : root.foreground
      maximumLength: 16
      // Follows the strips and the eyedropper without fighting the typing.
      Component.onCompleted: text = root.draftText
      Connections {
        target: root
        function onDraftTextChanged() { if (hexField.text !== root.draftText) hexField.text = root.draftText }
      }
      placeholderText: "#rrggbb"
      onTextEdited: { root.draftText = text; root.setDraft(text, true) }
      onAccepted: root.setOwn()
    }

    Button {
      iconText: "\u{F020A}"  // md-eyedropper
      bordered: true
      enabled: !root.eyedropperBusy
      foreground: root.foreground
      anchors.verticalCenter: parent.verticalCenter
      tooltipText: strings.t("led.picker.eyedropper")
      onClicked: root.eyedropperRequested()
    }

    Button {
      text: strings.t("led.picker.set")
      bordered: true
      enabled: root.draftHex !== "" && !root.ledBusy
      foreground: root.foreground
      fontSize: Style.font.bodySmall
      anchors.verticalCenter: parent.verticalCenter
      tooltipText: root.draftHex !== "" ? strings.t("led.picker.setTip").arg(root.draftHex) : ""
      onClicked: root.setOwn()
    }
  }

  Dim {
    visible: root.infoState === "ok" && root.pickerOpen && root.draftBad
    text: strings.t("led.picker.bad")
  }

  Line {
    visible: root.infoState === "ok" && root.ledZone !== null && root.ledError !== ""
    text: strings.t("led.failed").arg(root.ledError)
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
