#!/usr/bin/env bash
# Set up keypaa.mouse from this checkout, or take it down again
# (SPEC §4 v0.2, scope 4).
#
#   ./install.sh               link the plugin folder (when cloned elsewhere),
#                              link `mouse` into ~/.local/bin, install the udev
#                              rule with sudo, and put the widget on the bar
#   ./install.sh --uninstall   undo each of those
#
# Installed with `omarchy plugin add`, you don't need this: the popup finishes
# the setup. Idempotent; never replaces a file or link it didn't make.

set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
ID=keypaa.mouse
PLUGIN_LINK=$HOME/.config/omarchy/plugins/$ID
MOUSE=(python3 -I -B "$REPO/bin/mouse")
# MOUSE_NO_ROOT=1 (tests) leaves the udev rule alone: no sudo.
ROOT_FLAG=--sudo
[[ -n ${MOUSE_NO_ROOT:-} ]] && ROOT_FLAG=--no-root

if [[ -t 1 ]]; then
  green=$'\e[32m' yellow=$'\e[33m' red=$'\e[31m' reset=$'\e[0m'
else
  green="" yellow="" red="" reset=""
fi
ok() { printf '  %s✓%s %s\n' "$green" "$reset" "$1"; }
note() { printf '  %s!%s %s\n' "$yellow" "$reset" "$1"; }
fail() { printf '  %s✗%s %s\n' "$red" "$reset" "$1"; exit 1; }

# Added with `omarchy plugin add`, this checkout *is* the plugin folder.
in_plugins() {
  [[ ! -L $PLUGIN_LINK && $(readlink -f "$PLUGIN_LINK" 2>/dev/null) == "$REPO" ]]
}

ours() {
  [[ -L $PLUGIN_LINK && $(readlink -f "$PLUGIN_LINK") == "$REPO" ]]
}

# MOUSE_NO_OMARCHY=1 (tests) leaves the running shell and its bar alone.
has_omarchy() { [[ -z ${MOUSE_NO_OMARCHY:-} ]] && command -v omarchy >/dev/null; }

install() {
  command -v python3 >/dev/null || fail "python3 is needed"
  if in_plugins || ours; then
    ok "plugin folder: $PLUGIN_LINK"
  elif [[ -e $PLUGIN_LINK || -L $PLUGIN_LINK ]]; then
    fail "$PLUGIN_LINK exists and is not this checkout; left in place"
  else
    mkdir -p "$(dirname "$PLUGIN_LINK")"
    ln -s "$REPO" "$PLUGIN_LINK"
    ok "linked $PLUGIN_LINK"
    has_omarchy && omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  fi

  # The CLI link and the udev rule; sudo asks here, in the terminal.
  "${MOUSE[@]}" setup "$ROOT_FLAG" | sed 's/^/  /'

  if has_omarchy; then
    omarchy bar put "$ID" --section right >/dev/null && ok "widget on the bar"
  else
    note "omarchy not found: the CLI works, the bar widget needs Omarchy"
  fi
  echo
  "${MOUSE[@]}" status $([[ -n ${MOUSE_NO_OMARCHY:-} ]] && echo --no-bar)
}

uninstall() {
  "${MOUSE[@]}" uninstall "$ROOT_FLAG" | sed '/^Last step/d; s/^/  /'
  if ours; then
    has_omarchy && omarchy-shell shell setPluginEnabled "$ID" false >/dev/null 2>&1 || true
    rm -f "$PLUGIN_LINK"
    has_omarchy && omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
    ok "removed $PLUGIN_LINK"
  elif in_plugins; then
    note "this checkout is the plugin folder; remove it with: omarchy plugin remove $ID"
  fi
}

case "${1:-}" in
  "") install ;;
  --uninstall) uninstall ;;
  -h | --help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) echo "usage: install.sh [--uninstall]" >&2; exit 2 ;;
esac
