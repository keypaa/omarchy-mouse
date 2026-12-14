"""Read what a HID++ 2.0 device is and what it can do (SPEC §4 v0.1)."""

from . import dpi, hidpp, lighting

# Readable names for feature ids. Unknown ids are shown in hex.
FEATURE_NAMES = {
    0x0000: "Root", 0x0001: "Feature set", 0x0002: "Feature info",
    0x0003: "Device information", 0x0004: "Unit id", 0x0005: "Device name",
    0x0007: "Friendly name", 0x0008: "Keep alive", 0x0020: "Config change",
    0x0021: "Unique random id", 0x00C2: "DFU control", 0x00C3: "Secure DFU",
    0x00D0: "DFU", 0x1000: "Battery status", 0x1001: "Battery voltage",
    0x1004: "Unified battery", 0x1300: "LED control", 0x1814: "Change host",
    0x1815: "Hosts info", 0x1981: "Backlight", 0x1B04: "Reprogrammable keys",
    0x1D4B: "Wireless status", 0x1E00: "Enable hidden features", 0x2005: "Swap buttons",
    0x2100: "Vertical scrolling", 0x2110: "Smart shift", 0x2120: "Hi-res scrolling",
    0x2121: "Hi-res wheel", 0x2130: "Low-res wheel", 0x2150: "Thumbwheel",
    0x2200: "Mouse pointer", 0x2201: "Adjustable DPI", 0x2202: "Extended DPI",
    0x2205: "Pointer speed", 0x2230: "Angle snapping", 0x2240: "Surface tuning",
    0x2250: "Hybrid tracking", 0x8010: "Gaming keys", 0x8020: "Gaming buttons",
    0x8030: "Macro record", 0x8040: "Brightness", 0x8060: "Report rate",
    0x8061: "Extended report rate", 0x8070: "Color LED effects",
    0x8071: "RGB effects", 0x8080: "Per-key lighting", 0x8081: "Per-key lighting v2",
    0x8090: "Mode status", 0x8100: "Onboard profiles", 0x8110: "Mouse button spy",
    0x8111: "Latency monitoring", 0x8120: "Gaming attachments", 0x8123: "Force sensing button",
}

DEVICE_TYPES = [
    "keyboard", "remote control", "numpad", "mouse", "trackpad", "trackball",
    "presenter", "receiver", "headset", "webcam", "steering wheel", "joystick",
    "gamepad", "dock", "speaker", "microphone", "illumination light",
    "programmable controller", "car sim pedals", "adapter",
]

FIRMWARE_TYPES = ["main", "bootloader", "hardware", "touchpad", "optical sensor",
                  "softdevice", "RF companion", "factory application",
                  "RGB custom effect", "motor drive"]

FLAGS = [(0x80, "obsolete"), (0x40, "hidden"), (0x20, "engineering")]


def _ascii(data):
    text = bytes(data).split(b"\0", 1)[0].decode("ascii", "replace")
    return "".join(c if c.isprintable() else "?" for c in text)


def feature_name(fid):
    return FEATURE_NAMES.get(fid, "0x%04X" % fid)


def protocol_version(t):
    r = t.request(hidpp.ROOT, 1, bytes([0, 0, 0x5A]))
    return "%d.%d" % (r[0], r[1])


def features(t):
    count = t.request(hidpp.FEATURE_SET, 0)[0]
    out = [{"id": "0x0000", "index": 0, "name": "Root", "version": 0, "flags": []}]
    for index in range(1, count + 1):
        r = t.request(hidpp.FEATURE_SET, 1, bytes([index]))
        fid = (r[0] << 8) | r[1]
        out.append({
            "id": "0x%04X" % fid,
            "index": index,
            "name": feature_name(fid),
            "version": r[3],
            "flags": [name for bit, name in FLAGS if r[2] & bit],
        })
    return out


def name_and_type(t):
    length = t.request(hidpp.DEVICE_NAME, 0)[0]
    name = b""
    while len(name) < length:
        chunk = t.request(hidpp.DEVICE_NAME, 1, bytes([len(name)]))
        name += chunk[: length - len(name)]
    kind = t.request(hidpp.DEVICE_NAME, 2)[0]
    return _ascii(name)[:64], DEVICE_TYPES[kind] if kind < len(DEVICE_TYPES) else "type %d" % kind


def device_information(t, with_serial=False):
    r = t.request(hidpp.DEVICE_INFORMATION, 0)
    entities = r[0]
    out = {
        "modelId": bytes(r[7:13]).hex().upper(),
        "firmware": [],
    }
    for entity in range(min(entities, 8)):
        f = t.request(hidpp.DEVICE_INFORMATION, 1, bytes([entity]))
        kind = f[0]
        out["firmware"].append({
            "type": FIRMWARE_TYPES[kind] if kind < len(FIRMWARE_TYPES) else "type %d" % kind,
            "name": _ascii(f[1:4]).strip(),
            "version": "%02X.%02X" % (f[4], f[5]),
            "build": "%02X%02X" % (f[6], f[7]),
        })
    if with_serial:
        out["unitId"] = bytes(r[1:5]).hex().upper()
        if r[14] & 0x01:
            out["serial"] = _ascii(t.request(hidpp.DEVICE_INFORMATION, 2)[:12])
    return out


def read_info(t, with_serial=False):
    """Everything `mouse info` shows. Optional features are skipped if absent."""
    out = {"protocol": protocol_version(t)}
    try:
        out["name"], out["type"] = name_and_type(t)
    except hidpp.FeatureMissing:
        out["name"], out["type"] = "", ""
    try:
        out.update(device_information(t, with_serial))
    except hidpp.FeatureMissing:
        out["modelId"], out["firmware"] = "", []
    out["features"] = features(t)
    if any(f["id"] == "0x2201" for f in out["features"]):
        try:
            out["dpi"] = dpi.read_dpi(t)
        except (hidpp.FeatureMissing, hidpp.DeviceError):
            pass
    if any(f["id"] == "0x8070" for f in out["features"]):
        try:
            out["led"] = lighting.read_led(t)
        except (hidpp.FeatureMissing, hidpp.DeviceError):
            pass
    return out
