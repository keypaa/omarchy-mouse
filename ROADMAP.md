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
Shipped 2026-12-15. Low battery (at your threshold and at 5%), and
opt-in connected / disconnected toasts, from a `service` that runs once for
the whole shell. Reads sysfs only. Also fixes lighting: breathe, cycle and
a Default button (effects are sent by position).

### v0.6: a lighter popup
Shipped: essentials only, icons and tooltips; details moved to `mouse info`.

### v0.7: your own colour
Shipped: a picker with hex field and eyedropper; one remembered colour.

### v0.8: Theme mode and battery time left
Shipped. The time-left estimate is still to be checked on the real mouse.

### v0.9: public release
Cleanup for others to install: licence, README screenshots and install from
`omarchy plugin add`, fixtures and docs checked for anything personal, repo
made public (the user flips the switch).

### v1.0: other mice
- Capabilities fully driven by the feature table; `devices/` for quirks.

### Later: live report rate (blocked)
The G Pro refuses a live rate change in onboard mode (gate of the first
v0.4 spec, `SPEC.md` §4). Possible only if host mode turns out to be undone
by a power-off, which needs the user's go-ahead to check.

### Dropped: buttons and profiles (was v0.6)
Out of scope (the user, 2026-12-15): this G Pro uses a single profile and
only its two side buttons beyond the basics, so showing or remapping them
adds nothing. Editing profiles would also write flash, which the write rule
forbids.
