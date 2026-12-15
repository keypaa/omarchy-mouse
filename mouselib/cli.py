"""`mouse`: list, info, setup. Exit codes and JSON shapes are in SPEC §4 v0.1."""

import argparse
import json
import os
import sys

from . import __version__, discover, dpi, hidpp, info, lighting, setup

NO_MOUSE = 2

# Every exit code `mouse` uses. SKILL.md lists the same (a test checks).
EXIT_CODES = {
    0: "ok",
    1: "failed",
    2: "no mouse found",
    3: "no permission (run `mouse setup`)",
    4: "mouse not answering (asleep or off)",
    5: "cancelled (password dialog dismissed)",
    6: "invalid value (refused before writing)",
}


class NoMouse(hidpp.HidppError):
    code = NO_MOUSE


def _pick(devices, node=None):
    if node:
        devices = [d for d in devices if d["node"] == node]
    if not devices:
        raise NoMouse("no Logitech HID++ mouse found")
    return devices[0]


def _fail(err, as_json):
    if as_json:
        print(json.dumps({"error": err.code, "message": str(err)}))
    else:
        print("mouse: %s" % err, file=sys.stderr)
    return err.code


def cmd_list(args):
    devices = discover.find_devices()
    if args.json:
        print(json.dumps({"devices": devices}, indent=2))
    elif not devices:
        print("No Logitech HID++ mouse found.")
    else:
        for d in devices:
            state = {True: "online", False: "offline", None: "?"}[d["online"]]
            print("%-14s %s  %-8s %s" % (d["node"], d["productId"], state, d["hidName"]))
    return 0 if devices else NO_MOUSE


def _recorder(path, with_serial):
    """Writes request/reply pairs as a test fixture. Identifiers are zeroed."""
    pairs = []

    def record(msg, reply):
        reply = bytearray(reply)
        if not with_serial and msg[2] != 0 and reply[2] == msg[2]:
            fn = msg[3] >> 4
            # DeviceInformation replies carry unitId (getDeviceInfo bytes 1-4)
            # and the serial (getSerialNumber). Which index is DeviceInformation
            # is only known after getFeature, so the caller marks it.
            if record.devinfo_index == msg[2]:
                if fn == 0:
                    reply[5:9] = b"\0\0\0\0"
                elif fn == 2:
                    reply[4:16] = b"\0" * 12
        if msg[2] == 0 and msg[3] >> 4 == 0 and msg[4:6] == b"\x00\x03":
            record.devinfo_index = reply[4]
        pairs.append({"request": bytes(msg).hex(), "reply": bytes(reply).hex()})

    record.devinfo_index = None
    record.pairs = pairs
    record.path = path
    return record


def cmd_info(args):
    device = _pick(discover.find_devices(), args.node)
    raw = hidpp.Hidraw(device["node"])
    recorder = _recorder(args.record, args.serial) if args.record else None
    try:
        t = hidpp.Transport(raw, recorder=recorder)
        data = info.read_info(t, with_serial=args.serial)
    finally:
        raw.close()
        if recorder:
            with open(recorder.path, "w") as f:
                json.dump({"productId": device["productId"], "exchanges": recorder.pairs}, f, indent=1)
    data = {"node": device["node"], "productId": device["productId"], **data}
    if args.json:
        print(json.dumps(data, indent=2))
        return 0
    print("%s (%s)" % (data["name"] or device["hidName"], data["type"] or "?"))
    print("  node        %s, product %s" % (data["node"], data["productId"]))
    print("  HID++       %s" % data["protocol"])
    if data.get("modelId"):
        print("  model id    %s" % data["modelId"])
    for fw in data.get("firmware", []):
        print("  firmware    %-15s %s %s build %s" % (fw["type"], fw["name"], fw["version"], fw["build"]))
    for key in ("unitId", "serial"):
        if key in data:
            print("  %-11s %s" % (key, data[key]))
    print("  features    %d" % len(data["features"]))
    for f in data["features"]:
        flags = (" [" + ", ".join(f["flags"]) + "]") if f["flags"] else ""
        print("    %2d  %s  v%d  %s%s" % (f["index"], f["id"], f["version"], f["name"], flags))
    return 0


def _open(args):
    device = _pick(discover.find_devices(), getattr(args, "node", None))
    return device, hidpp.Hidraw(device["node"])


def cmd_dpi(args):
    if args.action == "set" and args.value is None:
        raise dpi.InvalidValue("usage: mouse dpi set <value>")
    if args.action == "set":
        dpi.parse_value(args.value)   # refuse junk before opening anything
    device, raw = _open(args)
    try:
        t = hidpp.Transport(raw)
        if args.action == "set":
            now = dpi.set_dpi(t, args.value)
            data = {"current": now}
        else:
            data = dpi.read_dpi(t)
    finally:
        raw.close()
    if args.json:
        print(json.dumps(data, indent=2))
    elif args.action == "set":
        print("DPI %d (until the mouse powers off)" % data["current"])
    else:
        print("DPI         %d  (sensor default %d)" % (data["current"], data["default"]))
        print("supported   %s" % dpi.describe(data["supported"]))
        onboard = data.get("onboard")
        if onboard:
            print("profiles    %s%s" % (onboard["mode"], ", profile %d" % onboard["profile"] if onboard["profile"] else ""))
            if onboard["levels"]:
                marks = []
                for i, v in enumerate(onboard["levels"]):
                    if v is None:
                        continue
                    marks.append(("[%d]" if i == onboard["default"] else "%d") % v)
                print("levels      %s   ([ ] = default at power-on)" % "  ".join(marks))
        print("\n`mouse dpi set <value>` changes it until the mouse powers off;")
        print("the mouse's DPI button switches back to the profile's levels.")
    return 0


def cmd_led(args):
    if args.action == "set":
        if not args.effect:
            raise dpi.InvalidValue("usage: mouse led set off|fixed|breathe|cycle|default [#rrggbb] [--period ms]")
        if args.effect != "default":
            lighting.build_record(args.effect, args.colour, args.period)   # refuse junk first
        elif args.effect not in lighting.CHOICES:
            raise dpi.InvalidValue("unknown effect: %r" % args.effect)
    device, raw = _open(args)
    try:
        t = hidpp.Transport(raw)
        if args.action == "set":
            data = lighting.set_effect(t, args.effect, args.colour, args.period, args.zone)
        else:
            data = lighting.read_led(t)
    finally:
        raw.close()
    if args.json:
        print(json.dumps(data, indent=2))
        return 0

    def show(e):
        if not e:
            return "?"
        bits = [e["effect"]] + [e[k] if k == "colour" else "%d ms" % e[k] for k in ("colour", "period") if k in e]
        return " ".join(bits)

    if args.action == "set":
        print("%s: %s%s" % (data["location"], show(data), " (the profile's own)" if data.get("default") else ""))
        return 0
    for z in data["zones"]:
        print("zone %d  %-8s %s%s" % (z["zone"], z["location"],
              ", ".join(e["name"] for e in z["effects"]),
              "" if z["writable"] else "   (read only: not checked for live writes)"))
        if z["powerOn"]:
            print("        power-on: %s" % show(z["powerOn"]))
    print("\n`mouse led set` changes the logo; it stays through power-off.")
    print("`mouse led set default` puts back the profile's own effect.")
    return 0


NOTIFY_KINDS = ("low", "critical", "connected", "disconnected")


def cmd_notify_test(args):
    """Ask the running service to send one notification, as it would."""
    import shutil
    import subprocess
    if not shutil.which("omarchy-shell"):
        raise hidpp.HidppError("omarchy-shell not found: is this Omarchy?")
    r = subprocess.run(["omarchy-shell", "keypaa.mouse", "notifyTest", args.kind],
                       capture_output=True, text=True, timeout=10)
    out = (r.stdout or "").strip()
    if r.returncode != 0 or not out.startswith("sent"):
        raise hidpp.HidppError("the keypaa.mouse service didn't answer (%s); is the plugin enabled? "
                               "After an update, run omarchy restart shell" % ((r.stderr or out).strip() or "no output"))
    print(out)
    return 0


def _say_err(line):
    print(line, file=sys.stderr)


def cmd_status(args):
    st = setup.status(check_bar=not args.no_bar)
    if args.json:
        print(json.dumps(st, indent=2))
        return 0
    marks = {"ready": "✓", "taken": "!", "outdated": "!", "nomouse": "-", "unknown": "?"}
    rows = [
        ("bar", "widget on the Omarchy bar", st["bar"]),
        ("cli", "`mouse` in %s" % setup.bin_dir(), st["cli"]),
        ("rule", "udev rule in /etc/udev/rules.d", st["rule"]),
        ("access", "access to the mouse", st["access"]),
    ]
    for _, label, state in rows:
        print("  %s %-34s %s" % (marks.get(state, "✗"), label, state))
    print("\nSet up." if st["ready"] else "\nNot set up: run `mouse setup`.")
    return 0


def cmd_setup(args):
    say = _say_err if args.json else print
    setup.link_cli(say)
    code = 0
    if not args.no_root and setup.rule_state() != "ready":
        code = setup.run_root("install", setup.pick_how(args.sudo), say)
    st = setup.status(check_bar=False)
    if args.json:
        print(json.dumps(st, indent=2))
    elif code == 0 and st["ready"]:
        print("Set up. Try: mouse info")
    return code


def cmd_uninstall(args):
    say = _say_err if args.json else print
    setup.unlink_cli(say)
    code = 0
    if not args.no_root and setup.rule_state() != "missing":
        code = setup.run_root("uninstall", setup.pick_how(args.sudo), say)
    if code == 0:
        say("Last step: omarchy plugin remove %s" % setup.PLUGIN_ID)
    return code


def build_parser():
    parser = argparse.ArgumentParser(
        prog="mouse", description="Logitech HID++ mice on Omarchy.",
        epilog="For coding agents: %s" % os.path.join(setup.ROOT, "SKILL.md"))
    parser.add_argument("--version", action="version", version="mouse " + __version__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("list", help="HID++ mice found")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("info", help="name, firmware and features of the mouse")
    p.add_argument("--json", action="store_true")
    p.add_argument("--serial", action="store_true", help="also show the serial number and unit id")
    p.add_argument("--node", help="a /dev/hidrawN to use instead of the first mouse found")
    p.add_argument("--record", metavar="FILE", help=argparse.SUPPRESS)
    p = sub.add_parser("dpi", help="show the DPI, or set it live with `dpi set <value>`")
    p.add_argument("action", nargs="?", choices=["show", "set"], default="show")
    p.add_argument("value", nargs="?")
    p.add_argument("--json", action="store_true")
    p.add_argument("--node", help=argparse.SUPPRESS)
    p = sub.add_parser("led", help="show the LEDs, or set one live with `led set <effect>`")
    p.add_argument("action", nargs="?", choices=["show", "set"], default="show")
    p.add_argument("effect", nargs="?")
    p.add_argument("colour", nargs="?")
    p.add_argument("--period", help="breathe or cycle period in ms (1000-20000)")
    p.add_argument("--zone", type=int, help=argparse.SUPPRESS)
    p.add_argument("--json", action="store_true")
    p.add_argument("--node", help=argparse.SUPPRESS)
    p = sub.add_parser("notify-test", help="show one of the plugin's notifications, as the service sends it")
    p.add_argument("kind", choices=NOTIFY_KINDS)
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("status", help="what is set up, what is missing")
    p.add_argument("--json", action="store_true")
    p.add_argument("--no-bar", action="store_true", help="skip asking Omarchy about the bar")
    for name, text in (("setup", "link the CLI and install the udev rule (asks for your password)"),
                       ("uninstall", "remove the CLI link and the udev rule, before `omarchy plugin remove`")):
        p = sub.add_parser(name, help=text)
        p.add_argument("--json", action="store_true")
        p.add_argument("--sudo", action="store_true", help="use sudo in this terminal instead of the password dialog")
        p.add_argument("--no-root", action="store_true", help="leave the udev rule alone")
    return parser


HANDLERS = {"list": cmd_list, "info": cmd_info, "dpi": cmd_dpi, "led": cmd_led, "notify-test": cmd_notify_test, "status": cmd_status,
            "setup": cmd_setup, "uninstall": cmd_uninstall}


def main(argv=None):
    args = build_parser().parse_args(argv)
    try:
        return HANDLERS[args.cmd](args)
    except hidpp.HidppError as err:
        return _fail(err, getattr(args, "json", False))
    except OSError as err:
        return _fail(hidpp.HidppError(str(err)), getattr(args, "json", False))
