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
echo "OK: screenshots in $out"
