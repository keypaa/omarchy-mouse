"""HID++ 2.0 transport over a hidraw node, read-only by construction.

A request is a long report (0x11, 20 bytes):
    [0x11, device index, feature index, function << 4 | software id, 16 params]
The reply echoes the first four bytes. Errors come back as
    [.., 0xFF, feature index, function|swid, error code]   (HID++ 2.0)
    [.., 0x8F, feature index, function|swid, error code]   (HID++ 1.0, from
                                                          the receiver when the
                                                          mouse is unreachable)
The kernel driver shares the node, so replies to its own requests and
notifications arrive too; they are skipped by matching on our software id.
"""

import os
import select
import time

REPORT_SHORT = 0x10
REPORT_LONG = 0x11
LONG_LEN = 20
DEVICE_INDEX = 0xFF  # the receiver's driver rewrites it on a paired device's node
SOFTWARE_ID = 0x0A   # the kernel uses 0x01; anything 0x2-0xF is ours to pick
TIMEOUT = 1.0

ROOT = 0x0000
FEATURE_SET = 0x0001
DEVICE_INFORMATION = 0x0003
DEVICE_NAME = 0x0005
ADJUSTABLE_DPI = 0x2201
ONBOARD_PROFILES = 0x8100
COLOR_LED_EFFECTS = 0x8070

# (feature id, function) pairs that only read. Anything not here or in
# SETTERS is refused before a byte is written (SPEC §4 v0.1 scope 4, v0.3
# scope 2).
ALLOWED = frozenset({
    (ROOT, 0),                # getFeature
    (ROOT, 1),                # getProtocolVersion
    (FEATURE_SET, 0),         # getCount
    (FEATURE_SET, 1),         # getFeatureId
    (DEVICE_INFORMATION, 0),  # getDeviceInfo
    (DEVICE_INFORMATION, 1),  # getFwInfo
    (DEVICE_INFORMATION, 2),  # getSerialNumber
    (DEVICE_NAME, 0),         # getCount
    (DEVICE_NAME, 1),         # getDeviceName
    (DEVICE_NAME, 2),         # getType
    (ADJUSTABLE_DPI, 0),      # getSensorCount
    (ADJUSTABLE_DPI, 1),      # getSensorDpiList
    (ADJUSTABLE_DPI, 2),      # getSensorDpi
    (ONBOARD_PROFILES, 0),    # getProfilesDescription
    (ONBOARD_PROFILES, 2),    # getOnboardMode
    (ONBOARD_PROFILES, 4),    # getCurrentProfile
    (ONBOARD_PROFILES, 5),    # memoryRead
    (COLOR_LED_EFFECTS, 0),   # getInfo
    (COLOR_LED_EFFECTS, 1),   # getZoneInfo
    (COLOR_LED_EFFECTS, 2),   # getZoneEffectInfo
    (COLOR_LED_EFFECTS, 14),  # getZoneEffect
})

# Pairs that change the mouse. Sent only through request(..., write=True).
# Nothing here touches flash or the onboard mode (v0.3).
SETTERS = frozenset({
    (ADJUSTABLE_DPI, 3),      # setSensorDpi: live, lost at power-off
    (COLOR_LED_EFFECTS, 3),   # setZoneEffect, persistence 0 only (below)
})

HIDPP20_ERRORS = {
    1: "unknown", 2: "invalid argument", 3: "out of range", 4: "hardware error",
    5: "logitech internal", 6: "invalid feature index", 7: "invalid function",
    8: "busy", 9: "unsupported",
}


class HidppError(Exception):
    """Base class; `code` is the CLI exit code (SPEC §4 v0.1, scope 5)."""
    code = 1


class NotAllowed(HidppError):
    """A request outside the read-only allow-list. Never reaches the device."""


class NoAccess(HidppError):
    code = 3


class NotAnswering(HidppError):
    code = 4


class FeatureMissing(HidppError):
    pass


class DeviceError(HidppError):
    def __init__(self, error, feature_id, function):
        self.error = error
        name = HIDPP20_ERRORS.get(error, "error 0x%02X" % error)
        super().__init__("feature 0x%04X function %d: %s" % (feature_id, function, name))


class Hidraw:
    """A hidraw node: write one report, read one report with a timeout."""

    def __init__(self, path):
        self.path = path
        try:
            self.fd = os.open(path, os.O_RDWR | os.O_NONBLOCK | os.O_CLOEXEC)
        except PermissionError:
            raise NoAccess("no permission on %s: run `mouse setup`" % path) from None
        except FileNotFoundError:
            raise NotAnswering("%s is gone" % path) from None

    def write(self, data):
        os.write(self.fd, bytes(data))

    def read(self, timeout):
        ready, _, _ = select.select([self.fd], [], [], max(0.0, timeout))
        if not ready:
            return None
        try:
            return os.read(self.fd, 64)
        except BlockingIOError:
            return None

    def close(self):
        os.close(self.fd)


class Transport:
    """Sends allow-listed requests and matches their replies.

    `device` needs write(bytes) and read(timeout) -> bytes | None.
    `recorder`, if given, is called with (request, reply) for each exchange.
    """

    def __init__(self, device, timeout=TIMEOUT, recorder=None, clock=time.monotonic):
        self.device = device
        self.timeout = timeout
        self.recorder = recorder
        self.clock = clock
        self.indexes = {ROOT: 0}

    def request(self, feature_id, function, params=b"", write=False):
        """Call `function` of `feature_id` and return the 16 reply params.

        A setter needs write=True, and a getter must not have it: a write is
        never a side effect of reading, nor a read mislabelled.
        """
        pair = (feature_id, function)
        if write and pair not in SETTERS:
            raise NotAllowed("feature 0x%04X function %d is not an allowed write" % pair)
        if not write and pair not in ALLOWED:
            raise NotAllowed("feature 0x%04X function %d is not allowed" % pair)
        # Every write must be undone by a power-cycle (SPEC §4, write rule):
        # an LED effect is sent only with persistence 0 (live), never 1 (flash).
        if pair == (COLOR_LED_EFFECTS, 3) and (len(params) != 13 or params[12] != 0):
            raise NotAllowed("setZoneEffect only with 13 params and persistence 0")
        index = self.feature_index(feature_id)
        return self._exchange(index, feature_id, function, params)

    def feature_index(self, feature_id):
        if feature_id not in self.indexes:
            reply = self._exchange(0, ROOT, 0, bytes([feature_id >> 8, feature_id & 0xFF]))
            if reply[0] == 0:
                raise FeatureMissing("the mouse has no feature 0x%04X" % feature_id)
            self.indexes[feature_id] = reply[0]
        return self.indexes[feature_id]

    def _exchange(self, index, feature_id, function, params):
        params = bytes(params)[:16]
        func_swid = (function << 4) | SOFTWARE_ID
        msg = bytes([REPORT_LONG, DEVICE_INDEX, index, func_swid]) + params.ljust(16, b"\0")
        self.device.write(msg)
        deadline = self.clock() + self.timeout
        while True:
            left = deadline - self.clock()
            if left <= 0:
                raise NotAnswering("the mouse did not answer (asleep or off?)")
            reply = self.device.read(left)
            if reply is None:
                continue
            reply = bytes(reply)
            if len(reply) < 7 or reply[0] not in (REPORT_SHORT, REPORT_LONG):
                continue
            if reply[2] == 0xFF and reply[3] == index and reply[4] == func_swid:
                self._record(msg, reply)
                raise DeviceError(reply[5], feature_id, function)
            if reply[2] == 0x8F and reply[3] == index and reply[4] == func_swid:
                self._record(msg, reply)
                raise NotAnswering("the receiver cannot reach the mouse (asleep or off?)")
            if reply[2] == index and reply[3] == func_swid:
                self._record(msg, reply)
                return reply[4:].ljust(16, b"\0")[:16]
            # Someone else's reply or a notification: not ours, keep waiting.

    def _record(self, msg, reply):
        if self.recorder:
            self.recorder(msg, reply)
