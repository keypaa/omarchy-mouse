"""LED effects, live only (SPEC §4 v0.4).

setZoneEffect (0x8070 fn 3) with persistence 0 shows at once and is undone
by a power-cycle (gate on a G Pro, 2026-12-14). The transport refuses any
other persistence value. Writes go only to zones a gate has proven.
"""

import re

from . import dpi, hidpp

LOCATIONS = {1: "primary", 2: "logo"}
EFFECTS = {0x00: "off", 0x01: "fixed", 0x03: "cycle", 0x0A: "breathe"}
EFFECT_IDS = {name: eid for eid, name in EFFECTS.items()}
PROVEN_LOCATIONS = (2,)      # logo: the v0.4 gate
PROFILE_LED_OFFSET = 0xD0    # format 0x03: one 11-byte record per zone

InvalidValue = dpi.InvalidValue


def parse_colour(text):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", str(text).strip())
    if not m:
        raise InvalidValue("not a colour (#rrggbb): %r" % text)
    return bytes.fromhex(m.group(1))


def build_record(effect, colour=None):
    """The 11-byte effect record: id, then 10 parameter bytes.

    Only off and fixed: breathe was refused and cycle went dark on the G Pro
    (2026-12-14), though the layout matches libratbag's. Later version.
    """
    rec = bytearray(11)
    if effect == "off":
        pass
    elif effect == "fixed":
        rec[0] = 0x01
        rec[1:4] = parse_colour(colour)
    elif effect in ("breathe", "cycle"):
        raise InvalidValue("%s is not available yet (see ROADMAP.md)" % effect)
    else:
        raise InvalidValue("unknown effect: %r (off, fixed)" % effect)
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
    """Zones with their location and the effects they list."""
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


def stored_effects(t, count):
    """The active profile's LED records (power-on effects), or None."""
    profile = dpi.profile_levels(t)
    if not profile or not profile.get("profile"):
        return None
    sector = profile["profile"]
    data = b""
    for off in range(PROFILE_LED_OFFSET, PROFILE_LED_OFFSET + 11 * count, 16):
        data += bytes(t.request(hidpp.ONBOARD_PROFILES, 5, bytes([sector >> 8, sector & 0xFF, 0, off])))
    return [decode_record(data[11 * z:11 * z + 11]) for z in range(count)]


def read_led(t):
    zs = zones(t)
    try:
        stored = stored_effects(t, len(zs))
    except hidpp.DeviceError:
        stored = None
    for z in zs:
        z["powerOn"] = stored[z["zone"]] if stored else None
    return {"zones": zs}


def set_effect(t, effect, colour=None, zone=None):
    """Set a live effect on a proven zone. Returns what was sent, decoded."""
    rec = build_record(effect, colour)   # refuses junk before reading
    zs = zones(t)
    if zone is None:
        candidates = [z for z in zs if z["writable"]]
        if not candidates:
            raise InvalidValue("this mouse has no LED zone checked for live writes")
        target = candidates[0]
    else:
        target = next((z for z in zs if z["zone"] == zone), None)
        if target is None:
            raise InvalidValue("no zone %d" % zone)
        if not target["writable"]:
            raise InvalidValue("zone %d (%s) is not checked for live writes" % (zone, target["location"]))
    if rec[0] not in {e["id"] for e in target["effects"]}:
        raise InvalidValue("zone %d does not list the %s effect" % (target["zone"], effect))
    params = bytes([target["zone"]]) + rec + b"\x00"   # persistence 0: live
    t.request(hidpp.COLOR_LED_EFFECTS, 3, params, write=True)
    out = decode_record(rec)
    out["zone"] = target["zone"]
    out["location"] = target["location"]
    return out
