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
