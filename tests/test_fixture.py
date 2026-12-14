"""Replays the first real probe of a G Pro Wireless (SPEC §4 v0.1, scope 7).

tests/fixtures/gpro-4079.json was recorded with `bin/mouse info --record`
on 2026-12-14; identifiers are zeroed by the recorder.
"""

import json
import pathlib
import unittest

import fakemouse  # noqa: F401  (puts the repo on sys.path)
from fakemouse import FakeClock
from mouselib import hidpp, info

FIXTURE = pathlib.Path(__file__).parent / "fixtures" / "gpro-4079.json"


class Replay:
    """Answers each request with the reply recorded for it (device index ignored)."""

    def __init__(self, exchanges):
        self.replies = {}
        for e in exchanges:
            req = bytes.fromhex(e["request"])
            self.replies[req[:1] + req[2:]] = bytes.fromhex(e["reply"])
        self.pending = []
        self.writes = []

    def write(self, data):
        data = bytes(data)
        self.writes.append(data)
        reply = self.replies.get(data[:1] + data[2:])
        if reply:
            self.pending.append(reply)

    def read(self, timeout):
        return self.pending.pop(0) if self.pending else None


class RealGPro(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(FIXTURE.read_text())
        device = Replay(cls.fixture["exchanges"])
        cls.data = info.read_info(hidpp.Transport(device, clock=FakeClock(device)))
        cls.device = device

    def test_identity(self):
        self.assertEqual(self.fixture["productId"], "4079")
        self.assertEqual(self.data["name"], "G Pro Wireless Gaming Mouse")
        self.assertEqual(self.data["type"], "mouse")
        self.assertEqual(self.data["protocol"], "4.2")
        self.assertEqual(self.data["modelId"], "4079C0880000")

    def test_firmware(self):
        main = [f for f in self.data["firmware"] if f["type"] == "main"]
        self.assertEqual(main, [{"type": "main", "name": "MPM", "version": "15.03", "build": "0031"}])
        self.assertEqual(len(self.data["firmware"]), 4)

    def test_features_the_roadmap_needs(self):
        ids = {f["id"] for f in self.data["features"]}
        self.assertEqual(len(self.data["features"]), 29)
        for fid in ("0x1001", "0x1D4B", "0x2201", "0x8060", "0x8070", "0x8100"):
            self.assertIn(fid, ids)

    def test_replies_come_back_on_device_index_1(self):
        self.assertTrue(all(bytes.fromhex(e["reply"])[1] == 1 for e in self.fixture["exchanges"]))

    def test_recorded_identifiers_are_zeroed(self):
        devinfo_index = next(f["index"] for f in self.data["features"] if f["id"] == "0x0003")
        for e in self.fixture["exchanges"]:
            req, rep = bytes.fromhex(e["request"]), bytes.fromhex(e["reply"])
            if req[2] == devinfo_index and req[3] >> 4 == 0:
                self.assertEqual(rep[5:9], b"\0\0\0\0")

    def test_only_allowed_requests_were_recorded(self):
        index_to_id = {f["index"]: int(f["id"], 16) for f in self.data["features"]}
        for e in self.fixture["exchanges"]:
            req = bytes.fromhex(e["request"])
            self.assertIn((index_to_id[req[2]], req[3] >> 4), hidpp.ALLOWED)


if __name__ == "__main__":
    unittest.main()
