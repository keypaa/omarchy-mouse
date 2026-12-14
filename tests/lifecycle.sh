#!/usr/bin/env bash
# The plugin's life through Omarchy's own commands, in a throwaway HOME
# (SPEC §4 v0.2, criteria 1, 4, 5, 6). Never touches the udev rule or the
# running shell: `omarchy-shell` is a stub on PATH, root steps are skipped.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
pass() { echo "  ✓ $1"; }
die() { echo "  ✗ $1" >&2; exit 1; }

# A stub shell: the real one must not hear about a throwaway keypaa.mouse.
mkdir -p "$work/stub"
cat >"$work/stub/omarchy-shell" <<'STUB'
#!/bin/sh
[ "$2" = listPlugins ] && echo '[]'
exit 0
STUB
chmod +x "$work/stub/omarchy-shell"
export PATH="$work/stub:$PATH"

# The working tree as a git repo, as `omarchy plugin add` would clone it.
snapshot() {
  mkdir -p "$1"
  (cd "$here" && git ls-files -co --exclude-standard) | while read -r f; do
    mkdir -p "$1/$(dirname "$f")"; cp -p "$here/$f" "$1/$f"
  done
  git -C "$1" init -q && git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@t commit -qm snapshot
}
snapshot "$work/src"

echo "omarchy plugin add / update / remove"
export HOME="$work/home"
mkdir -p "$HOME"
plugin="$HOME/.config/omarchy/plugins/keypaa.mouse"
omarchy plugin add "$work/src" --yes >/dev/null
[[ -d $plugin/.git ]] || die "add: no checkout"
omarchy plugin validate "$plugin" >/dev/null && pass "add, validate (criterion 1)"

mouse=(python3 -I -B "$plugin/bin/mouse")
"${mouse[@]}" list --json >/dev/null || true
"${mouse[@]}" info --json >/dev/null || true
"${mouse[@]}" status --json --no-bar >/dev/null
"${mouse[@]}" setup --no-root >/dev/null
[[ -L $HOME/.local/bin/mouse ]] || die "setup: no CLI link"
python3 -I -B "$plugin/bin/mouse" --version >/dev/null
[[ -z $(git -C "$plugin" status --porcelain --ignored) ]] || { git -C "$plugin" status --porcelain --ignored; die "plugin folder written to"; }
pass "used, folder still clean (criterion 4)"

echo "# later" >>"$work/src/CHANGELOG.md"
git -C "$work/src" -c user.name=t -c user.email=t@t commit -qam later
omarchy plugin update keypaa.mouse --yes >/dev/null
grep -q "# later" "$plugin/CHANGELOG.md" && pass "update after use"

"${mouse[@]}" uninstall --no-root >/dev/null
omarchy plugin remove keypaa.mouse --yes >/dev/null
left=$(find "$HOME" \( -name 'mouse' -o -name 'keypaa.mouse' -o -name 'SKILL.md' \) 2>/dev/null || true)
[[ -z $left && ! -e $HOME/.agents && ! -e $HOME/.claude ]] || die "left behind: $left"
pass "uninstall + remove leave nothing (criterion 5, rule aside)"

echo "install.sh from a clone"
export HOME="$work/home2" MOUSE_NO_OMARCHY=1 MOUSE_NO_ROOT=1
mkdir -p "$HOME"
snapshot "$work/clone"
listing() { find "$HOME" -printf '%p -> %l\n' | sort; }
"$work/clone/install.sh" >/dev/null
first=$(listing)
[[ $(readlink -f "$HOME/.config/omarchy/plugins/keypaa.mouse") == "$work/clone" ]] || die "plugin not linked"
[[ $(readlink -f "$HOME/.local/bin/mouse") == "$work/clone/bin/mouse" ]] || die "CLI not linked"
"$work/clone/install.sh" >/dev/null
[[ $(listing) == "$first" ]] && pass "install twice: same result (criterion 6)"
"$work/clone/install.sh" --uninstall >/dev/null
"$work/clone/install.sh" --uninstall >/dev/null
[[ -z $(find "$HOME" -type l) ]] && pass "uninstall twice: no links left"

printf '#!/bin/sh\necho theirs\n' >"$HOME/.local/bin/mouse"
"$work/clone/install.sh" >/dev/null
"$work/clone/install.sh" --uninstall >/dev/null
[[ $(cat "$HOME/.local/bin/mouse") == $'#!/bin/sh\necho theirs' ]] && pass "someone else's ~/.local/bin/mouse untouched"
[[ -z $(find "$HOME" -path '*skills*') ]] && pass "nothing in any skills folder (criterion 8)"
echo "OK"
