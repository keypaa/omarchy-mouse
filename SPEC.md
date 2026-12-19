# Mouse plugin: specification

An Omarchy shell plugin that shows and controls a Logitech G Pro Wireless
from the bar, designed so other HID++ mice can be added later without
rewriting it.

Id: `keypaa.mouse` (not tied to "G Pro" so it can grow). Source lives in
`~/Work/mouse`, symlinked to `~/.config/omarchy/plugins/keypaa.mouse`.

## 1. What we found on this machine (2026-12-14)

| Thing | Value |
|---|---|
| Receiver | Logitech Lightspeed, USB `046d:c539`, 3 hidraw nodes (`hidraw0..2`) |
| Mouse | G Pro Wireless, HID `046d:4079`, `hidraw3`, phys `…/input2:1` (device index 1 on the receiver) |
| Kernel driver | `logitech-hidpp-device`, already talks HID++ 2.0 to the mouse |
| Battery (no root) | `/sys/class/power_supply/hidpp_battery_0/`: `capacity` 56, `status` Discharging, `voltage_now` 3838000, `online` 1, `model_name` "G Pro Wireless Gaming Mouse", `serial_number` |
| Raw access | `/dev/hidraw*` are `root:root 0600`; sudo needs a password |
| Tooling | no solaar, libratbag or piper installed; `hidapi` C lib present, no Python binding |

Consequences:

- **Battery needs nothing**: sysfs is world-readable and kept current by the
  kernel driver.
- **Everything else (DPI, report rate, LEDs, buttons)** needs HID++ writes to
  `hidraw3`, so the user must install a udev rule once (with sudo) that
  grants their seat access to Logitech hidraw nodes.

## 2. Principles (hold in every version)

1. **Read-only until asked.** A version only writes to the mouse when that
   version's spec says so, and every write is triggered by the user.
2. **No root at runtime.** The shell never runs sudo. Root is needed once,
   to install the udev rule, and the user does it themself.
3. **No extra packages.** Python stdlib and the shell's QML only; HID++ is
   spoken over `/dev/hidraw` with plain `os.read`/`os.write`.
4. **Find features, don't assume them.** The helper asks the mouse which
   HID++ features it has (feature `0x0001`) and the UI shows only what the
   mouse supports. That is how a second mouse gets support.
5. **Absent is normal.** Mouse off, asleep, receiver unplugged: the widget
   shows that state calmly, never errors.
6. **Untrusted text stays plain.** Device names and helper output go
   through `Text.PlainText`.

## 3. Architecture

```
keypaa.mouse/
  manifest.json
  BarWidget.qml        bar icon + battery, opens the popup
  Popup*.qml           details and controls (v0.1+)
  i18n/en.json, fr.json
  bin/mouse            Python CLI, stdlib only (v0.1+), JSON out
  mouselib/            HID++ 2.0 transport, feature lookup, per-feature readers
  devices/             per-device quirks, keyed by HID product id (4079 first)
  udev/70-keypaa-mouse.rules
  tests/               unittest for the protocol (python3 -m unittest discover -s tests),
                       look-states.sh / look-card.sh for the widget and popup
  SPEC.md ROADMAP.md CHANGELOG.md
```

- **v0.0** reads sysfs straight from QML; there is no helper yet.
- **From v0.1** the widget calls `bin/mouse <cmd> --json` and renders its
  answer. The CLI is also usable on its own in a terminal.
- **HID++ layer**: long reports (`0x11`, 20 bytes) written to the mouse's
  own hidraw node (the receiver's driver routes them to the right device),
  `feature index = Root.getFeature(featureId)`, a software id in the low
  nibble to match replies to our requests, a 1s timeout, and error replies
  (`0xFF`) turned into readable errors. The kernel driver keeps the device
  open too; we only send requests and match our own replies.

## 4. Per-version specs

Each version gets a section here with **scope**, **out of scope** and
**acceptance criteria**, written and agreed before code. `ROADMAP.md` keeps
the one-paragraph sketches of the versions not specced yet.

### v0.0: battery in the bar

**Scope**

- A bar widget: a mouse glyph plus the battery percentage (`󰍽 56%`).
- Reads `/sys/class/power_supply/hidpp_battery_*`, picking the entry whose
  `model_name` contains "G Pro" (fallback: the first `hidpp_battery_*` with
  `scope` = Device).
- Refreshes every 60s, and right away when clicked.
- States:
  - **normal**: glyph + `NN%`
  - **charging** (`status` = Charging or Full): charging glyph
  - **low** (≤ 15% and not charging): drawn `active` (urgent colour)
  - **absent** (no entry, or `online` = 0): dimmed glyph, no percentage
- Tooltip: model name, percentage, status, voltage in V (`3.84 V`).
- English and French strings.

**Out of scope**: the helper CLI, udev rule, popup, notifications, any write.

**Acceptance criteria**

1. `omarchy plugin validate` passes.
2. `omarchy agent look plugin` renders each state (normal, charging, low,
   absent) via `--set live=false …` without QML errors
   (`tests/look-states.sh`).
3. Put on the bar, it shows the same percentage as
   `cat /sys/class/power_supply/hidpp_battery_0/capacity`.
4. Turning the mouse off shows **absent** within 60s; turning it back on
   shows the percentage again within 60s.
5. No process is started: the widget reads files only.

### v0.1: talk HID++ (read-only)

First direct contact with the mouse: find it, ask what it is and what it can
do, show that in a popup. Nothing is written to the mouse's settings.

**Facts this rests on** (checked 2026-12-14, without root)

- The mouse's own node (`hidraw3`, driver `logitech-hidpp-device`, HID id
  `0003:046D:4079`) declares HID++ report ids `0x10` (short, 7 bytes) and
  `0x11` (long, 20 bytes). The receiver's node (`hidraw2`) has them too.
- Its udev parent chain carries `ATTRS{idVendor}=="046d"`; no rule on this
  machine gives the user access to it yet.
- Unverified until the first probe: the feature list. Expected on a G Pro
  Wireless: `0x0000` Root, `0x0001` FeatureSet, `0x0003` DeviceInformation,
  `0x0005` DeviceName, `0x1001` BatteryVoltage, `0x1D4B` WirelessStatus,
  `0x2201` AdjustableDPI, `0x8060` ReportRate, `0x8070` ColorLedEffects,
  `0x8100` OnboardProfiles. v0.1 records what is really there.

**Scope**

1. **Access, once.** `udev/70-keypaa-mouse.rules`:
   `SUBSYSTEM=="hidraw", ATTRS{idVendor}=="046d", TAG+="uaccess"`, which
   gives the logged-in user (and only while logged in) read/write on Logitech
   hidraw nodes, the same scope Solaar's rule uses. `bin/mouse setup` prints
   the three commands to install it (copy, `udevadm control --reload`,
   `udevadm trigger`); it never runs sudo itself.
2. **Finding the mouse.** Walk `/sys/class/hidraw/*/device/uevent`, keep
   nodes whose `HID_ID` vendor is `046D` and whose driver is
   `logitech-hidpp-device` (a device, not a receiver). Prefer product `4079`.
3. **Transport** (`mouselib/hidpp.py`): send long reports, read with
   `select` and a 1s timeout, match on report id + feature index +
   function + our software id (`0xA`); skip anything else (the kernel's
   replies, notifications). HID++ error replies (`0xFF`) become typed errors.
4. **Read-only by construction.** The transport holds an allow-list of
   `(featureId, function)` pairs and refuses anything else before writing:
   - Root `0x0000`: getFeature (0), getProtocolVersion (1)
   - FeatureSet `0x0001`: getCount (0), getFeatureId (1)
   - DeviceInformation `0x0003`: getDeviceInfo (0), getFwInfo (1),
     getSerialNumber (2) when present
   - DeviceName `0x0005`: getCount (0), getDeviceName (1), getType (2)
5. **CLI** `bin/mouse` (Python 3 stdlib, run with `-I`):
   - `mouse list [--json]`: HID++ mice found, with node, product id, online.
   - `mouse info [--json]`: name, type, protocol version, firmware entities
     (type, name, version, build), model id, and the feature table (id,
     index, version, flags obsolete/hidden/engineering, a readable name for
     known ids). Serial only with `--serial`, never by default.
   - `mouse setup`: the udev install commands, and whether access works now.
   - Exit codes: 0 ok, 2 no mouse found, 3 no permission (rule missing), 4
     mouse not answering (off or asleep), 1 anything else. `--json` errors
     are `{"error": code, "message": "..."}` on stdout.
6. **Popup** (`PopupCard`, opens on left click; right click refreshes):
   - Header: device name (from HID++, plain text), battery line from v0.0.
   - Firmware version, protocol version.
   - "N features": a compact list of names, unknown ids shown as hex.
   - **No access** state (exit 3): a short explanation and a button that
     copies the install command to the clipboard.
   - **Not answering** state (exit 4): "Mouse asleep or off" and the v0.0
     battery line if sysfs still has it.
   - Runs `bin/mouse info --json` only when the popup opens (and on right
     click), with a 3s process timeout. The result is kept until the mouse
     reconnects (sysfs `online` goes 0 → 1) so reopening is instant.
7. **Fixtures.** `tests/fixtures/gpro-4079.json`: the request/reply pairs
   from the first real probe of this mouse (serial removed), so tests run
   without hardware.

**Out of scope**: any write to mouse settings (DPI, rate, LEDs come in
v0.2+), notifications, the receiver's own registers (HID++ 1.0), other
mice beyond "the list works", changing how the bar's battery is read.

**Acceptance criteria**

1. Without the rule: `mouse info` exits 3 with a message naming
   `mouse setup`; the popup shows the no-access state; nothing crashes.
2. After installing the rule (by you, with sudo) and replugging the
   receiver: `ls -l /dev/hidraw3` shows an ACL for your user, and
   `mouse info` exits 0 and prints the name "G Pro…", firmware and a feature
   table that includes at least `0x0000`, `0x0001`, `0x0005`.
3. Mouse switched off: `mouse info` exits 4 within 2s; the popup shows
   "asleep or off".
4. `python3 -m unittest discover -s tests` passes without the mouse, using the fixtures: framing,
   reply matching (a stray kernel reply and a notification are skipped),
   error replies, timeouts, and **every non-allow-listed function is
   refused before anything is written**.
5. The serial number appears nowhere unless `--serial` is passed (test).
6. Device text with markup (`<img src=…>`) renders as plain text in the
   popup (QML check with `--set`).
7. With the popup closed, the widget starts no process (same as v0.0).
8. `tests/look-states.sh` also renders the popup states: info, no access,
   not answering. The popup's content is `InfoCard.qml`, rendered by
   `tests/look-card.sh` (the bar preview only grabs the bar strip).

### v0.2: install, fitted into Omarchy

From nothing to a working plugin in one step, through Omarchy's own plugin
commands, and back out cleanly.

**Facts this rests on** (read from Omarchy's scripts, 2026-12-14)

- `omarchy plugin add <url>` clones into `~/.config/omarchy/plugins/<id>`,
  validates, enables, and asks for the bar section. It runs **no script from
  the plugin**: anything beyond the QML must be finished by the plugin.
- `omarchy plugin update <id>` is `git fetch` + `merge --ff-only`, then
  validate (rolled back if it fails). It refuses when the folder has local
  changes: **the plugin must never write inside its own folder**.
- `omarchy plugin remove <id>` disables and deletes the folder (or unlinks a
  symlinked one). It has **no uninstall hook**: whatever we put outside the
  folder stays unless we remove it first.
- Omarchy's root helpers run through `pkexec`, and Omarchy's polkit agent
  shows the password dialog. Its own helpers ship polkit policies in
  `/usr/share/polkit-1/actions`, which only a package can add; a plugin's
  helper uses polkit's generic exec action (admin password every time).
  Exit 126 means the dialog was dismissed: a change of mind, not a failure.
- `keys` sets the pattern: `install.sh [--uninstall]`, idempotent,
  symlinks only, and a "Set up" row in its panel that runs it. (Its skill
  is installed globally; this plugin's is not: see scope 7.)

- Found while building: Omarchy does not load fresh QML for **any** local
  plugin, even after `reloadPlugins`: its reload calls
  `Qt.clearComponentCache()` only if it exists, and it doesn't in QML
  (`shell.qml:1689`). Its watcher (`inotifywait -r`) also doesn't follow
  symlinks, so edits in a linked clone trigger nothing. Only
  `omarchy restart shell` loads new code. Tracked upstream as
  omacom/omarchy#6981 (fix: #8766, open). Settings still apply live, so
  users are unaffected; it matters when developing and after an
  `omarchy plugin update`.

**Principle 2, revised**: the shell never runs sudo. It may ask polkit, only
when the user clicks a button that says so, and only to run
`bin/mouse-root`.

**Scope**

1. **What "set up" means.** Three pieces, each checked by
   `mouse status [--json]`:
   | piece | where | needs root |
   |---|---|---|
   | plugin on the bar | `omarchy plugin` / `omarchy bar put` | no |
   | CLI | `~/.local/bin/mouse` → `bin/mouse` | no |
   | udev rule | `/etc/udev/rules.d/70-keypaa-mouse.rules`, same bytes as ours | yes |
   `status` also reports whether access to the mouse actually works, and
   flags a rule that differs from ours (an old version) as "outdated".
2. **Root helper** `bin/mouse-root install | uninstall`: bash, no other
   arguments, writes the rule from its own embedded copy (a test keeps it
   byte-identical to `udev/70-keypaa-mouse.rules`), then
   `udevadm control --reload` and
   `udevadm trigger --subsystem-match=hidraw --action=change`, so the ACL
   applies **without replugging the receiver**. On uninstall it first
   clears the ACLs on Logitech hidraw nodes (`setfacl -b`): a change event
   re-applies uaccess for rules that exist but never takes an ACL back, so
   without this, access would outlive the rule until a replug (found while
   testing). Refuses to run unless root.
   Prints one line per step for the caller to show.
3. **`mouse` commands** (user level):
   - `mouse setup`: links the CLI, then installs the rule through
     `pkexec bin/mouse-root install` when there is a display, else prints
     the `sudo bin/mouse-root install` line. `--no-root` skips the rule.
   - `mouse uninstall`: removes the CLI link (only if it is ours: a link
     that points into this folder), then the rule via `pkexec`, then
     prints `omarchy plugin remove keypaa.mouse` as the last step.
   - `mouse status [--json]`: the table in (1).
4. **`install.sh [--uninstall]`** for a clone outside the plugins folder
   (like `~/Work/mouse`): links the plugin folder into
   `~/.config/omarchy/plugins/keypaa.mouse` (unless it is already that
   folder), runs `mouse setup` (sudo in the terminal, since a person is
   there), and `omarchy bar put keypaa.mouse --section right`. Idempotent;
   never replaces a file or link it did not make; `--uninstall` undoes each
   step, mirroring `mouse uninstall`.
5. **Popup "Finish setup"**: when `mouse status` says something is missing,
   the popup leads with a short checklist and one **Set up** button. It
   links the CLI and asks polkit for the rule; a dismissed dialog (126)
   leaves the checklist as it was, quietly.
   This replaces v0.1's "copy install command" button; the copyable command
   stays as a small fallback line for when polkit is unavailable.
   The popup runs `mouse status --json` every time it opens (setup can
   change outside the popup, as `mouse uninstall` does); only the mouse's
   details are cached until it reconnects.
6. **Never write in the plugin folder.** `bin/mouse` sets
   `sys.dont_write_bytecode`; nothing else writes there. A test runs every
   command against a clean checkout and checks `git status` is still clean.
7. **Skill, in the plugin folder only**: `SKILL.md` at the root of the
   plugin, nothing installed into `~/.agents/skills` or `~/.claude/skills`.
   Global skill folders would grow by one per plugin and every agent would
   load them all; an agent that needs this one finds it where it is working
   (`~/.config/omarchy/plugins/keypaa.mouse/SKILL.md`), and `mouse --help`
   points to it. Contents: what `mouse` does, its commands and exit
   codes, when to use `status`/`setup`, and the rules: never write HID++ to
   the mouse yourself, never run `bin/mouse-root` without the user's ask,
   read-only until a version adds a write command. It grows with each
   version.
8. **Widget options, the Omarchy way** (added 2026-12-14 at the user's
   request): `omarchy bar set keypaa.mouse showPercent false` hides the
   percentage, leaving the icon; hovering shows it in the tooltip (as it
   already does). The icon still turns urgent when low and keeps the bolt
   while charging. `lowThreshold` (v0.0) is set the same way. Both apply
   live, without a reload. Default: percentage shown.
9. **Repository**: `README.md` (what it is, a screenshot, both install
   paths, uninstall, what the rule grants), `LICENSE` (MIT, as the manifest
   already says).

**Out of scope**: translations beyond English and French (Omarchy has 50;
tracked separately), packaging in AUR or omarchy-pkgs, a polkit policy of
our own (needs a package), any write to the mouse.

**Acceptance criteria**

1. In a throwaway `HOME` (a test), `omarchy plugin add <local clone>
   --enable --yes` succeeds, and `omarchy plugin validate` passes.
2. With nothing set up, the popup shows the checklist; **Set up** asks for
   the password once, and afterwards `mouse status` reports all pieces but
   ready, and `mouse info` works **without replugging**.
3. Dismissing the password dialog leaves everything as it was, with no
   error shown.
4. `omarchy plugin update keypaa.mouse` succeeds after the plugin has been
   used (popup opened, `info`, `status`): the folder stays clean.
5. `mouse uninstall` then `omarchy plugin remove keypaa.mouse` leaves no
   file or link of ours behind (checked: `~/.local/bin`,
   `/etc/udev/rules.d`).
6. `install.sh` run twice changes nothing the second time; `install.sh
   --uninstall` run twice likewise; neither touches a file it did not make
   (tested with a pre-existing `~/.local/bin/mouse` of someone else's).
7. `bin/mouse-root` refuses without root, and its embedded rule matches
   `udev/70-keypaa-mouse.rules` byte for byte (tests).
8. `SKILL.md` has valid frontmatter (`name`, `description` saying when to
   use it), names every `mouse` command and exit code (a test compares it
   with the CLI's), and nothing of ours appears in `~/.agents/skills` or
   `~/.claude/skills` after setup.
9. All earlier tests still pass; `tests/look-states.sh` renders the new
   checklist state.
10. With `showPercent false` the bar shows only the icon (rendered for
    normal, charging and low), the tooltip still gives the percentage, and
    `omarchy bar set keypaa.mouse showPercent true` brings it back live.

### v0.3: live DPI

The first version that writes to the mouse: set its DPI from the popup or
the CLI, right away, without touching its memory. Chosen by the user
(2026-12-14) over editing the stored levels (flash) and host mode.

**Facts this rests on** (read-only probe of this G Pro, 2026-12-14)

| what | read | value |
|---|---|---|
| sensors | `0x2201` getSensorCount | 1 |
| DPI range | `0x2201` getSensorDpiList(0) → `0064 e032 6400` | 100–25600, step 50 (`0xE000` marks a step) |
| current DPI | `0x2201` getSensorDpi(0) → `0640 0320` | 1600 now, sensor default 800 |
| onboard mode | `0x8100` v0 getOnboardMode | 1 = onboard profiles on (2 would be host) |
| active profile | `0x8100` getCurrentProfile | sector 1; directory: profile 1 on, 2–5 off |
| profile 1 | `0x8100` memoryRead(1, 0..47) | DPI levels 400 / 800 / 1600 / 3200 / 6400, default level 1 (800), report rate byte 1 (1 ms) |
| DPI level | `0x8100` fn 9 | read 0 while the mouse was at 1600 (level 2): **not trusted** on `0x8100` v0, not used |
| report rate | `0x8060` getReportRateList / getReportRate | `0x8B`: 125/250/500/1000 Hz; now 1000 (for v0.4) |

Unverified until the gate in scope 1: whether `setSensorDpi` takes effect
while onboard profiles are on. Solaar's documentation suggests it may need
host mode on some mice.

**Principle 1, made concrete for writes**: every write is (a) on the
allow-list as a *setter*, separate from the getters, (b) sent only through
a call that says it writes (`write=True`), never as a side effect of
reading, (c) checked against the range the mouse reported before sending,
and (d) read back afterwards. Nothing in v0.3 can write to flash or change
the onboard mode.

**Scope**

1. **Gate, before any UI**: with the user's go-ahead, send one
   `setSensorDpi` (e.g. 800) from a scratch script, read it back, and have
   the user confirm the pointer speed changed; then set it back to the value
   read before. If it doesn't take effect in onboard mode, stop and respec
   (host mode or stored levels).
2. **Allow-list**: getters `0x2201` 0/1/2, `0x8100` 0/2/4/5 (profile
   description, onboard mode, current profile, memoryRead); one setter,
   `0x2201` 3 (setSensorDpi). Setters are a separate set; `request()`
   refuses a setter unless called with `write=True`, and refuses a getter
   called with it. `0x8100` 1, 3, 6, 7, 8 (mode, profile, memory writes)
   stay refused (test).
3. **Reading** (`mouselib/dpi.py`): sensor count; the DPI list decoded
   (values, or ranges with a step); current and default DPI; and, when
   onboard profiles are on, the active profile's five levels and default
   level, read from memory (sector from getCurrentProfile, 16-byte reads,
   format `0x03`: rate, default index, shift index, 5 × DPI little-endian;
   `0xFFFF`/`0` = unused level). Any other profile format: no levels, not
   an error.
4. **Writing**: `set_dpi(value)`: sensor 0 only; value must fit the list
   (in a range and on its step, or one of the listed values), else refused
   before writing; after sending, getSensorDpi must return it, else an
   error that says what the mouse reports instead.
5. **CLI**:
   - `mouse dpi [--json]`: current, default, range/step, profile levels,
     onboard mode, and a note that live changes last until power-off.
   - `mouse dpi set <value> [--json]`: sets it, prints the read-back.
   - New exit code 6: invalid value (refused before writing).
6. **Popup**: a DPI section in the ok state, only when the mouse has
   `0x2201` (principle 4).
   - The current DPI, large, between − and + buttons (one step, 50),
     clamped to the range; scrolling over the value steps it too. Steps
     within 400 ms are combined into one write.
   - One button per profile level (400 … 6400), the current one marked.
   - (Changed while building: no number field. `PopupCard` is a
     `PopupWindow` without keyboard focus, so a field couldn't be typed in.
     `mouse dpi set` covers exact values.)
   - A dim line: "Until the mouse powers off. Its DPI button switches back
     to these levels."
   - While applying: the buttons disabled; on error: one line with the
     reason. Opening the popup reads DPI (part of `info`), never writes.
7. **SKILL.md**: the two `dpi` commands, exit 6, and the rule that `dpi
   set` runs only when the user asks for a DPI.
8. **Fixtures**: the probe's getter exchanges for DPI and the profile added
   to `tests/fixtures/gpro-4079.json` (no identifiers in these).

**Out of scope**: writing the stored levels (flash) or switching the
onboard mode (a later version, with profiles); re-applying a live DPI after
reconnect; showing DPI in the bar; a second sensor; report rate (v0.4).

**Acceptance criteria**

1. The gate (scope 1) passes on this G Pro, with the user's confirmation.
2. `mouse dpi` shows: current 1600 (or whatever level the button left),
   default 800, 100–25600 step 50, levels 400/800/1600/3200/6400.
3. `mouse dpi set 1200` changes the pointer speed at once; `mouse dpi`
   then reads 1200.
4. Pressing the mouse's DPI button afterwards moves to a profile level, and
   reopening the popup shows that value.
5. Power-cycling the mouse brings back the profile's default (800).
   (Checked with the user.)
6. `mouse dpi set` refuses 99, 25650, 1225, `abc` and `-5` with exit 6 and
   writes nothing (test: no report sent).
7. Unit tests: setter refused without `write=True`; getter refused with it;
   flash and mode functions refused in every form; read-back mismatch is an
   error; DPI list decoding (ranges, steps, plain lists); profile decoding
   from the recorded bytes.
8. Popup: the DPI section renders for normal, applying and error states,
   and a level button sets that DPI on the real mouse.
9. All earlier tests and `tests/lifecycle.sh` still pass.

### Report rate (blocked, moved after v1.0)

**Gate result (2026-12-14): failed.** In onboard mode this G Pro answers
setReportRate with "invalid argument" for every value, its current 1 ms
included, so the rate can only come from the profile. Nothing changed on the
mouse. The only ways to change it (writing the profile to flash, or host
mode) break the rule below, so report rate is not built.

**Rule for every write (the user, 2026-12-14)**, added to principle 1:
- never write to the mouse unasked: only writes the user asked for, or a
  spec step naming that exact write;
- only writes the mouse undoes by itself: lost at power-off, back to its own
  settings. Nothing in flash, nothing persistent, no mode the mouse keeps.

The spec as approved, kept for the record:

Set how often the mouse reports its movement (125 / 250 / 500 / 1000 Hz),
from the popup or the CLI, the same way v0.3 sets DPI: live, nothing written
to the mouse's memory.

**Facts this rests on** (read-only probe, 2026-12-14)

| what | read | value |
|---|---|---|
| rates | `0x8060` v0 getReportRateList → `0x8B` | bit n set = n+1 ms: 1, 2, 4, 8 ms = 1000, 500, 250, 125 Hz |
| current | `0x8060` getReportRate → `0x01` | 1 ms = 1000 Hz |
| profile 1 | byte 0 of the profile (v0.3 decoding) | `0x01` = 1 ms, the rate at power-on |
| onboard mode | `0x8100` getOnboardMode | 1 (onboard) |

Unverified until the gate in scope 1: whether `setReportRate` (`0x8060`
fn 2) is accepted while onboard profiles are on. Some Logitech mice refuse
it in onboard mode (HID++ error) and take the rate only from the profile.
Unlike DPI, there is no button on the mouse that changes it, so a live rate
stays until power-off.

**Scope**

1. **Gate, before any UI**: with the user's go-ahead, from a scratch script:
   read the rate, set 500 Hz (2 ms), read it back, then set back the value
   read first. Checked by read-back, and by the event rate the kernel sees
   (`evtest` or counting events on the mouse's `/dev/input/event*` for a
   second of steady movement, if readable without root; otherwise
   read-back only). If the mouse refuses it in onboard mode: stop and
   respec (host mode or writing the profile, both later versions).
2. **Allow-list**: getters `0x8060` 0/1; setter `0x8060` 2
   (setReportRate), in `SETTERS` beside setSensorDpi. Nothing else changes.
3. **Library** (`mouselib/rate.py`):
   - decode the list bitmask into periods (ms) and rates (Hz);
   - read current;
   - `set_rate(hz)` accepts a rate in Hz from the list (`1000`, `500`, ...)
     or refuses before writing (exit 6), then reads it back.
   - The profile's stored rate is shown as the power-on value, from the
     profile v0.3 already reads (no new reads).
4. **CLI**: `mouse rate [--json]` (current, supported, power-on value);
   `mouse rate set <hz> [--json]`. `mouse info --json` gains `"rate"` when
   the mouse has `0x8060`.
5. **Popup**: a "Report rate" row under DPI, only when the mouse has
   `0x8060`. One button per supported rate (125 … 1000 Hz), the current one
   marked, the power-on one noted in the dim line ("Until the mouse powers
   off; it starts at 1000 Hz."). Busy and error states as for DPI. One
   click is one write (no stepping, so no debounce).
6. **SKILL.md**: the two `rate` commands; same rule as DPI (only when the
   user asks).
7. **Fixture** re-recorded with the rate reads, no identifiers.

**Out of scope**: writing the rate into the profile; host mode; showing the
rate in the bar; extended report rates (`0x8061`, not on this mouse).

**Acceptance criteria**

1. The gate passes on this G Pro.
2. `mouse rate` shows 1000 Hz now, supported 125/250/500/1000, power-on
   1000.
3. `mouse rate set 500` then `mouse rate` reads 500; if `/dev/input` is
   readable, the event rate drops accordingly.
4. Power-cycling the mouse brings back 1000 Hz (checked with the user).
5. `mouse rate set` refuses 600, 2000, `abc`, `0` and `-1` with exit 6, and
   sends nothing (test).
6. Unit tests: setter gated by `write=True`; list decoding (the recorded
   `0x8B`, a single rate, empty list = no section); read-back mismatch is
   an error.
7. Popup: the rate row renders in normal, busy and error states; a click
   changes the rate on the real mouse, confirmed with the user.
8. All earlier tests, renders and `tests/lifecycle.sh` still pass.

### v0.4: live lighting

Change the mouse's LEDs (off, a fixed colour, breathing, colour cycle) from
the popup or the CLI, live: a power-off brings back what the mouse's
profile says. Report rate moved to "Later" in the roadmap.

**Facts this rests on** (read-only probe, 2026-12-14)

| what | read | value |
|---|---|---|
| zones | `0x8070` v4 getInfo → `02 0003 0004` | 2 zones (other words not decoded) |
| zone 0 | getZoneInfo(0) → `00 0001 04` | location 1 ("primary"), 4 effects |
| zone 1 | getZoneInfo(1) → `01 0002 04` | location 2 ("logo"), 4 effects |
| effects, both zones | getZoneEffectInfo(z, 0..3) | `0x00` off · `0x01` fixed · `0x03` cycle (default period 1000 ms) · `0x0A` breathe (default 60) |
| current effect | getZoneEffect (fn 14) → all zeros, both zones | either LEDs off, or not reported while the profile drives them: **to ask the user** |
| profile 1, LED slots | memoryRead at `0xD0` | both zones `03 … 1f40`: colour cycle, 8000 ms (offsets from libratbag's format 3 layout, not verified) |

From libratbag's source (not tested here): setZoneEffect is fn 3, params
`[zone, 11-byte effect record, persistence]`, and libratbag sends
persistence `1` = "write to RAM and flash". Persistence `0` is undocumented.
For a fixed colour the record is `01 RR GG BB …` (byte order unverified).
Neither libratbag nor Solaar says 0x8070 writes are refused in onboard mode.

**The write rule** (above) requires every write to be undone by a
power-cycle. That is not known for persistence `0`, so the gate proves it
before anything is built.

**Gate result (2026-12-14): passed.** Before: the logo (the G Pro's only
LED) cycled slowly. One write, zone 1 fixed `FF 00 00`, persistence `0`:
accepted (reply all zeros, no echo), and the logo turned solid red, so zone
1 is the logo and colours are RGB. After the user switched the mouse off and
on, it cycled again. Changed while building: writes go only to zones a gate
has proven, which is the logo (location 2) only; other zones are listed,
never written.

**Scope**

1. **Gate, before any UI**, with the user's go-ahead, from a scratch script:
   1. The user says what the logo and other LED show now.
   2. One write: setZoneEffect on zone 1 (logo): fixed `FF 00 00` (red),
      persistence `0`. The user says what colour appears. Red confirms the
      byte order, blue means it is reversed (BGR).
   3. The user switches the mouse off and on. The LED must come back to
      what step 1 described.
   4. If it doesn't come back, that is a persisted change. With the user's
      go-ahead, one more write restores the profile's own slot for zone 1
      (cycle, 8000 ms, the bytes read at `0xD0`). Then stop and respec.
      If the mouse refuses step 2 in onboard mode: stop and respec too.
2. **Allow-list**: getters `0x8070` 0, 1, 2, 14; setter `0x8070` 3. The
   library builds the request itself and always sends persistence `0`;
   nothing can send another value (test). `0x1300` stays unused.
3. **Library** (`mouselib/lighting.py`): zones with their location names
   and supported effects, decoded; effect records built for off, fixed
   (colour), breathe (colour, period) and cycle (period), only effects the
   zone lists. Values range-checked before sending (exit 6). After each
   write, read back with fn 14 where it reports something; otherwise no
   read-back, said in the output.
4. **Breathe and cycle**: their parameter layouts come from Solaar
   (breathe: colour 0–2, period 3–4, waveform 5, intensity 6; cycle:
   period 5–6, intensity 7) and are not verified. Each is enabled only
   after the user has seen it work live once (criteria 4–5).
5. **CLI**: `mouse led [--json]` (zones, effects, the profile's stored
   effect); `mouse led set off|fixed <#rrggbb>|breathe <#rrggbb>
   [--period ms]|cycle [--period ms]`, on the proven zone. (Changed while
   building: no `<zone|all>`, since only the logo may be written.)
6. **Popup**: a "Lighting" section under DPI, only when the mouse has
   `0x8070`. Per zone (named "Logo", "Primary", or "Zone n"):
   - effect buttons: Off, Colour, Breathe, Cycle;
   - colour swatches: the Omarchy theme's accent and 5 fixed colours.
     A swatch keeps Breathe if that is the current effect, else sets Colour.
     Only the logo zone is shown (the proven one).
   One click is one write. A dim line: "Until the mouse powers off."
   Busy and error states as for DPI.
7. **SKILL.md**: the `led` commands, under the same rule (only when the
   user asks).
8. **Fixture** re-recorded with the LED reads, no identifiers.

**Out of scope**: writing LED settings into the profile; following theme
changes on their own; brightness; `0x1300`; effects other than the four
listed.

**Result while building (2026-12-14): Off and Colour only.** Colour from
the popup and `mouse led set fixed '#ff8000'` work, and a power-cycle brings
the cycle back. Breathe was refused ("invalid argument") and cycle turned
the logo dark, with brightness 0 and then 100. libratbag's source shows our
record layout is exactly theirs, so the suspect is the speed value: the
mouse's effect info gives 1000 (cycle) and 60 (breathe), and we sent 8000
and 4000. Testing that takes more writes, so the user chose to ship Off and
Colour, with breathe and cycle refused by the library (exit 6), and moved
them to "Later". Criteria 4 and the breathe/cycle parts of 6 are dropped.

**Acceptance criteria**

1. The gate passes: red shows, and a power-cycle brings back what was there
   before (the user's word).
2. `mouse led` lists both zones with their four effects and the profile's
   stored effect.
3. `mouse led set 1 fixed '#00ff00'` turns the logo green; power-cycling
   undoes it.
4. Breathe and cycle work live on the logo, checked by the user.
5. `mouse led set` refuses an unknown zone, an effect the zone doesn't
   list, `#12345`, `red` and an out-of-range period with exit 6, and
   sends nothing (test).
6. Unit tests: persistence byte always `0`; setter gated by `write=True`;
   record building for all four effects; zone decoding from the recorded
   bytes.
7. Popup: the Lighting section renders in normal, busy and error states;
   the theme-accent swatch turns the logo that colour on the real mouse.
8. All earlier tests, renders and `tests/lifecycle.sh` still pass.

### v0.5: notifications

Tell the user when the mouse's battery runs low, and (optionally) when it
connects or disconnects, through Omarchy's own notifications. Reads only:
no HID++ at all, so the write rule isn't involved.

**Facts this rests on** (2026-12-15)

| what | where | fact |
|---|---|---|
| background plugins | `shell.qml` `ensureService` | a plugin may also declare kind `service` with `entryPoints.service`; the shell creates **one** instance for the whole shell (not one per bar or screen) while the plugin is enabled |
| notifications | `omarchy-notification-send` | `-g <glyph> -u low\|normal\|critical -t <ms> -r <id> -p <headline> [description]`; what Omarchy's own battery alert uses |
| Omarchy's battery alert | `plugins/services/battery/Service.qml` | watches UPower's display device (the laptop) only, threshold 10, once per discharge (kept in `PersistentProperties`); never the mouse, so no duplicate |
| mouse battery | `/sys/class/power_supply/hidpp_battery_*` | what v0.0 reads: `capacity`, `status` (Discharging / Charging / Full), `online` |
| a catch | this morning | the receiver lists the mouse (`hidraw3`) while **no** `hidpp_battery_*` exists. Whether that means off, asleep, or not yet reported since boot is unknown |

**Scope**

1. **Observe first (read-only)**: log `hidpp_battery_*` presence, `online`,
   `status`, `capacity` every 10 s while the user (a) leaves the mouse idle
   until it sleeps, (b) wakes it, (c) switches it off, (d) on again,
   (e) plugs in the cable. The connection toasts are designed from what
   that shows. If sleep and power-off look the same in sysfs, the
   disconnect toast is dropped (it would fire every time the mouse naps)
   and only "connected" stays.
2. **One battery reader** (`MouseBattery.qml`): the reading BarWidget does
   now (folder watch, 60 s timer, rescans gated), moved into a component
   that BarWidget and the service both use. The widget behaves as today.
3. **Service** (`Service.qml`, manifest `kinds: ["bar-widget", "service"]`):
   - **Low battery**: when discharging and capacity ≤ the threshold, one
     notification (urgency normal, 30 s): "Mouse battery low" / "G Pro at
     14%. Plug in the cable." And one more at ≤ 5% (urgency critical).
     Each at most once per discharge: re-armed when the status becomes
     Charging or Full, or the capacity climbs 5 points above the threshold.
   - **Connected / disconnected** (per step 1): a short toast (low,
     transient, 4 s) with the battery level on connect. Nothing at shell
     start; a change must hold 10 s before it's announced, so a flicker
     shows nothing.
   - Repeated notifications replace the previous one (`-r`), never pile up.
   - "Once" survives a shell reload (`PersistentProperties`, as Omarchy's
     battery service). After `omarchy restart shell` while still low, the
     alert may show once more; accepted.
4. **Settings** (`omarchy bar set keypaa.mouse <key> <value>`; the service
   reads the widget's entry in `shell.json`, read-only, so there is one
   place for them; defaults when the widget isn't on the bar):
   - `lowThreshold` (already there, default 15) also drives the alert;
   - `notifyLow` (default true);
   - `notifyConnection` (default false: opt-in, to avoid noise).
5. **Popup**: one dim line under the battery: "Alerts at 15%" (or
   "Battery alerts off"), and the settings commands in the README.
6. **CLI**: `mouse notify-test [low|critical|connected|disconnected]` sends
   that notification as the service would (text from the same strings), so
   each one can be looked at without draining the battery.
7. **i18n**: en and fr for every notification.
8. **SKILL.md**: notifications, the three settings, `notify-test`.

**Out of scope**: a "fully charged" alert; sounds (Omarchy's
`battery-low.d` hooks are for the laptop, not called); notifications for
DPI or lighting; anything from HID++.

**Acceptance criteria**

1. Step 1's log exists, and the spec records what sleep, power-off and
   charging look like in sysfs, before the service is written.
2. With two monitors (two bars), each event notifies once.
3. `mouse notify-test low` / `critical` / `connected` / `disconnected` show
   the four notifications in Omarchy's style (checked by the user).
4. A simulated discharge (the logic fed a sequence of readings in a test)
   notifies at 15% and 5% once each, re-arms after charging, and stays
   silent on 15 → 14 → 15 → 14 flicker.
5. With `notifyConnection` true: switching the mouse off and on gives the
   toasts that step 1 kept, once each, and none for a flicker under 10 s.
6. `notifyLow false` silences the low alerts; changing `lowThreshold`
   applies without a restart.
7. With the widget removed from the bar, the service still notifies
   (defaults); `omarchy plugin remove` leaves no service running.
8. All earlier tests, renders and `tests/lifecycle.sh` still pass; the
   lifecycle checks that add/remove enable and stop the service.

**Progress (2026-12-15, mouse not at hand)**
- Fact: with the mouse away (left at home), the receiver still lists it
  (`hidraw3`) and **no** `hidpp_battery_*` exists. So power-off / out of
  range = no battery entry. Sleep is still unobserved.
- Built: `MouseBattery.qml` (shared reader), `Alerts.js` (decisions, 15
  Node tests), `Service.qml`, settings from the bar entry, the popup's
  alerts line, `mouse notify-test` (through `omarchy-shell keypaa.mouse
  notifyTest`, so tests take the real path). Criterion 3 passed: the user
  saw all four notifications.
- Held back: `announceDisconnect` is false until the sleep check.
- Left, with the mouse: step 1's sleep/wake/off/charge log; deciding the
  connection toasts from it (criterion 5); criterion 2 on two monitors;
  criterion 7 (widget removed, plugin removed); then ship.

**Lighting, found with the mouse back (2026-12-15)**
- The v0.4 gate was wrong. After a power-cycle the G Pro plays a start-up
  cycle from its profile, then, idle, goes dark, then shows the effect we
  set. The gate looked during the start-up cycle. So a lighting change
  **survives the power switch**. (DPI does not: v0.3 criterion 5 held.)
- Why breathe and cycle failed: setZoneEffect takes the effect's
  **position** in the zone's list, not its id. The G Pro lists off, fixed,
  cycle, breathe at 0-3, so ids 0 and 1 worked by luck; id 3 ran position 3
  (breathe, black: dark), id 0x0A has no position (invalid argument).
  Proved with one write the user approved: position 2, period 8000 put the
  logo back on its own 8 s cycle.
- The user's decision: keep lighting, under a changed rule for it alone:
  lighting must always be one click from the mouse's own setting. So a
  **Default** button (and `mouse led set default`) sends the profile's own
  stored record for the zone, and Cycle and Breathe come back, sent by
  position. The popup says "Stays through power-off". DPI keeps the
  power-cycle rule.
- Checked on the mouse by the user: Breathe, Cycle, Default and the accent
  swatch from the popup.

**Step 1's log (2026-12-15, 18:12–18:20)**

| time | `hidpp_battery_*` | meaning |
|---|---|---|
| 18:12–18:18 | `_0` online=1, Discharging, 54 | idle, logo dark: sleep doesn't change the entry |
| 18:18:19 | `_0` online=0, Unknown | switched off: the entry stays, online drops |
| 18:19:30 | `_0` online=0, plus `_1` online=1, Charging | cable in: a **second** entry for the wired mouse |
| 18:19:40 | `_0` online=1, 91 | cable out (the level read while charging, settles) |

- Decision: sleep and power-off differ (online stays 1 asleep), so both
  toasts ship (`announceDisconnect` true), still opt-in. Caveat: only ~5
  minutes of idle were seen; a deeper sleep after longer is unknown.
- Bug found and fixed: the reader stuck to `_0` while it was offline and
  `_1` charged, so the widget showed no mouse while charging on the cable
  (and the service would have toasted). `MouseBattery` now prefers an
  online entry and switches when the one in use goes offline.

**Closing checks (2026-12-15)**: criteria 1, 3, 4, 5 passed (the user saw
both toasts once each; after power-on the level read 54%, so a 91% right
after unplugging the cable was the voltage still raised from charging).
6 by unit tests and the live `settings` IPC. 7: Omarchy destroys a
service once its plugin isn't enabled (`_syncServices`). 2 is by design
(only the service sends; one monitor here, not seen on two).
- Found by the user before shipping: with the cable in, the bar said
  "disconnected". The cable's entry gets a new number
  (`hidpp_battery_3`) a couple of seconds after USB connects, so it wasn't
  in the folder listing; the reader only re-listed when it found no entry
  at all. Now an offline entry also triggers a re-list, and while no mouse
  shows the reader looks every 10 s. Checked by the user: bolt shown,
  unplug/replug without a toast.
- Also found by the user: while charging, the popup said "asleep". On the
  cable the mouse is a USB device of its own (product `C088`, nodes
  hidraw5–7, HID++ 4.2; the battery hangs off hidraw7), and the receiver's
  hidraw3 is offline. Discovery now sorts online nodes first and knows
  `C088` as the wired G Pro; `mouse info --node /dev/hidraw7` read it fully
  (same firmware, model id 4079C0880000, same DPI and profile).

### v0.5.1: DPI follows the mouse's button

The popup kept the DPI it read when first opened, so presses of the DPI
button under the mouse didn't show. Approved by the user (2026-12-15) as
option A: re-read, no listening process.

**Scope**
1. When the popup opens on the details, read `mouse dpi --json` again,
   even if the details are cached; firmware and features stay cached.
2. While it stays open, read it every 2 s. Never while another `mouse`
   process runs, or while a DPI the user chose is waiting to be written
   (no read may overwrite a pending choice).
3. Reads only: nothing new is sent to the mouse but getters it already
   answers.

**Out of scope**: DPI in the bar; listening to the mouse's own
notifications (option B).

**Acceptance criteria**
1. With the popup open, a press of the DPI button moves the marked level
   and the number within about 2 s (checked by the user).
2. Pressing it with the popup closed, then opening: the new value shows at
   once (after one read).
3. Stepping with − / + isn't undone by a read in between.
4. All earlier tests and checks pass.

**Result (2026-12-15)**: criteria 1–3 checked by the user; tests pass.

### v0.6.0: a lighter popup

The popup shows everything every time: about 30 lines in five sections.
The user picked a design from mockups (board "Mouse popup mockups": B with
DPI layout D2 and the opacity icon for Breathe). Nothing sent to the mouse
changes; only the popup's look.

**Scope**
1. Title line: the mouse's name on the left, battery glyph and % on the
   right (charging glyph while charging). The asleep, setup, loading, no
   mouse and error states keep what they say today.
2. DPI: a small "DPI" header with a borderless − value + on its right;
   below it the five levels fill the row, the current one selected (none
   when the value is between levels). Scrolling over the levels or the value
   steps by 50, as scrolling the value does today.
3. Lighting: a small "Lighting" header with the current effect name on its
   right; below it five equal icon buttons: Default (restore), Off (bulb
   off), Colour (palette), Breathe (opacity), Cycle (sync); then the
   swatches, unchanged.
4. Every button and swatch has a short tooltip saying what it does, e.g.
   "Breathe: fades the colour in and out", "Lower (−50)", "Default: the
   mouse's own effect", first swatch "Your theme's accent". The DPI level
   buttons have none (changed after the user's check: they say enough).
5. Removed from the popup: the battery alerts line, firmware/HID++ line,
   feature list, and both help notes (their content moves into tooltips).
   They stay available: firmware and features in `mouse info [--json]`,
   alert settings in `omarchy-shell keypaa.mouse settings`; README and
   SKILL.md say so.
6. English and French strings; strings no longer used are dropped.

**Out of scope**: new commands, the bar strip itself, anything the mouse
is sent.

**Acceptance criteria**
1. tests/look-states.sh renders every state without QML warnings, and the
   ok state matches the mockup.
2. On the real popup: DPI −/+, levels, scroll, and all five lighting
   buttons and swatches still work (checked by the user), and hovering each
   shows its tooltip.
3. `mouse info` shows the firmware and features; `omarchy-shell
   keypaa.mouse settings` shows the alert settings.
4. All earlier tests and checks pass.

**Result (2026-12-15)**: approved and built; the user checked the popup and
asked for shorter tooltips (− / +, Default) and none on the DPI levels,
which shipped. Tests, state renders, lifecycle and validate pass.

### v0.7.0: your own colour

The six swatches (theme accent + five fixed) are the only colours the popup
can set; `mouse led set fixed #rrggbb` takes any. Mockups: board "Mouse
popup mockups", row "v0.7: your own colour".

**Scope**
1. Swatch row: after the six, a circle showing **your colour** (the last
   own colour set; hidden until there is one), then a **+** circle. Both
   have tooltips ("Your colour (#c050ff)", "Pick your own colour").
2. **+** opens a picker under the swatches; clicking + again, or Set,
   closes it. The picker has:
   - a hue strip and a strip from white to that hue (click or drag);
   - a preview square and a hex field (`#rrggbb` or `#rgb`, typed or
     pasted; anything else is refused in red, nothing sent);
   - an eyedropper button that runs `hyprpicker -f hex` to pick any colour
     on screen and fills the field;
   - **Set**, which sends the colour exactly as a swatch does: Colour, or
     Breathe if breathing is the current effect.
   Dragging and typing change only the preview: the mouse gets one write,
   on Set or on clicking the "your colour" circle.
3. Your colour is remembered across restarts as `customColour` on the bar
   entry in shell.json, saved with `omarchy bar set keypaa.mouse
   customColour "#rrggbb"` when Set is pressed (the same setting store as
   showPercent; nothing in the plugin folder). It's validated as
   `^#[0-9a-f]{6}$` when read back; anything else is ignored.
4. Writes to the mouse: unchanged. Same setZoneEffect on the logo zone,
   built by `mouse led set`, which already validates the colour; Default
   still puts back the profile's effect.
5. English and French strings; README, SKILL.md (the new setting).

**Out of scope**: more than one saved colour, brightness, colours for
Cycle.

**Acceptance criteria**
1. Renders without QML warnings: no own colour yet, own colour set, picker
   open, bad hex.
2. Tests: hex parsing/validation (QML helper run under Node like Alerts.js),
   hyprpicker output parsing (trimmed, validated, error and cancel ignored).
3. On the real mouse (checked by the user): drag + Set lights the logo in
   that colour; the hex field works; the eyedropper picks a colour off the
   screen; your colour comes back after `omarchy restart shell` and one
   click on it sets it; breathe keeps breathing with the new colour.
4. All earlier tests and checks pass.

**Risk**: the popup closes when you click outside it, and hyprpicker's
overlay may count as outside. If it does, the picked colour still fills the
picker the next time the popup opens (checked during the build).

**Result (2026-12-15)**: built as specified; the eyedropper closes the popup
as expected and it reopens with the picked colour. The user checked all five
steps on the real mouse. Tests (Colour.js under Node), state renders,
lifecycle and validate pass.

### v0.8.0: Theme mode and battery time left

Mockup: board "Mouse popup mockups", row "v0.8: theme and time left".

**Scope: Theme mode**
1. A sixth lighting button, **Theme**, between Off and Colour, showing
   Omarchy's logo (`U+E900` in the installed `omarchy` font, as the
   Omarchy menu button uses). Tooltip: "Theme: your theme's accent,
   following theme changes". The header says "Theme" while it's on.
2. Clicking it sets a steady colour (fixed) in the theme's accent now, and
   saves `lightingMode` = `theme` on the bar entry (`omarchy bar set`).
   Any other lighting choice (Default, Off, Colour, Breathe, Cycle, a
   swatch, your colour, Set) clears it (`lightingMode` = `""`), in the
   same click.
3. The theme-accent swatch is removed: the swatches are the five fixed
   colours, your colour, then +.
4. While `lightingMode` is `theme`, the **service** sends one
   `mouse led set fixed <accent>` each time the theme's accent changes.
   Nothing else triggers it: not shell start, not a timer. If the mouse
   is unreachable at that moment, it sends once when the mouse is next
   seen (same battery entry the alerts use); a newer change replaces
   an older one still waiting. This is the plugin's only write without a
   click, and it only happens after you chose Theme; Default still puts
   back the mouse's own effect, and clears the mode.
5. `mouse led` stays unchanged; README and SKILL.md describe the mode and
   the setting.

**Scope: battery time left**
6. The bar widget keeps the last 6 h of battery readings in memory
   (capacity, status, time; lost on shell restart, nothing written to
   disk).
7. An estimate (pure `Battery.js`, Node-tested):
   - discharging: drain rate over the current unplugged run, ignoring the
     first 15 min after unplugging (the % reads high right after a charge),
     once it spans ≥ 30 min and ≥ 3 points; time left = % / rate;
   - charging: the same on the rise, to 100%;
   - nothing when that's not met, or over 99 h.
   Wording: "14 h left", "50 min left", "full in 40 min".
8. Shown in the popup's title line after the % ("62% · 14 h left") and as
   a line in the bar tooltip. The title name elides first if space runs
   out.

**Out of scope**: other effects following the theme (Breathe in theme
colours), a saved battery history, notifications based on time left.

**Acceptance criteria**
1. Renders without QML warnings: Theme selected; no estimate; discharging
   and charging estimates.
2. Node tests: estimates for steady drain, charging, too little data, the
   post-charge 15 min, a status flip resetting the run, the 99 h cap; and
   theme-follow decisions (mode off → nothing; change → one write; mouse
   away → one write on return; two changes while away → only the latest).
3. On the real mouse (user): Theme lights the logo in the accent;
   `omarchy theme set <other>` changes it within a few seconds; picking
   Colour then switching themes leaves the logo alone; the time left
   appears after about 30 min unplugged.
4. All earlier tests and checks pass.

**Result (2026-12-15)**: built as specified. The user checked Theme mode
following theme switches on the real mouse. After their check, the six
lighting buttons were given one height (Omarchy's font has shorter line
metrics) and the logo drawn 2 px smaller. **Not checked on the real
mouse**: the time-left estimate (needs ~45 min unplugged); the user chose to
ship without it. It is covered by Node tests and only reads the battery.
Tests, state renders, lifecycle and validate pass.

### v0.8.1: time left on a click

v0.8 appended "· 14 h left" to the popup's battery and added a tooltip line.
The user wants it shorter and on demand.

**Scope**
1. The popup's battery (glyph + "62%") becomes clickable: a click swaps the
   % for the time left, a second click swaps back. The glyph stays, so the
   charging glyph says the time is to full.
2. Short form, no sentence: "14h", "2h", "50min" (hours from 90 min up,
   rounded; under that, minutes in 5s). French: "14 h", "50 min".
3. Hover tooltip on it: "Show time left" / "Show battery %". When there is
   no estimate yet, the click does nothing and the tooltip says "Time left:
   after 30 min unplugged".
4. Which one shows is remembered while the shell runs (not saved), so the
   popup opens the way you left it; it falls back to % when the estimate
   goes away (plugged in and full, mouse away).
5. Removed: the "· 14 h left" after the %, and the bar tooltip's
   "Estimate:" line. The estimate itself (Battery.js) is unchanged.

**Out of scope**: the bar strip itself (still % or icon only).

**Acceptance criteria**
1. Renders without QML warnings: %, time, charging time, no estimate.
2. On the real popup (user): click toggles, tooltip shows, it stays as
   left on reopening.
3. All earlier tests and checks pass.

**Result (2026-12-15)**: built as specified; renders (%, time, charging
time, no estimate), tests, lifecycle and validate pass. **Not checked on the
real popup**: the click with a live estimate (needs ~45 min unplugged); the
user chose to ship first.

### v0.9.0: public release

The repo is private. Checked before writing this (2026-12-15):
- **Clean already**: MIT `LICENSE`; install, update, uninstall in README;
  `omarchy plugin add <github url> --enable` documented; every version of
  the fixture has the unit id zeroed and no serial; no home paths in any
  commit.
- **Public as soon as it flips**: all 13 commits carry the author's name
  and Gmail address (normal on GitHub; see decision 1).
- **Stale**: README screenshot (v0.6 popup), the repo description (still
  says "report rate", which is blocked).

**Scope**
1. README for strangers:
   - a fresh screenshot of the current popup (offscreen render, fake data)
     and of the bar;
   - what it does, in a short list (battery + alerts, live DPI, lighting
     with Theme mode and your own colour, time left);
   - **what it writes to your mouse**: DPI (gone at power-off), lighting
     (kept; Default puts back the mouse's own), nothing to the onboard
     profiles or flash; the Theme-mode follow write;
   - **what setup changes on your system**: the `mouse` link in
     `~/.local/bin`, and the udev rule (quoted: `uaccess` on Logitech
     hidraw devices, for the logged-in user, like Solaar's);
   - requirements: Omarchy, the kernel's `logitech-hidpp` driver, Python 3
     (all stock on Omarchy);
   - tested mice: G Pro Wireless only; other HID++ 2.0 mice may work
     read-only; how to send `mouse info --json` in an issue.
2. GitHub metadata (with `gh`): new description, topics (`omarchy`,
   `omarchy-plugin`, `logitech`, `hidpp`, `quickshell`), homepage left
   empty.
3. A fresh-install check from GitHub after the flip: `omarchy plugin add
   https://github.com/keypaa/omarchy-mouse --enable` in a throwaway HOME
   (as tests/lifecycle.sh does), then remove.
4. Release v0.9.0 as usual; the visibility flip happens between building
   and that check (see decision 2).

**Decisions for the user**
1. Author email in history: keep it as is (simplest), or rewrite the 13
   commits to a GitHub no-reply address before flipping (rewrites every
   tag and release; force-push). Future commits can use the no-reply
   address either way.
2. Who flips it public: the user in GitHub's settings, or Claude with
   `gh repo edit --visibility public` after an explicit yes.

**Out of scope**: announcing it (Omarchy Discord, Reddit), other mice
(v1.0).

**Acceptance criteria**
1. README reads correctly for someone who has never seen the project
   (checked by the user), with current screenshots.
2. The repo is public, with description and topics; the fresh install
   from GitHub passes.
3. All earlier tests and checks pass.

**Result (2026-12-15)**: the user kept the author email and asked Claude to
flip the repo public (done with `gh repo edit`). README read and approved by
the user; the bar screenshot is a slice of the real bar, taken with
showPercent briefly on (set back to false). Fresh install from the public
GitHub URL in a throwaway HOME, with no git credentials: add, validate,
setup, folder clean, uninstall + remove all pass. Description and topics
set.

### v0.9.1: tests on GitHub

The repo is public, so changes can come from others. Checked before writing
(2026-12-15): all 80 unit tests pass with a bare environment (`env -i`), and
none needs Omarchy, a mouse, udev or root (the root helper's tests expect a
refusal as a normal user). tests/lifecycle.sh and tests/look-states.sh do
need Omarchy, so they stay local.

**Scope**
1. `.github/workflows/tests.yml`, run on every push to master and every
   pull request:
   - ubuntu-latest, Python 3.13 (Omarchy's) and Node 22;
   - `python3 -m unittest discover -s tests`, with `MOUSE_REQUIRE_NODE=1`
     so the three Node-run suites (alerts, colour, battery/follow) fail
     instead of skipping if Node were missing;
   - `node --check` on the four `.js` files.
2. Locked down: `permissions: contents: read`, no secrets, actions pinned
   to full commit SHAs (with the version in a comment), a 10-minute
   timeout, and a newer run on the same branch cancels the older one.
3. The Node-run Python tests honour `MOUSE_REQUIRE_NODE` (skip locally
   without Node as today; fail when it's set).
4. A tests badge at the top of the README; a line under "Developing" on
   what CI runs and what stays local.

**Out of scope**: running the QML renders or lifecycle in CI (they need
Omarchy and a Wayland shell), release automation, Dependabot.

**Acceptance criteria**
1. The workflow passes on GitHub for the push that adds it (checked with
   `gh run`), and the badge shows it.
2. A deliberately broken test on a throwaway branch makes it fail, then the
   branch is deleted (not merged).
3. All earlier tests and checks pass locally.

**Result (2026-12-15)**: the first run on master passed (80 tests, none
skipped). Added beyond the spec: a `workflow_dispatch` trigger, so the red
check could run on a throwaway branch without opening a pull request in the
public repo. On that branch a wrong expected value in colour.test.js failed
the run with the test named; the branch was deleted, not merged. (A first
attempt failed on a syntax error from a stray comment instead; redone so
the failure was a real assertion.)

### v0.9.2: a "my mouse" issue form

v1.0 (other mice) needs reports from mice we don't have. A GitHub issue
form makes each one arrive complete.

**Scope**
1. `.github/ISSUE_TEMPLATE/my-mouse.yml`, titled "My mouse", label
   `other-mouse` (created with `gh label create`):
   - mouse model (text, required);
   - connection (dropdown: Lightspeed or Unifying receiver, Bolt receiver,
     Bluetooth, USB cable);
   - output of `mouse list --json` and `mouse info --json` (required,
     shown as JSON), with a note that it holds no serial numbers unless
     `--serial` is passed, so please don't add it;
   - what works (checkboxes: battery in the bar, popup details, DPI,
     lighting, low-battery alerts);
   - what doesn't, or anything odd (text);
   - `omarchy version` output (text).
2. `.github/ISSUE_TEMPLATE/config.yml`: blank issues stay allowed (for
   ordinary bugs and ideas).
3. README "Other mice" links straight to the form.

**Out of scope**: other templates, auto-labelling beyond the form's label.

**Acceptance criteria**
1. GitHub accepts the form (it shows on "New issue"; checked through the
   API or the page, no test issue is opened).
2. The README link opens it.
3. CI passes.

**Result (2026-12-15)**: GitHub renders the form's preview on its file page
with every field, the required marks and the label, and no error banner;
no test issue was opened. The API's template list only shows Markdown
templates, and "New issue" asks signed-out visitors to sign in, so the
file page was the public check. Field titles show Markdown as typed, so
their backticks were dropped. The README link points at
`issues/new?template=my-mouse.yml`.

### v0.9.3: a time left that shows up

v0.8 never showed a time on the user's G Pro: 48 min after a shell restart
it had gone 95% → 94% (it drains about 1 point an hour), and the estimate
wanted a 3-point drop. Also: the tooltip said "30 min" when the real wait
was 15 min + 30 min + 3 points; the 15-min settle applied after every shell
restart, not only after unplugging; readings lived in each widget's memory,
so every restart started over; and anything past 99 h was hidden, which on
this mouse is most of a charge.

**Scope**
1. **One keeper of readings**: the service (one per shell) records a
   reading when the %, the status or presence changes, and at least every
   10 min, keeping 24 h. It saves them to
   `$XDG_STATE_HOME/omarchy-mouse/battery.json` (default
   `~/.local/state/…`): readings only (time, %, status, present), never
   in the plugin folder, nothing sent to the mouse. A missing or broken
   file starts empty. The widgets read that file (watched) instead of
   keeping their own.
2. **Estimate** (Battery.js):
   - the rate is a least-squares fit over the current run, not first vs
     last;
   - discharging needs ≥ 60 min and a drop of ≥ 1 point; charging needs
     ≥ 15 min and a rise of ≥ 2 points;
   - the 15-min settle applies only when the run starts right after a
     Charging or Full reading (a real unplug), not after a restart;
   - nothing past 14 days.
3. **Short form**: under 90 min "50min"; under 48 h "14h"; else "4d"
   (French "50 min", "14 h", "4 j").
4. **Tooltip** while there's no estimate: "Time left: once the % starts
   dropping (about an hour unplugged)"; while charging: "Time to full:
   after 15 min charging".
5. README: the state file in "What setup changes on your system" (and that
   `mouse uninstall` leaves it; it's a few KB, safe to delete).

**Out of scope**: using voltage instead of %, charts of the history.

**Acceptance criteria**
1. Node tests: a 1-point drop over 60 min gives an estimate; a fit over a
   noisy run; settle only after Charging/Full; restart in the middle of a
   run keeps it (readings from the file); 14-day cap; the three short
   forms.
2. A shell restart keeps the readings (the file survives, the estimate
   comes back at once).
3. On the user's mouse: a time appears about an hour after the last
   charge or restart-from-empty, and the click shows it.
4. All earlier tests, CI and checks pass.

**Result (2026-12-15)**: built as specified. Node tests cover each rule
(13 for the estimate). On the user's machine the service created the state
file and its reading survived `omarchy restart shell` unchanged (criterion
2). Known limit: with whole-number %, the first hour sees one step, so the
first estimate leans pessimistic (about 2× on this mouse) and settles as
more steps arrive. The widget also re-reads the file on each battery check,
since watching a file that doesn't exist yet may never fire. **Not checked
on the real mouse**: a time appearing (criterion 3); the user chose to ship
first. Tests, CI, renders, lifecycle and validate pass.

### v0.9.4: the mouse sleeping doesn't reset the time left

v0.9.3 still showed nothing on the user's G Pro after 91% → 85% (2026-12-16).
The readings file shows why: the mouse is reported away (`present: false`)
every 30–60 min, likely its deep sleep or being switched off, and every
absence ended the run, so no run reached the hour it needs.

**Scope**
1. An absence doesn't end a run: readings before and after it count as one
   run if the mode (discharging, charging) is the same on both sides and
   the % didn't rise by more than 1 across it (a rise means it charged
   somewhere).
2. Time away doesn't count: the estimate works in time the mouse was
   present, so it reads as time of use ("5d" of use). An absence counts as
   1 minute.
3. A status change (plugging in, Full) still starts a new run; the 15-min
   settle after an unplug stays.

**Out of scope**: telling sleep from power-off.

**Acceptance criteria**
1. Node tests: a run across absences keeps going; time away is left out; a
   rise across an absence starts a new run; and the user's own readings of
   2026-12-16 (times shifted to start at 0, battery values only) give an
   estimate (about 111 h).
2. On the user's mouse: the popup shows a time at once after the reload
   (its readings are already in the file).
3. All earlier tests, CI and checks pass.

**Result (2026-12-16)**: built as specified. The user's readings give 6658
minutes of use, shown as "5d"; the user confirmed the click shows it on the
real popup. This also closes the open checks of v0.8.0, v0.8.1 and v0.9.3
(a time seen on the real mouse). 22 estimate tests, CI, renders and
validate pass.

### v0.9.5: a steadier time left

v0.9.4 shows a time, but it jumps: on 2026-12-19, over one day at about the
same battery, it said 6d, 5d, 4d, 3d, 2d, 47h, 43h. Why, from the replayed
readings: the mouse reports a voltage and the driver maps it to a whole %,
which bounces (77 → 78 → 77 → 76 → 77) and steps where the voltage curve
bends (76 → 73 → 70 in about an hour around 3.9 V); a straight line over a
few hours of those steps swings with every one; and only 24 h are kept.

**Scope**
1. **Keep 14 days** of readings instead of 24 h (same file, same rules for
   when one is recorded; about 100 KB at most).
2. **Long-run rate for discharging**: over the kept readings, on the
   present-only clock of v0.9.4, add up for every discharging run the
   points it dropped and the minutes of use it lasted (each run's
   15-min settle after an unplug left out). Rate = points ÷ minutes; time
   left = current % ÷ rate. Used once there are ≥ 4 h of discharging use
   and ≥ 4 points dropped in total (changed from 8 h / 5 points during the
   build, with the user's OK: see the result).
3. **Until then, nothing** while discharging: the current run's fit is
   dropped for discharging, since its early guesses were the swings.
   Charging keeps using the current run's fit (it's short and steady).
4. **No flicker**: each popup keeps the minutes it shows and only takes a
   new estimate when it differs by more than 15%, or the kind changes
   (time left ↔ to full), or there was none. A pure `steady()` in
   Battery.js, tested.
5. Still the 14-day cap and the "50min / 14h / 4d" short forms; README
   (state file size) and SKILL.md unchanged otherwise.

**Out of scope**: reading the voltage directly, a per-mouse voltage curve.

**Acceptance criteria**
1. Node tests: the long-run rate over several days with a curve bend stays
   put; fallback before 8 h / 5 points; settle left out per run; runs
   across absences counted once; `steady()` holds within 15% and moves
   past it; the user's readings of 2026-12-16 and 2026-12-18/19, in order
   (times shifted, battery values only; no charge between), replayed with
   `steady()` keep the shown value on 12-18/19 within a factor 1.5
   (v0.9.4 on the same data: 6d → 43h, a factor 3.3).
2. On the user's mouse: over a day of use the time doesn't swing back and
   forth (checked by the user).
3. All earlier tests, CI and checks pass.

**Result (2026-12-19)**: built with two changes the user approved during
the build, after replaying their readings: the long-run rate starts at 4 h
of use and 4 points (8 h / 5 never started on their file, which v0.9.4 had
cut to a day), and discharging shows nothing until then instead of the
current run's fit. Replay of 12-16 then 12-18/19: the shown time stays
within 1.35× (v0.9.4: 3.5×). On the user's mouse it gives 40h at 70%,
matching their drain of about 1.8 points per hour of use. 22 estimate
tests, renders, lifecycle and validate pass. **Not checked on the real
mouse**: a day without swings (criterion 2); the user chose to ship first.
