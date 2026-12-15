"""LED effects (SPEC §4 v0.4, fixed in v0.5).

setZoneEffect (0x8070 fn 3) takes [zone, effect *position* in the zone's
list, 10 parameter bytes, flag]. Not the effect id: on the G Pro the list is
off, fixed, cycle, breathe at positions 0-3, so ids 0 and 1 happened to work
and ids 3 / 0x0A failed (2026-12-15). The transport refuses any flag but 0.

On the G Pro a lighting change survives the power switch (after the
start-up cycle it goes back to it). The user accepted that on 2026-12-15 on
one condition: "default" always restores exactly the effect the mouse's
profile stores. Writes go only to zones checked on the mouse (the logo).
"""

import re

from . import dpi, hidpp

LOCATIONS = {1: "primary", 2: "logo"}
EFFECTS = {0x00: "off", 0x01: "fixed", 0x03: "cycle", 0x0A: "breathe"}
EFFECT_IDS = {name: eid for eid, name in EFFECTS.items()}
CHOICES = ("off", "fixed", "breathe", "cycle", "default")
PROVEN_LOCATIONS = (2,)      # logo: checked on the G Pro
PROFILE_LED_OFFSET = 0xD0    # format 0x03: one 11-byte record per zone
PERIOD_MIN, PERIOD_MAX = 1000, 20000
DEFAULT_PERIOD = {"cycle": 8000, "breathe": 4000}

InvalidValue = dpi.InvalidValue


def parse_colour(text):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", str(text if text is not None else "").strip())
    if not m:
        raise InvalidValue("not a colour (#rrggbb): %r" % text)
    return bytes.fromhex(m.group(1))


def parse_period(text, effect):
    if text is None:
        return DEFAULT_PERIOD[effect]
    try:
        value = int(str(text).strip(), 10)
    except ValueError:
        raise InvalidValue("not a period in ms: %r" % text) from None
    if not PERIOD_MIN <= value <= PERIOD_MAX:
        raise InvalidValue("period must be %d-%d ms: %d" % (PERIOD_MIN, PERIOD_MAX, value))
    return value


def build_record(effect, colour=None, period=None):
    """An 11-byte record as the profile stores it: effect id, 10 params.

    Params (same layout live and in the profile): fixed colour 0-2; breathe
    colour 0-2, period 3-4, waveform 5 (0 = default), brightness 6
    (0 = 100%); cycle period 5-6, brightness 7. Periods big-endian, in ms.
    """
    rec = bytearray(11)
    if effect == "off":
        pass
    elif effect == "fixed":
        rec[0] = 0x01
        rec[1:4] = parse_colour(colour)
    elif effect == "breathe":
        rec[0] = 0x0A
        rec[1:4] = parse_colour(colour)
        rec[4:6] = parse_period(period, "breathe").to_bytes(2, "big")
    elif effect == "cycle":
        rec[0] = 0x03
        rec[6:8] = parse_period(period, "cycle").to_bytes(2, "big")
    elif effect == "default":
        raise InvalidValue("default comes from the profile, not from arguments")
    else:
        raise InvalidValue("unknown effect: %r (%s)" % (effect, ", ".join(CHOICES)))
    return bytes(rec)


def decode_record(rec):
    eid = rec[0]
    out = {"effect": EFFECTS.get(eid, "0x%02X" % eid)}
    if eid in (0x01, 0x0A):
        out["colour"] = "#" + bytes(rec[1:4]).hex()
    if eid == 0x0A:
        out["period"] = int.from_bytes(rec[4:6], "big")
    if eid == 0x03:
        out["period"] = int.from_bytes(rec[6:8], "big")
    return out


def zones(t):
    """Zones with their location and the effects they list, in order."""
    count = t.request(hidpp.COLOR_LED_EFFECTS, 0)[0]
    out = []
    for z in range(min(count, 8)):
        info = t.request(hidpp.COLOR_LED_EFFECTS, 1, bytes([z]))
        location = (info[1] << 8) | info[2]
        effects = []
        for e in range(min(info[3], 16)):
            r = t.request(hidpp.COLOR_LED_EFFECTS, 2, bytes([z, e]))
            eid = (r[2] << 8) | r[3]
            effects.append({"index": e, "id": eid, "name": EFFECTS.get(eid, "0x%04X" % eid)})
        out.append({"zone": z, "location": LOCATIONS.get(location, "zone %d" % z),
                    "effects": effects, "writable": location in PROVEN_LOCATIONS})
    return out


def stored_records(t, count):
    """The active profile's raw LED records (power-on effects), or None."""
    profile = dpi.profile_levels(t)
    if not profile or not profile.get("profile"):
        return None
    sector = profile["profile"]
    data = b""
    for off in range(PROFILE_LED_OFFSET, PROFILE_LED_OFFSET + 11 * count, 16):
        data += bytes(t.request(hidpp.ONBOARD_PROFILES, 5, bytes([sector >> 8, sector & 0xFF, 0, off])))
    return [data[11 * z:11 * z + 11] for z in range(count)]


def read_led(t):
    zs = zones(t)
    try:
        stored = stored_records(t, len(zs))
    except hidpp.DeviceError:
        stored = None
    for z in zs:
        z["powerOn"] = decode_record(stored[z["zone"]]) if stored else None
    return {"zones": zs}


def _target(zs, zone):
    if zone is None:
        candidates = [z for z in zs if z["writable"]]
        if not candidates:
            raise InvalidValue("this mouse has no LED zone checked for writes")
        return candidates[0]
    target = next((z for z in zs if z["zone"] == zone), None)
    if target is None:
        raise InvalidValue("no zone %d" % zone)
    if not target["writable"]:
        raise InvalidValue("zone %d (%s) is not checked for writes" % (zone, target["location"]))
    return target


def set_effect(t, effect, colour=None, period=None, zone=None):
    """Set an effect on a checked zone; "default" restores the profile's.

    Returns what was sent, decoded.
    """
    if effect not in CHOICES:
        raise InvalidValue("unknown effect: %r (%s)" % (effect, ", ".join(CHOICES)))
    rec = None if effect == "default" else build_record(effect, colour, period)  # junk refused first
    zs = zones(t)
    target = _target(zs, zone)
    if rec is None:
        stored = stored_records(t, len(zs))
        if not stored:
            raise InvalidValue("no onboard profile to take the default from")
        rec = bytes(stored[target["zone"]])
    position = next((e["index"] for e in target["effects"] if e["id"] == rec[0]), None)
    if position is None:
        raise InvalidValue("zone %d does not list the %s effect" % (target["zone"], decode_record(rec)["effect"]))
    params = bytes([target["zone"], position]) + rec[1:11] + b"\x00"   # flag 0: not saved to flash
    t.request(hidpp.COLOR_LED_EFFECTS, 3, params, write=True)
    out = decode_record(rec)
    out["zone"] = target["zone"]
    out["location"] = target["location"]
    out["default"] = effect == "default"
    return out
