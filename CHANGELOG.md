# Changelog

## v0.4.0 — 2026-12-14

- Lighting in the popup: Off or a colour for the logo LED, with your
  Omarchy theme's accent as the first colour. `mouse led` and
  `mouse led set off|fixed`. Breathe and cycle didn't work on the G Pro
  yet and are left for later.
- Every write is live and undone by a power-cycle (checked on the mouse
  before building). The LED setter is accepted only with its "don't save"
  flag; the transport refuses anything else.
- Report rate is not changeable: this G Pro refuses it while its onboard
  profile is on. Moved to "Later" on the roadmap.

## v0.3.0 — 2026-12-14

- DPI in the popup: − / + (steps of 50, or scroll over the value) and one
  button per level saved on the mouse. `mouse dpi` and `mouse dpi set
  <value>`; exit 6 for a value the mouse doesn't take.
- The first write to the mouse: one setter (setSensorDpi), on its own
  allow-list, sent only through a call marked as a write, checked against
  the mouse's range before sending and read back after. Live only: nothing
  touches the mouse's memory or its onboard mode.
- Docs: Omarchy only loads new plugin code after `omarchy restart shell`,
  for any local plugin (omacom/omarchy#6981), including after
  `omarchy plugin update`.

## v0.2.0 — 2026-12-14

- Install the Omarchy way: `omarchy plugin add`, `update` and `remove` all
  work; the popup finishes the setup with a checklist and one **Set up**
  button, which asks for your password through Omarchy's polkit dialog.
  Dismissing it changes nothing.
- `bin/mouse-root`, the only part that runs as root: installs or removes the
  udev rule from its own embedded copy and applies it without replugging the
  receiver. Uninstall revokes access at once.
- `mouse status`, `mouse setup` (`--sudo`, `--no-root`), `mouse uninstall`.
  New exit code 5: the password dialog was dismissed.
- `install.sh [--uninstall]` for a clone kept elsewhere; idempotent, never
  replaces a file it didn't make.
- `showPercent` option: `omarchy bar set keypaa.mouse showPercent false`
  shows only the icon; the tooltip keeps the percentage. Applies live.
- `SKILL.md` for coding agents, kept in the plugin folder only. README,
  LICENSE (MIT).
- The popup re-checks setup every time it opens.
- Tests: 41 unit tests, and `tests/lifecycle.sh`, which runs Omarchy's own
  add / update / remove and `install.sh` in a throwaway home.

## v0.1.0 — 2026-12-14

- `bin/mouse` (Python stdlib): `list`, `info`, `setup`, with `--json`.
  Talks HID++ 2.0 to the mouse's hidraw node: name, type, protocol,
  firmware, model id and the feature table. Serial only with `--serial`.
- Read-only by construction: an allow-list of ten getter functions; anything
  else is refused before a byte is written.
- `udev/70-keypaa-mouse.rules` (uaccess for Logitech hidraw), installed once
  by you with sudo; `mouse setup` prints how.
- Popup on left click: name, battery, firmware, features; no-access state
  with a button that copies the install command; asleep/off state.
  Right click asks the mouse again.
- Tests: 24 unit tests, against an emulated mouse and a replay of the first
  real probe of a G Pro Wireless (`tests/fixtures/gpro-4079.json`); popup states rendered by
  `tests/look-card.sh`, including markup-shaped device names.

## v0.0.0 — 2026-12-14

- Bar widget showing the mouse's battery, read from the kernel's
  `hidpp_battery_*` entry in sysfs: percentage, a bolt while charging,
  urgent colour at 15% or less, dimmed icon when the mouse is off.
- Tooltip with model, status and voltage. English and French.
- Refreshes every minute and on click; reads files only, no root.
