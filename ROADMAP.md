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
Specced: `SPEC.md` §4. Set DPI from the popup or `mouse dpi set`, at once,
without writing to the mouse's memory. Editing the stored levels moves to
v0.7.

### v0.4: report rate
- Read/set polling rate (`0x8060` v0, present): 125 / 250 / 500 / 1000 Hz.

### v0.5: lighting
- Logo LED: off, fixed colour, breathing, cycle (`0x8070` v4 present, plus
  `0x1300` LED control; no `0x8071`), colour
  from the current Omarchy theme as an option.

### v0.6: notifications
- Possibly as a `service` entry point (Omarchy runs those in the background).
- Low-battery notification (once per discharge, threshold configurable).
- Connected / disconnected toast.

### v0.7: buttons and profiles
- Edit the onboard profile: its 5 DPI levels (flash write, with CRC),
  report rate, buttons; switch profiles. The G Pro keeps a factory profile
  as a fallback. Scope decided after v0.3.

### v1.0: other mice
- Capabilities fully driven by the feature table; `devices/` for quirks.
