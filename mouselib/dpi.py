"""DPI: read it, and set it live (SPEC §4 v0.3).

Live means setSensorDpi (0x2201 fn 3): it takes effect at once, even with
onboard profiles on (checked on a G Pro, 2026-12-14), and is lost at
power-off. Nothing here writes to the mouse's memory or changes its mode.
"""

from . import hidpp

ONBOARD = 1
HOST = 2
PROFILE_FORMATS = (0x03,)   # rate, default idx, shift idx, 5 x DPI (LE), ...


class InvalidValue(hidpp.HidppError):
    """Refused before anything is sent."""
    code = 6


def decode_dpi_list(params):
    """getSensorDpiList params (after the sensor byte) -> list of entries.

    Each entry is {"value": n} or {"min": a, "max": b, "step": s}. Values are
    big-endian words ending at 0; a word with the top three bits set is the
    step of a range between the value before it and the value after it.
    """
    words = []
    for i in range(0, len(params) - 1, 2):
        w = (params[i] << 8) | params[i + 1]
        if w == 0:
            break
        words.append(w)
    entries, i = [], 0
    while i < len(words):
        if i + 2 < len(words) and words[i + 1] >> 13 == 0b111:
            entries.append({"min": words[i], "max": words[i + 2], "step": words[i + 1] & 0x1FFF})
            i += 3
        elif words[i] >> 13 == 0b111:
            i += 1   # a step with nothing on one side: malformed, skip it
        else:
            entries.append({"value": words[i]})
            i += 1
    return entries


def fits(value, entries):
    for e in entries:
        if "value" in e and value == e["value"]:
            return True
        if "min" in e and e["min"] <= value <= e["max"] and e["step"] and (value - e["min"]) % e["step"] == 0:
            return True
    return False


def describe(entries):
    parts = []
    for e in entries:
        if "value" in e:
            parts.append(str(e["value"]))
        else:
            parts.append("%d-%d step %d" % (e["min"], e["max"], e["step"]))
    return ", ".join(parts)


def decode_profile(data):
    """First bytes of an onboard profile (format 0x03) -> default index, levels."""
    levels = []
    for i in range(5):
        v = data[3 + 2 * i] | (data[4 + 2 * i] << 8)
        levels.append(v if v not in (0, 0xFFFF) else None)
    default = data[1] if data[1] < 5 and levels[data[1]] else None
    return {"default": default, "levels": levels}


def sensor_dpi(t, sensor=0):
    r = t.request(hidpp.ADJUSTABLE_DPI, 2, bytes([sensor]))
    return (r[1] << 8) | r[2], (r[3] << 8) | r[4]


def dpi_list(t, sensor=0):
    r = t.request(hidpp.ADJUSTABLE_DPI, 1, bytes([sensor]))
    return decode_dpi_list(r[1:])


def profile_levels(t):
    """The active onboard profile's DPI levels, or None when not readable."""
    try:
        mode = t.request(hidpp.ONBOARD_PROFILES, 2)[0]
        desc = t.request(hidpp.ONBOARD_PROFILES, 0)
        cur = t.request(hidpp.ONBOARD_PROFILES, 4)
    except (hidpp.FeatureMissing, hidpp.DeviceError):
        return None
    out = {"mode": {ONBOARD: "onboard", HOST: "host"}.get(mode, "mode %d" % mode),
           "profile": None, "default": None, "levels": []}
    sector = (cur[0] << 8) | cur[1]
    if mode != ONBOARD or desc[1] not in PROFILE_FORMATS or sector == 0:
        return out
    try:
        data = t.request(hidpp.ONBOARD_PROFILES, 5, bytes([sector >> 8, sector & 0xFF, 0, 0]))
    except hidpp.DeviceError:
        return out
    out["profile"] = sector
    out.update(decode_profile(data))
    return out


def read_dpi(t):
    """Everything `mouse dpi` shows."""
    current, default = sensor_dpi(t)
    entries = dpi_list(t)
    out = {"current": current, "default": default, "supported": entries,
           "sensors": t.request(hidpp.ADJUSTABLE_DPI, 0)[0]}
    profile = profile_levels(t)
    if profile:
        out["onboard"] = profile
    return out


def parse_value(text):
    try:
        value = int(str(text).strip(), 10)
    except ValueError:
        raise InvalidValue("not a DPI value: %r" % text) from None
    if value <= 0:
        raise InvalidValue("DPI must be positive: %d" % value)
    return value


def set_dpi(t, value):
    """Set the live DPI of sensor 0 and return what the mouse reads back."""
    value = parse_value(value)
    entries = dpi_list(t)
    if not fits(value, entries):
        raise InvalidValue("%d is not a DPI this mouse takes (%s)" % (value, describe(entries)))
    t.request(hidpp.ADJUSTABLE_DPI, 3, bytes([0, value >> 8, value & 0xFF]), write=True)
    now, _ = sensor_dpi(t)
    if now != value:
        raise hidpp.HidppError("sent %d but the mouse reports %d" % (value, now))
    return now
