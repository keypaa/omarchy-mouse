# Changelog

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
