# Roadmap

Small tagged versions. Each one ships with its spec (written first), tests
and a CHANGELOG entry. Later versions are sketches until we reach them.

### v0.0: battery in the bar
Shipped. Read-only, from sysfs, no root, no helper. `SPEC.md` §4.

### v0.1: talk HID++ (read-only)
Shipped. `SPEC.md` §4. udev rule, `bin/mouse info`, popup with name,
firmware and feature table.

### v0.2: install, fitted into Omarchy
Getting from nothing to a working plugin in one step, the Omarchy way.

- `omarchy plugin add https://github.com/keypaa/omarchy-mouse` installs it,
  `omarchy plugin update keypaa.mouse` updates it, `omarchy plugin remove`
  removes it cleanly. Checked against Omarchy's plugin schema and lifecycle.
- `install.sh` / `install.sh --uninstall`, same shape as `keys`: idempotent,
  symlinks only, never replaces what it didn't make. Links `mouse` into
  `~/.local/bin`, links the plugin folder when cloned elsewhere, puts the
  widget on the bar, and checks the udev rule.
- The udev rule from the popup, without a terminal: "Set up" runs a small
  root helper through `pkexec` (Omarchy's polkit dialog, as its fingerprint
  setup does), which installs the rule, reloads udev and triggers hidraw.
  This revises principle 2: the shell never runs sudo, but may ask polkit,
  and only on a click.
- Uninstall removes the rule the same way (asks first).
- A skill (`skill/SKILL.md`, installed for coding agents like `keys`'s) so
  an agent knows `mouse list/info/setup`, the exit codes, and that it must
  never write to the mouse beyond the CLI's own commands. It grows with each
  version's commands.
- README with install, uninstall and what the rule grants.

### v0.3: DPI
- Read sensor DPI list and current DPI (feature `0x2201` v1, present on the
  G Pro per the v0.1 probe).
- Change DPI from the popup (presets plus a slider in the mouse's steps).
- Handle onboard-profile mode (`0x8100`): settings applied in host mode, or
  written to the active profile. Decide after probing.

### v0.4: report rate
- Read/set polling rate (`0x8060` v0, present): 125 / 250 / 500 / 1000 Hz.

### v0.5: lighting
- Logo LED: off, fixed colour, breathing, cycle (`0x8070` v4 present, plus
  `0x1300` LED control; no `0x8071`), colour
  from the current Omarchy theme as an option.

### v0.6: notifications
- Low-battery notification (once per discharge, threshold configurable).
- Connected / disconnected toast.

### v0.7: buttons and profiles
- Remap buttons, switch onboard profiles. Scope decided after v0.3.

### v1.0: other mice
- Capabilities fully driven by the feature table; `devices/` for quirks.
