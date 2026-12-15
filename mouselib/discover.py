"""Find Logitech HID++ devices among /sys/class/hidraw (SPEC §4 v0.1, scope 2)."""

import os

SYS_HIDRAW = "/sys/class/hidraw"
LOGITECH = "046D"
# G Pro Wireless: 4079 through its receiver, C088 on its USB cable (while
# charging the receiver loses it and the cable's node answers). More mice
# join here.
PREFERRED = ("4079", "C088")


def _uevent(path):
    out = {}
    try:
        with open(path) as f:
            for line in f:
                key, _, value = line.rstrip("\n").partition("=")
                out[key] = value
    except OSError:
        pass
    return out


def _online(device_dir):
    supplies = os.path.join(device_dir, "power_supply")
    try:
        names = sorted(os.listdir(supplies))
    except OSError:
        return None
    for name in names:
        try:
            with open(os.path.join(supplies, name, "online")) as f:
                return f.read().strip() == "1"
        except OSError:
            continue
    return None


def find_devices(root=SYS_HIDRAW, dev="/dev"):
    """Paired HID++ devices (not receivers): online first, then preferred products."""
    found = []
    try:
        nodes = sorted(os.listdir(root))
    except OSError:
        return found
    for node in nodes:
        device_dir = os.path.join(root, node, "device")
        info = _uevent(os.path.join(device_dir, "uevent"))
        parts = info.get("HID_ID", "").split(":")
        if len(parts) != 3 or parts[1][-4:].upper() != LOGITECH:
            continue
        if info.get("DRIVER") != "logitech-hidpp-device":
            continue
        product = parts[2][-4:].upper()
        found.append({
            "node": os.path.join(dev, node),
            "productId": product,
            "hidName": info.get("HID_NAME", "").strip()[:64],
            "online": _online(device_dir),
        })
    found.sort(key=lambda d: (d["online"] is not True, d["productId"] not in PREFERRED, d["node"]))
    return found
