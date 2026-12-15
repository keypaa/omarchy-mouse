# omarchy-mouse

Your Logitech wireless mouse in the [Omarchy](https://omarchy.org) bar: its
battery at a glance, and a light popup to change its DPI and logo lighting. Hover any
button to see what it does. Built for the G Pro Wireless first; other HID++ mice are on the
[roadmap](ROADMAP.md).

<img src="docs/popup.png" width="340" alt="The popup: name and battery, DPI levels, lighting icons and colours of a G Pro Wireless">

The popup keeps to what you change day to day. The rest is a command away:
`mouse info` shows the firmware, HID++ version and feature table, and
`omarchy-shell keypaa.mouse settings` shows the battery alert settings.

DPI changes are live: they last until the mouse powers off, and the
mouse's own DPI button still switches between the levels saved on it.
The **Theme** button (Omarchy's logo) gives the logo your theme's accent and
keeps it in step when you switch themes; any other lighting choice ends that.
The battery shows an estimate of the time left once it has 30 minutes of data.
The **+** after the colours opens a picker for your own colour (strips, a hex
field, or an eyedropper for any colour on screen); the popup remembers it.
Lighting changes stay through power-off on the G Pro; **Default** in the
popup (or `mouse led set default`) always puts back the effect saved in the
mouse's profile. Nothing is written to the mouse's profile itself.

## Install

```bash
omarchy plugin add https://github.com/keypaa/omarchy-mouse --enable
```

Then click the mouse icon in the bar. The popup offers **Set up**, which
links the `mouse` command into `~/.local/bin` and installs a udev rule;
Omarchy asks for your password once.

<img src="docs/setup.png" width="340" alt="The setup checklist in the popup">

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

## Settings

```bash
omarchy bar set keypaa.mouse showPercent false        # icon only; % on hover
omarchy bar set keypaa.mouse lowThreshold 20          # low-battery level (default 15)
omarchy bar set keypaa.mouse notifyLow false          # no low-battery alerts
omarchy bar set keypaa.mouse notifyConnection true    # toast when the mouse connects
```

Low-battery alerts come once per discharge, at your threshold and at 5%,
from a background service (one for the whole shell, however many bars).
Charging re-arms them. See one with `mouse notify-test low`.

## What the udev rule grants

`/etc/udev/rules.d/70-keypaa-mouse.rules`:

```
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="046d", TAG+="uaccess"
```

Read/write on Logitech HID devices (`/dev/hidraw*`) for the user logged in at
the seat, and only while they are logged in. It is the same reach as
Solaar's rule. Without it, the battery still shows (the kernel provides it);
the popup's details need it.

The plugin only reads from the mouse so far: an allow-list of ten HID++
getters, checked before anything is sent.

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

## License

MIT
