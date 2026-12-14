"""`mouse`: list, info, setup. Exit codes and JSON shapes are in SPEC §4 v0.1."""

import argparse
import json
import os
import sys

from . import __version__, discover, hidpp, info

RULE_NAME = "70-keypaa-mouse.rules"
ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
RULE_SRC = os.path.join(ROOT, "udev", RULE_NAME)
RULE_DST = os.path.join("/etc/udev/rules.d", RULE_NAME)

NO_MOUSE = 2


class NoMouse(hidpp.HidppError):
    code = NO_MOUSE


def setup_commands():
    return [
        "sudo install -m 644 %s %s" % (RULE_SRC, RULE_DST),
        "sudo udevadm control --reload",
        "sudo udevadm trigger --subsystem-match=hidraw",
    ]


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


def _access_ok(node):
    return os.access(node, os.R_OK | os.W_OK)


def cmd_setup(args):
    devices = discover.find_devices()
    installed = os.path.exists(RULE_DST)
    access = bool(devices) and _access_ok(devices[0]["node"])
    if args.json:
        print(json.dumps({"ruleInstalled": installed, "access": access,
                          "commands": setup_commands()}, indent=2))
        return 0
    if access:
        print("Access works: %s is readable and writable." % devices[0]["node"])
        return 0
    print("To let `mouse` talk to Logitech devices, install the udev rule once:\n")
    for line in setup_commands():
        print("  " + line)
    print("\nIt tags Logitech hidraw nodes `uaccess`: only the logged-in user gets access.")
    if installed:
        print("The rule is already installed; unplug and replug the receiver.")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(prog="mouse", description="Logitech HID++ mice on Omarchy.")
    parser.add_argument("--version", action="version", version="mouse " + __version__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("list", help="HID++ mice found")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("info", help="name, firmware and features of the mouse")
    p.add_argument("--json", action="store_true")
    p.add_argument("--serial", action="store_true", help="also show the serial number and unit id")
    p.add_argument("--node", help="a /dev/hidrawN to use instead of the first mouse found")
    p.add_argument("--record", metavar="FILE", help=argparse.SUPPRESS)
    p = sub.add_parser("setup", help="how to give your user access to the mouse")
    p.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    handler = {"list": cmd_list, "info": cmd_info, "setup": cmd_setup}[args.cmd]
    try:
        return handler(args)
    except hidpp.HidppError as err:
        return _fail(err, getattr(args, "json", False))
    except OSError as err:
        return _fail(hidpp.HidppError(str(err)), getattr(args, "json", False))
