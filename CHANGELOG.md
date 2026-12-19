# Changelog

## v0.9.5 — 2026-12-19

- A steadier time left: while discharging it comes from your long-run
  drain (every drop over 14 days ÷ the hours of use it took), once there
  are 4 h of use and 4 points; nothing before that, instead of a guess.
- The popup keeps the time it shows until a new estimate is more than 15%
  off, so it doesn't flicker.
- Readings are kept 14 days (under 100 KB). A second day of real readings
  joins the test fixtures.

## v0.9.4 — 2026-12-16

- The time left survives the mouse going away: a run carries on across
  its sleeps and switch-offs, and time away isn't counted, so it reads as
  time of use. Plugging in, or a rise in % while away, still starts over.
- A test fixture of real readings (times shifted to 0, battery values only)
  where v0.9.3 showed nothing.

## v0.9.3 — 2026-12-15

- The time left now shows up on a slow-draining mouse: it needs a 1-point
  drop over an hour (was 3 points), fits all the readings, skips 15 min only
  after a real unplug, and shows days ("4d") up to 14 days.
- The service keeps a day of battery readings in
  `~/.local/state/omarchy-mouse/battery.json`, so shell restarts don't start
  the wait over; every bar reads the same file.
- The tooltip says what it waits for.

## v0.9.2 — 2026-12-15

- A **My mouse** issue form for reports from other mice: model, connection,
  `mouse list --json` and `mouse info --json`, what works and what doesn't,
  Omarchy version; labelled `other-mouse`. The README links to it.

## v0.9.1 — 2026-12-15

- GitHub runs the unit tests (Python 3.13, Node 22) on every push to master
  and every pull request, and on demand; README badge. Read-only
  permissions, no secrets, actions pinned to commit SHAs.
- The Node-run suites fail instead of skipping when `MOUSE_REQUIRE_NODE=1`.

## v0.9.0 — 2026-12-15

- Public. The README is written for newcomers: what it does, what it writes
  to your mouse, what setup changes on your system, other mice, with
  current screenshots of the bar and popup.
- The README no longer claims the plugin only reads from the mouse.

## v0.8.1 — 2026-12-15

- Time left on a click: clicking the popup's battery swaps the % for a
  short time left ("14h", "40min") and back. The "· 14 h left" text and the
  bar tooltip's estimate line are gone.

## v0.8.0 — 2026-12-15

- Theme lighting: a Theme button with Omarchy's logo sets the logo to the
  theme's accent, and the service keeps it in step on every theme change
  (`lightingMode` = `theme` on the bar entry). Any other lighting choice
  ends it. The theme-accent swatch is gone.
- Battery time left: "14 h left" or "full in 40 min" in the popup and the
  bar tooltip, from the last hours of readings (in memory only).

## v0.7.0 — 2026-12-15

- Your own colour: a **+** after the swatches opens a picker (hue strip,
  white-to-hue strip, hex field, eyedropper via hyprpicker, Set). Set sends
  it like a swatch (Colour, or Breathe while breathing) and remembers it as
  a seventh swatch, saved as `customColour` on the bar entry.
- Dragging and typing only change the preview; the mouse gets one write.

## v0.6.0 — 2026-12-15

- A lighter popup: battery in the title line, DPI levels across the row
  with a small − / + beside the value, lighting as five icons (Default,
  Off, Colour, Breathe, Cycle). Every button and swatch has a short
  tooltip.
- Firmware, features and the battery alerts line left the popup: see
  `mouse info` and `omarchy-shell keypaa.mouse settings`.
- tests/look-card.sh can render any card file (`CARD=…`), for mockups.

## v0.5.1 — 2026-12-15

- The popup's DPI follows the DPI button under the mouse: it's read again
  when the popup opens and every 2 s while it's open (never over a level
  you're choosing). Reads only.

## v0.5.0 — 2026-12-15

- Battery alerts: once per discharge at your threshold (`lowThreshold`,
  default 15%) and at 5%, re-armed by charging. Optional toasts when the
  mouse connects or disconnects (`notifyConnection`, off by default). They
  come from a background service, one for the whole shell. `mouse
  notify-test` shows each one.
- Lighting fixed: Breathe and Cycle work (effects are sent by their place
  in the mouse's list, not their id), and **Default** puts back the effect
  saved in the mouse's profile. Lighting changes stay through power-off on
  the G Pro, so Default is always there.
- The widget follows the mouse while it charges on the cable: the kernel
  then takes the wireless battery offline and adds a new one, which the
  widget now finds within 10 s (no "disconnected" toast either).
- While charging on the cable, the popup and `mouse` reach the mouse
  through the cable (product C088), so DPI, lighting and details keep
  working; before, they said "asleep".
- Settings set without `--json` (`showPercent false`) now work.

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
