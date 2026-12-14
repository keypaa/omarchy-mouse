# Changelog

## v0.0.0 — 2026-12-14

- Bar widget showing the mouse's battery, read from the kernel's
  `hidpp_battery_*` entry in sysfs: percentage, a bolt while charging,
  urgent colour at 15% or less, dimmed icon when the mouse is off.
- Tooltip with model, status and voltage. English and French.
- Refreshes every minute and on click; reads files only, no root.
