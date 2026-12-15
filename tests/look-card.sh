#!/usr/bin/env bash
# Renders InfoCard.qml (the popup's content) with given properties, offscreen,
# and prints any QML warning it logged. `omarchy agent look plugin` only grabs
# the bar strip, so the popup needs its own harness.
# Usage: tests/look-card.sh out.png [property=json-or-string]...
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:?usage: look-card.sh out.png [prop=value]...}; shift
sets="{}"
for kv in "$@"; do
  sets=$(jq -c --arg k "${kv%%=*}" --arg v "${kv#*=}" '. + {($k): ($v | try fromjson catch $v)}' <<<"$sets")
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/config"
for item in "$OMARCHY_PATH"/shell/*; do
  [[ $(basename "$item") == "shell.qml" ]] || ln -s "$item" "$work/config/$(basename "$item")"
done
card_url="file://${CARD:-$here/InfoCard.qml}"
cat > "$work/config/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: root
  property var card
  FloatingWindow {
    implicitWidth: 360
    implicitHeight: 420
    color: Commons.Color.popups.background
    Rectangle {
      id: frame
      x: 0; y: 0
      width: 340
      height: root.card ? root.card.implicitHeight + 32 : 100
      color: Commons.Color.popups.background
      border.color: Commons.Color.popups.border
      border.width: 2
      Item { id: host; x: 16; y: 16; width: 308 }
    }
  }
  Timer {
    interval: 700; running: true
    onTriggered: {
      var c = Qt.createComponent("$card_url")
      if (c.status !== Component.Ready) { console.log("CARD_ERROR " + c.errorString()); Qt.quit(); return }
      root.card = c.createObject(host, { width: 308 })
      var sets = $sets
      for (var k in sets) root.card[k] = sets[k]
      grab.start()
    }
  }
  Timer {
    id: grab
    interval: 700
    onTriggered: frame.grabToImage(function(r) { r.saveToFile("$out"); console.log("CARD_SAVED"); Qt.quit() })
  }
}
EOF
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 20 quickshell -p "$work/config" --no-color >"$work/log" 2>&1 </dev/null
problems=$(grep -E "WARN|ERROR|CARD_ERROR" "$work/log" | grep -E "InfoCard|CARD_ERROR|$here" | sort -u)
if [[ -n $problems ]]; then echo "$problems"; exit 1; fi
grep -q CARD_SAVED "$work/log" || { echo "card did not render"; tail -20 "$work/log"; exit 1; }
echo "card: $out"
