import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The popup's content (SPEC §4 v0.1, scope 6), apart from the PopupCard so
// tests/look-card.sh can render each state on its own.
// All device text is untrusted: every Text here is PlainText.
Column {
  id: root

  // loading | ok | noaccess | asleep | nomouse | error
  property string infoState: "loading"
  property var info: ({})
  property string batteryText: ""
  property string errorText: ""
  property string fallbackName: ""
  property bool setupCopied: false
  property color foreground: Commons.Color.popups.text

  signal copySetupRequested()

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

  // ok -------------------------------------------------------------------
  Dim {
    visible: root.infoState === "ok" && root.mainFirmware !== null
    text: root.mainFirmware
      ? strings.t("card.firmware").arg(String(root.mainFirmware.name) + " " + String(root.mainFirmware.version))
          .arg(String(root.mainFirmware.build)).arg(String(root.info.protocol || "?"))
      : ""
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

  Line {
    visible: root.infoState === "noaccess"
    text: strings.t("card.noaccess")
  }

  Button {
    visible: root.infoState === "noaccess"
    text: root.setupCopied ? strings.t("card.copied") : strings.t("card.copySetup")
    iconText: "\u{F018F}"  // md-content_copy
    bordered: true
    foreground: root.foreground
    onClicked: root.copySetupRequested()
  }

  Dim {
    visible: root.infoState === "noaccess"
    text: strings.t("card.noaccessHint")
  }
}
