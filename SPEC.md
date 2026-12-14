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
  hidpp/               HID++ 2.0 framing, feature lookup, per-feature modules
  devices/             per-device quirks, keyed by HID product id (4079 first)
  udev/70-keypaa-mouse.rules
  tests/               pytest for the protocol, QML checks for the widget
  SPEC.md ROADMAP.md CHANGELOG.md
```

- **v0.0** reads sysfs straight from QML; there is no helper yet.
- **From v0.1** the widget calls `bin/mouse <cmd> --json` and renders its
  answer. The CLI is also usable on its own in a terminal.
- **HID++ layer**: long reports (`0x11`, 20 bytes) to device index 1,
  `feature index = Root.getFeature(featureId)`, a software id in the low
  nibble to match replies to our requests, a 1s timeout, and error replies
  (`0xFF`) turned into readable errors. Long-term, the kernel driver keeps
  the device open too; we only send requests and match our own replies.

## 4. Per-version specs

Each version gets its own section in `ROADMAP.md` with **scope**, **out of
scope** and **acceptance criteria** written before code. The detailed spec
for the first version is below; later ones are written when we reach them.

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
