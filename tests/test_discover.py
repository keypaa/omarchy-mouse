"""Device discovery (SPEC §4 v0.1 scope 2; v0.5: the cable while charging)."""

import os
import tempfile
import unittest

from mouselib import discover


def make(root, node, product, online=None):
    d = os.path.join(root, node, "device")
    os.makedirs(d)
    with open(os.path.join(d, "uevent"), "w") as f:
        f.write("DRIVER=logitech-hidpp-device\nHID_ID=0003:0000046D:0000%s\nHID_NAME=Logitech G Pro\n" % product)
    if online is not None:
        s = os.path.join(d, "power_supply", "hidpp_battery_0")
        os.makedirs(s)
        with open(os.path.join(s, "online"), "w") as f:
            f.write("1\n" if online else "0\n")


class Discover(unittest.TestCase):
    def nodes(self, *devices):
        with tempfile.TemporaryDirectory() as root:
            for args in devices:
                make(root, *args)
            return [os.path.basename(d["node"]) for d in discover.find_devices(root)]

    def test_wireless_when_online(self):
        self.assertEqual(self.nodes(("hidraw3", "4079", True))[0], "hidraw3")

    def test_charging_on_the_cable(self):
        # 2026-12-15: receiver's node offline, the cable's battery node online
        got = self.nodes(("hidraw3", "4079", False), ("hidraw5", "C088"), ("hidraw6", "C088"), ("hidraw7", "C088", True))
        self.assertEqual(got[0], "hidraw7")

    def test_unknown_online_state_keeps_preference(self):
        self.assertEqual(self.nodes(("hidraw2", "1234"), ("hidraw3", "4079"))[0], "hidraw3")


if __name__ == "__main__":
    unittest.main()
