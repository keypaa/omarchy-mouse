"""An emulated HID++ 2.0 mouse for tests: answers like a G Pro Wireless.

It speaks through the same write()/read() interface as hidpp.Hidraw, and
can be told to inject stray reports, stay silent, or return errors.
"""

import collections
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

SERIAL = b"SERIAL123456"
UNIT_ID = b"\xba\x26\x21\xc7"

# index -> (feature id, flags, version)
FEATURES = [
    (0x0000, 0, 0), (0x0001, 0, 1), (0x0003, 0, 2), (0x0005, 0, 0),
    (0x1D4B, 0, 0), (0x0020, 0, 0), (0x1001, 0, 0), (0x00C2, 0, 0),
    (0x00D0, 0, 3), (0x1802, 0x40 | 0x20, 0), (0x2201, 0, 1), (0x8060, 0, 0),
    (0x8070, 0, 3), (0x8100, 0, 0),
]


class FakeMouse:
    def __init__(self, name=b"G Pro Wireless Gaming Mouse", features=FEATURES):
        self.name = name
        self.features = features
        self.writes = []
        self.queue = collections.deque()
        self.before_reply = []     # reports injected ahead of every reply
        self.silent = False
        self.offline = False       # answer like the receiver when the mouse is off
        self.errors = {}           # (index, function) -> HID++ 2.0 error code
        self.dpi = 1600
        self.dpi_list = bytes.fromhex("0064e0326400")   # 100-25600 step 50
        self.onboard_mode = 1
        self.profile = bytes.fromhex("010100900120034006800c0019ffffff")
        self.dpi_writes = []
        self.ignore_dpi_writes = False
        self.led_writes = []    # raw setZoneEffect params

    # Transport interface -------------------------------------------------
    def write(self, data):
        data = bytes(data)
        self.writes.append(data)
        if self.silent:
            return
        self.queue.extend(self.before_reply)
        if self.offline:
            self.queue.append(bytes([0x10, data[1], 0x8F, data[2], data[3], 0x09, 0]))
            return
        index, func_swid = data[2], data[3]
        function = func_swid >> 4
        if (index, function) in self.errors:
            err = self.errors[(index, function)]
            self.queue.append(bytes([0x11, data[1], 0xFF, index, func_swid, err]) + b"\0" * 14)
            return
        params = self.answer(index, function, data[4:])
        self.queue.append(bytes([0x11, data[1], index, func_swid]) + bytes(params).ljust(16, b"\0"))

    def read(self, timeout):
        return self.queue.popleft() if self.queue else None

    # Device behaviour ----------------------------------------------------
    def index_of(self, fid):
        for i, (f, _, _) in enumerate(self.features):
            if f == fid:
                return i
        return 0

    def answer(self, index, function, p):
        fid = self.features[index][0] if index < len(self.features) else None
        if fid == 0x0000 and function == 0:
            i = self.index_of((p[0] << 8) | p[1])
            return bytes([i, self.features[i][1] if i else 0, self.features[i][2] if i else 0])
        if fid == 0x0000 and function == 1:
            return bytes([4, 2, p[2]])
        if fid == 0x0001 and function == 0:
            return bytes([len(self.features) - 1])
        if fid == 0x0001 and function == 1:
            f, flags, version = self.features[p[0]]
            return bytes([f >> 8, f & 0xFF, flags, version])
        if fid == 0x0003 and function == 0:
            return bytes([2]) + UNIT_ID + bytes([0x00, 0x04]) + bytes.fromhex("4079C0880000") + bytes([0, 0x01])
        if fid == 0x0003 and function == 1:
            if p[0] == 0:
                return bytes([0]) + b"U1 " + bytes([0x51, 0x02, 0x00, 0x16])
            return bytes([1]) + b"BOT" + bytes([0x83, 0x05, 0x00, 0x09])
        if fid == 0x0003 and function == 2:
            return SERIAL
        if fid == 0x0005 and function == 0:
            return bytes([len(self.name)])
        if fid == 0x0005 and function == 1:
            return self.name[p[0]:p[0] + 16]
        if fid == 0x0005 and function == 2:
            return bytes([3])
        if fid == 0x2201 and function == 0:
            return bytes([1])
        if fid == 0x2201 and function == 1:
            return bytes([0]) + self.dpi_list
        if fid == 0x2201 and function == 2:
            return bytes([0, self.dpi >> 8, self.dpi & 0xFF, 0x03, 0x20])
        if fid == 0x2201 and function == 3:
            value = (p[1] << 8) | p[2]
            self.dpi_writes.append(value)
            if not self.ignore_dpi_writes:
                self.dpi = value
            return bytes([0, p[1], p[2]])
        if fid == 0x8100 and function == 0:
            return bytes.fromhex("010301050108100000ff0a04")
        if fid == 0x8100 and function == 2:
            return bytes([self.onboard_mode])
        if fid == 0x8100 and function == 4:
            return bytes([0, 1])
        if fid == 0x8100 and function == 5:
            if (p[0], p[1], p[2]) == (0, 1, 0) and p[3] == 0:
                return self.profile
            if (p[0], p[1], p[2]) == (0, 1, 0) and p[3] in (0xD0, 0xE0):   # LED slots
                return bytes.fromhex("0300000000001f400000000300000000001f40000000ffffffffffffffffffff")[p[3] - 0xD0:][:16]
            return b"\xff" * 16
        if fid == 0x8070 and function == 0:
            return bytes.fromhex("020003000400")
        if fid == 0x8070 and function == 1:
            return bytes([p[0], 0, p[0] + 1, 4])      # zone 0 primary, zone 1 logo
        if fid == 0x8070 and function == 2:
            return bytes([p[0], p[1], 0, (0x00, 0x01, 0x03, 0x0A)[p[1]]])
        if fid == 0x8070 and function == 14:
            return bytes(16)
        if fid == 0x8070 and function == 3:
            self.led_writes.append(bytes(p[:13]))
            return bytes(16)
        return b""


class FakeClock:
    """Each read that finds nothing advances time, so timeouts end at once."""

    def __init__(self, mouse):
        self.now = 0.0
        self.mouse = mouse
        original = mouse.read

        def read(timeout):
            report = original(timeout)
            if report is None:
                self.now += timeout
            return report

        mouse.read = read

    def __call__(self):
        return self.now
