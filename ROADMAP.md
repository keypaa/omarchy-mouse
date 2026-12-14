# Roadmap

Small tagged versions. Each one ships with its spec (written first), tests
and a CHANGELOG entry. Later versions are sketches until we reach them.

### v0.0: battery in the bar
Shipped. Read-only, from sysfs, no root, no helper. `SPEC.md` §4.

### v0.1: talk HID++ (read-only)
Shipped. `SPEC.md` §4. udev rule, `bin/mouse info`, popup with name,
firmware and feature table.

### v0.2: install, fitted into Omarchy
Shipped: `SPEC.md` §4. `omarchy plugin add` works end to end, setup from
the popup through polkit, `install.sh`, clean uninstall, a `SKILL.md` kept
in the plugin folder (not installed globally), and a `showPercent` option
to hide the percentage (hover shows it).

### v0.3: live DPI
Shipped 2026-12-14. Set DPI from the popup or `mouse dpi set`, at once,
without writing to the mouse's memory. Editing the stored levels moves to
v0.7.

### v0.4: lighting
Shipped 2026-12-14. Logo LED off or a fixed colour (your theme's accent
first), live like DPI.

### v0.5: notifications
- Possibly as a `service` entry point (Omarchy runs those in the background).
- Low-battery notification (once per discharge, threshold configurable).
- Connected / disconnected toast.

### v0.6: buttons and profiles
- Reading and showing the onboard profiles (buttons, levels, rate).
  Editing them writes flash, which the write rule forbids unless the user
  changes it.

### v1.0: other mice
- Capabilities fully driven by the feature table; `devices/` for quirks.

### Later: live report rate (blocked)
The G Pro refuses a live rate change in onboard mode (gate of the first
v0.4 spec, `SPEC.md` §4). Possible only if host mode turns out to be undone
by a power-off, which needs the user's go-ahead to check.

### Later: breathe and cycle on the logo
Refused or dark on the G Pro with speeds 4000 / 8000 (`SPEC.md` §4 v0.4).
Next try, only with the user's go-ahead: the speeds the mouse's effect info
gives (1000 for cycle, 60 for breathe), each checked by eye and undone by a
power-cycle.
