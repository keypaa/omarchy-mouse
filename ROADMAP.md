# Roadmap

Small tagged versions. Each one ships with its spec (written first), tests
and a CHANGELOG entry. Later versions are sketches until we reach them.

### v0.0: battery in the bar
Read-only, from sysfs, no root, no helper. Full spec in `SPEC.md` §4.

### v0.1: talk HID++ (read-only)
- udev rule (`TAG+="uaccess"` for `046d` hidraw), installed once by the user.
- `bin/mouse probe --json`: device name, firmware, and the HID++ feature
  table the mouse reports.
- Popup card on click: name, battery, firmware, supported features.
- Unit tests for HID++ framing against recorded replies from this mouse.

### v0.2: DPI
- Read sensor DPI list and current DPI (feature `0x2201`, to be confirmed by
  the v0.1 probe).
- Change DPI from the popup (presets plus a slider in the mouse's steps).
- Handle onboard-profile mode (`0x8100`): settings applied in host mode, or
  written to the active profile. Decide after probing.

### v0.3: report rate
- Read/set polling rate (`0x8060`): 125 / 250 / 500 / 1000 Hz.

### v0.4: lighting
- Logo LED: off, fixed colour, breathing, cycle (`0x8070`/`0x8071`), colour
  from the current Omarchy theme as an option.

### v0.5: notifications
- Low-battery notification (once per discharge, threshold configurable).
- Connected / disconnected toast.

### v0.6: buttons and profiles
- Remap buttons, switch onboard profiles. Scope decided after v0.2.

### v1.0: other mice
- Capabilities fully driven by the feature table; `devices/` for quirks.
- Install with `omarchy plugin add <git-url>`.
