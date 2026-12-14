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
card ok        infoState=ok "info=$info" "$battery"
card loading   infoState=loading fallbackName="G Pro Wireless Gaming Mouse" "$battery"
card noaccess  infoState=noaccess fallbackName="G Pro Wireless Gaming Mouse" "$battery"
card asleep    infoState=asleep fallbackName="G Pro Wireless Gaming Mouse" "batteryText=Mouse not connected"
card error     infoState=error errorText="bin/mouse took longer than 3s" "$battery"
# Criterion 6: markup-shaped device text must show as typed, not render.
markup=$(jq -c '.name = "<img src=\"https://example.invalid/t.png\"><b>bold</b>" | .features[1].name = "<i>it</i>"' <<<"$info")
card markup    infoState=ok "info=$markup" "$battery"
echo "OK: screenshots in $out"
