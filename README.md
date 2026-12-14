# omarchy-mouse

Your Logitech wireless mouse in the [Omarchy](https://omarchy.org) bar: its
battery at a glance, and a popup with what the mouse says about itself over
HID++. Built for the G Pro Wireless first; other HID++ mice are on the
[roadmap](ROADMAP.md).

<img src="docs/popup.png" width="340" alt="The popup: name, battery, firmware and features of a G Pro Wireless">

## Install

```bash
omarchy plugin add https://github.com/keypaa/omarchy-mouse --enable
```

Then click the mouse icon in the bar. The popup offers **Set up**, which
links the `mouse` command into `~/.local/bin` and installs a udev rule;
Omarchy asks for your password once.

<img src="docs/setup.png" width="340" alt="The setup checklist in the popup">

Update with `omarchy plugin update keypaa.mouse`.

### From a clone

To work on it, clone anywhere and run the installer; it links the clone in as
the plugin, uses `sudo` in the terminal for the rule, and puts the widget on
the bar:

```bash
git clone https://github.com/keypaa/omarchy-mouse ~/Work/mouse
~/Work/mouse/install.sh
```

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
```

See [SKILL.md](SKILL.md) for exit codes and notes for coding agents, and
[SPEC.md](SPEC.md) for how it works.

## Developing

Work from a clone installed with `./install.sh`. Omarchy doesn't reload the
code of a symlinked plugin, so after editing QML run `omarchy restart shell`
(settings changes apply live). Tests:

```bash
python3 -m unittest discover -s tests   # protocol, setup, skill
tests/lifecycle.sh                      # omarchy plugin add/update/remove, install.sh
tests/look-states.sh                    # renders every bar and popup state
```

## License

MIT
