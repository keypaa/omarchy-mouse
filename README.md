# omarchy-mouse

[![tests](https://github.com/keypaa/omarchy-mouse/actions/workflows/tests.yml/badge.svg)](https://github.com/keypaa/omarchy-mouse/actions/workflows/tests.yml)

Your Logitech wireless mouse in the [Omarchy](https://omarchy.org) bar.

<img src="docs/bar.png" width="360" alt="The right end of an Omarchy bar: the mouse icon with 95%, beside the other status icons">

- **Battery** in the bar, with a heads-up when it runs low, and the time
  left a click away in the popup.
- **DPI**, live: the five levels saved on the mouse, or ±50 at a time.
- **Logo lighting**: off, a colour, breathing, cycling, or **Theme**, which
  follows your Omarchy theme's accent as you switch themes. Pick any colour
  with the picker or an on-screen eyedropper.
- A `mouse` command for all of it, and notes for coding agents in
  [SKILL.md](SKILL.md).

<img src="docs/popup.png" width="340" alt="The popup: battery, DPI levels, lighting buttons and colours">

Hover any button in the popup to see what it does.

**Tested with the Logitech G Pro Wireless.** Other Logitech mice that speak
HID++ 2.0 may well work, but haven't been tried; see [Other mice](#other-mice).

## Install

```bash
omarchy plugin add https://github.com/keypaa/omarchy-mouse --enable
```

Then click the mouse icon in the bar. The popup offers **Set up**, which
links the `mouse` command into `~/.local/bin` and installs a udev rule;
Omarchy asks for your password once. Until then the battery already shows:
the kernel provides it.

<img src="docs/setup.png" width="340" alt="The setup checklist in the popup">

Everything it needs is stock on Omarchy: the kernel's `logitech-hidpp`
driver, Python 3, and `hyprpicker` for the eyedropper.

Update with `omarchy plugin update keypaa.mouse`, then `omarchy restart shell`
to load the new version (Omarchy doesn't reload plugin code on its own yet).

### From a clone

To work on it, clone anywhere and run the installer; it links the clone in as
the plugin, uses `sudo` in the terminal for the rule, and puts the widget on
the bar:

```bash
git clone https://github.com/keypaa/omarchy-mouse ~/Work/mouse
~/Work/mouse/install.sh
```

## What it writes to your mouse

Only what you click, and nothing you can't undo:

- **DPI** changes are live: they last until the mouse powers off, and its
  own DPI button still switches between the levels saved on it.
- **Lighting** changes stay through power-off (on the G Pro). **Default** in
  the popup, or `mouse led set default`, always puts back the effect saved
  in the mouse.
- **Theme** mode is the one write you don't click each time: once you've
  chosen it, the logo gets the new accent when you switch themes. Any other
  lighting choice ends it.
- Nothing is written to the mouse's onboard profiles or flash. Every
  message is checked against an allow-list before it's sent: the getters it
  reads, and exactly two setters (DPI and the logo's effect).

## Settings

```bash
omarchy bar set keypaa.mouse showPercent false        # icon only; % on hover
omarchy bar set keypaa.mouse lowThreshold 20          # low-battery level (default 15)
omarchy bar set keypaa.mouse notifyLow false          # no low-battery alerts
omarchy bar set keypaa.mouse notifyConnection true    # toast when the mouse connects
```

The popup saves two more for you: `customColour` (your own colour) and
`lightingMode` (`theme` while Theme is on). `omarchy-shell keypaa.mouse
settings` shows what's in effect.

Low-battery alerts come once per discharge, at your threshold and at 5%,
from a background service (one for the whole shell, however many bars).
Charging re-arms them. See one with `mouse notify-test low`.

## What setup changes on your system

The `mouse` link in `~/.local/bin`, and one udev rule,
`/etc/udev/rules.d/70-keypaa-mouse.rules`:

```
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="046d", TAG+="uaccess"
```

Read/write on Logitech HID devices (`/dev/hidraw*`) for the user logged in at
the seat, and only while they are logged in. It is the same reach as
Solaar's rule. Without it, the battery still shows (the kernel provides it);
the popup's details need it.

The background service also keeps 14 days of battery readings (time, %,
charging or not) in `~/.local/state/omarchy-mouse/battery.json`, for the time
left. It's under 100 KB; `mouse uninstall` leaves it, and it's safe to delete.

## Other mice

It finds any Logitech wireless mouse the kernel's `logitech-hidpp` driver
sees, and asks it what it supports before offering anything. If yours works,
or doesn't, please fill in a
[**My mouse** report](https://github.com/keypaa/omarchy-mouse/issues/new?template=my-mouse.yml):
it asks for the output of `mouse list --json` and `mouse info --json`, which
leave out serial numbers unless you pass `--serial`.

## Uninstall

```bash
mouse uninstall
omarchy plugin remove keypaa.mouse
```

`mouse uninstall` removes the CLI link and the rule (password dialog);
`omarchy plugin remove` has no hook to do it for you. From a clone:
`./install.sh --uninstall`.

## CLI

```
mouse list | info | status | setup | uninstall   [--json]
mouse dpi [set <value>]                          [--json]
mouse led [set off|fixed|breathe|cycle|default [#rrggbb] [--period ms]]
mouse notify-test low|critical|connected|disconnected
```

See [SKILL.md](SKILL.md) for exit codes and notes for coding agents, and
[SPEC.md](SPEC.md) for how it works.

## Developing

Work from a clone installed with `./install.sh`. Omarchy doesn't load new
QML for a local plugin until the shell restarts
([omacom/omarchy#6981](https://github.com/omacom/omarchy/issues/6981)), so
after editing QML, or after `omarchy plugin update`, run
`omarchy restart shell`. Settings changes apply live. Tests:

```bash
python3 -m unittest discover -s tests   # protocol, setup, skill
tests/lifecycle.sh                      # omarchy plugin add/update/remove, install.sh
tests/look-states.sh                    # renders every bar and popup state
```

GitHub runs the unit tests (Python and the Node-run suites) on every push
and pull request. The lifecycle and render scripts need a running Omarchy,
so run them locally before sending a change.

## License

MIT
