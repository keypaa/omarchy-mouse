#!/usr/bin/env bash
# Renders the widget in each v0.0 state (SPEC §4, criterion 2) and fails on
# any QML error. Usage: tests/look-states.sh [out-dir]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$(mktemp -d)}
mkdir -p "$out"
omarchy plugin validate "$here"
look() {
  local name=$1; shift
  local log
  log=$(omarchy agent look plugin "$here" "$@" --out "$out/$name.png" 2>&1)
  echo "$log"
  if grep -qvE '^(screenshot|widget):' <<<"$log"; then
    echo "FAIL: $name logged errors" >&2; exit 1
  fi
}
look live
look normal   --set live=false present=true capacity=56 batteryStatus=Discharging voltage=3.84
look charging --set live=false present=true capacity=80 batteryStatus=Charging voltage=4.10
look low      --set live=false present=true capacity=9 batteryStatus=Discharging voltage=3.55
look absent   --set live=false present=false
look icon-only          --set live=false showPercentOverride=false present=true capacity=56 batteryStatus=Discharging
look icon-only-charging --set live=false showPercentOverride=false present=true capacity=80 batteryStatus=Charging
look icon-only-low      --set live=false showPercentOverride=false present=true capacity=9 batteryStatus=Discharging
# The popup's content (v0.1), rendered by its own harness.
card() {
  local name=$1; shift
  "$here/tests/look-card.sh" "$out/card-$name.png" "$@" || { echo "FAIL: card $name" >&2; exit 1; }
}
info=$(cd "$here" && python3 -I -c '
import json, sys; sys.path[:0] = ["tests", "."]
from fakemouse import FakeMouse, FakeClock
from mouselib import hidpp, info
m = FakeMouse(); print(json.dumps(info.read_info(hidpp.Transport(m, clock=FakeClock(m)))))')
battery="batteryText=Battery 56% · on battery"
card ok        infoState=ok "info=$info" "$battery" batteryPercent=56 'ledNow={"effect":"cycle","default":true}'
card charging  infoState=ok "info=$info" "$battery" batteryPercent=91 charging=true
card loading   infoState=loading fallbackName="G Pro Wireless Gaming Mouse" "$battery"
name='fallbackName=G Pro Wireless Gaming Mouse'
card setup     infoState=setup "$name" "$battery" 'setupStatus={"cli":"missing","rule":"missing","access":"missing","ready":false}'
card setup-cli infoState=setup "$name" "$battery" 'setupStatus={"cli":"missing","rule":"ready","access":"ready","ready":false}'
card settingup infoState=settingup "$name" "$battery" 'setupStatus={"cli":"ready","rule":"missing","access":"missing","ready":false}'
card setup-failed infoState=setup "$name" "$battery" 'setupStatus={"cli":"ready","rule":"outdated","access":"missing","ready":false}' "setupError=fail  bin/mouse-root install exited 1"
card asleep    infoState=asleep fallbackName="G Pro Wireless Gaming Mouse" "batteryText=Mouse not connected"
card own-colour infoState=ok "info=$info" "$battery" batteryPercent=56 customColour=#c050ff ledColour=#c050ff
card picker    infoState=ok "info=$info" "$battery" batteryPercent=56 customColour=#c050ff pickerOpen=true draftText=#c050ff draftHue=0.78 draftSat=0.69
card picker-bad infoState=ok "info=$info" "$battery" batteryPercent=56 pickerOpen=true draftText=#c05z
card theme     infoState=ok "info=$info" "$battery" batteryPercent=62 themeMode=true timeText=14h
card time      infoState=ok "info=$info" "$battery" batteryPercent=62 timeText=14h showTime=true
card time-full infoState=ok "info=$info" "$battery" batteryPercent=80 charging=true timeText=40min showTime=true
card time-none infoState=ok "info=$info" "$battery" batteryPercent=62 showTime=true
card dpi-busy  infoState=ok "info=$info" "$battery" batteryPercent=56 pendingDpi=1250 dpiBusy=true
card dpi-error infoState=ok "info=$info" "$battery" "dpiError=sent 800 but the mouse reports 1600"
card led-busy  infoState=ok "info=$info" "$battery" ledBusy=true 'ledNow={"effect":"fixed","colour":"#00ff00"}' ledColour=#00ff00
card led-error infoState=ok "info=$info" "$battery" "ledError=zone 0 (primary) is not checked for live writes"
card error     infoState=error errorText="bin/mouse took longer than 3s" "$battery"
# Criterion 6: markup-shaped device text must show as typed, not render.
markup=$(jq -c '.name = "<img src=\"https://example.invalid/t.png\"><b>bold</b>" | .features[1].name = "<i>it</i>"' <<<"$info")
card markup    infoState=ok "info=$markup" "$battery"
echo "OK: screenshots in $out"
