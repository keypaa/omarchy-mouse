---
name: mouse
description: Use when asked about the user's Logitech wireless mouse (G Pro Wireless first) on Omarchy, or about the keypaa.mouse bar plugin - its battery, battery alerts, DPI, lighting, firmware, features, setup, permissions, or why the plugin cannot read the mouse. Explains the `mouse` CLI, its exit codes, and what an agent may and may not do.
---

# mouse (keypaa.mouse)

An Omarchy bar plugin and a CLI for Logitech HID++ mice. This file lives in
the plugin folder only (`~/.config/omarchy/plugins/keypaa.mouse/SKILL.md`);
it is deliberately not installed into any global skills folder.

## Commands

`mouse` is `bin/mouse` in the plugin folder, linked to `~/.local/bin/mouse`
by `mouse setup`. Every command takes `--json`.

| command | what it does |
|---|---|
| `mouse list` | HID++ mice found: hidraw node, product id, online |
| `mouse info` | name, type, HID++ version, firmware, feature table. `--serial` adds identifiers; don't pass it unless the user asks |
| `mouse dpi` | current and default DPI, the supported range, and the onboard profile's levels |
| `mouse dpi set <value>` | sets the DPI live (until the mouse powers off; its DPI button returns to the profile's levels). Only when the user asks for a DPI |
| `mouse led` | LED zones, their effects, and the effect each starts with at power-on |
| `mouse led set off\|fixed\|breathe\|cycle\|default [#rrggbb] [--period ms]` | sets the logo LED. It stays through power-off; `default` restores the profile's own effect. Only when the user asks for it |
| `mouse notify-test` low\|critical\|connected\|disconnected | asks the running service to show that notification (no battery change needed). Exit 1 if the service doesn't answer: the plugin is disabled, or the shell needs `omarchy restart shell` |
| `mouse status` | what is set up: bar widget, CLI link, udev rule, access |
| `mouse setup` | links the CLI and installs the udev rule (password dialog; `--sudo` in a terminal; `--no-root` skips the rule) |
| `mouse uninstall` | removes the CLI link and the udev rule; run before `omarchy plugin remove keypaa.mouse` |

## Exit codes

| code | meaning |
|---|---|
| 0 | ok |
| 1 | failed |
| 2 | no mouse found |
| 3 | no permission: run `mouse status`, then `mouse setup` |
| 4 | mouse not answering: asleep or off, ask the user to move it |
| 5 | cancelled: the user dismissed the password dialog; don't retry on your own |
| 6 | invalid value, refused before anything was sent: check `mouse dpi` or `mouse led` |

## Rules for agents

- **Writes only on request.** The CLI reads through an allow-list in
  `mouselib/hidpp.py`, and writes through a separate one that holds only
  setSensorDpi and setZoneEffect (flag 0, never the "save" flag). DPI is
  undone by a power-cycle; lighting is not, so `mouse led set default`
  must always remain available to put back the profile's effect. Nothing
  writes the onboard profile. Run `mouse dpi set`
  or `mouse led set` only when the user asks for that change. Never write HID++ reports to `/dev/hidraw*` yourself, and
  never widen either list without the user's request.
- **Root only on request.** `mouse setup`, `mouse uninstall` and
  `bin/mouse-root` change `/etc/udev/rules.d`. Run them only when the user
  asks, and say a password prompt will appear.
- **Never write inside the plugin folder** (except when developing it):
  `omarchy plugin update` refuses a folder with local changes.
- Battery comes from the kernel, not the CLI:
  `/sys/class/power_supply/hidpp_battery_*/capacity`. No `hidpp_battery_*`
  while the receiver still lists the mouse means the mouse is off or out of
  range.
- Notifications come from the plugin's service (`Service.qml`, one per
  shell). Settings, on the bar entry: `lowThreshold` (15), `notifyLow`
  (true), `notifyConnection` (false), `customColour` ("", the popup's
  own colour, `#rrggbb`; the popup saves it on Set), `lightingMode`
  ("" or `theme`: the service sets the logo to the theme's accent on each
  theme change; the popup's Theme button sets it, any other lighting choice
  clears it), set with `omarchy bar set
  keypaa.mouse <key> <value>`; only when the user asks. Read the values
  in effect with `omarchy-shell keypaa.mouse settings` (JSON). The popup
  no longer shows alerts, firmware or features: answer those from this
  command and `mouse info`.

## Diagnosing "the plugin can't read the mouse"

1. `mouse status`: anything not `ready`? `mouse setup` fixes the CLI and
   rule.
2. `mouse list`: empty means the receiver is unplugged or the mouse isn't
   paired; `offline` means it's off.
3. `mouse info`: exit 4 means asleep or off; exit 3 means the ACL isn't
   applied (a `rule: ready` with `access: missing` usually clears with
   `mouse setup` again, which re-triggers udev).

Spec and roadmap: `SPEC.md`, `ROADMAP.md` in the same folder.
