"""Live lighting (SPEC §4 v0.4, criteria 5-6)."""

import contextlib
import io
import json
import unittest
from unittest import mock

from fakemouse import FakeClock, FakeMouse
from mouselib import cli, hidpp, lighting


def transport(mouse):
    return hidpp.Transport(mouse, clock=FakeClock(mouse))


class Persistence(unittest.TestCase):
    def test_transport_refuses_any_persistence_but_zero(self):
        mouse = FakeMouse()
        t = transport(mouse)
        rec = lighting.build_record("fixed", "#ff0000")
        for tail in (b"\x01", b"\x02", b"\xff", b"", b"\x00\x00"):
            with self.assertRaises(hidpp.NotAllowed):
                t.request(0x8070, 3, b"\x01" + rec + tail, write=True)
        self.assertEqual(mouse.led_writes, [])

    def test_library_always_sends_zero(self):
        mouse = FakeMouse()
        for effect, colour in (("off", None), ("fixed", "#00ff00"), ("breathe", "#0000ff"), ("cycle", None), ("default", None)):
            lighting.set_effect(transport(mouse), effect, colour)
        self.assertEqual(len(mouse.led_writes), 5)
        for sent in mouse.led_writes:
            self.assertEqual((len(sent), sent[0], sent[12]), (13, 1, 0))

    def test_setter_needs_write_true(self):
        mouse = FakeMouse()
        with self.assertRaises(hidpp.NotAllowed):
            transport(mouse).request(0x8070, 3, bytes(13))
        self.assertEqual(mouse.led_writes, [])


class Records(unittest.TestCase):
    def test_build(self):
        self.assertEqual(lighting.build_record("off").hex(), "00" * 11)
        self.assertEqual(lighting.build_record("fixed", "#FF8000").hex(), "01ff8000" + "00" * 7)
        self.assertEqual(lighting.build_record("breathe", "00ff00", "3000").hex(), "0a00ff000bb8" + "00" * 5)
        self.assertEqual(lighting.build_record("cycle").hex(), "030000000000" + "1f40" + "000000")

    def test_profile_slot_decodes(self):
        slot = bytes.fromhex("0300000000001f40000000")
        self.assertEqual(lighting.decode_record(slot), {"effect": "cycle", "period": 8000})

    def test_refusals(self):
        for args in (("blink",), ("fixed", "red"), ("fixed", "#12345"), ("fixed", None),
                     ("breathe", None), ("cycle", None, "999"), ("cycle", None, "20001"),
                     ("breathe", "#ffffff", "x"), ("default",)):
            with self.assertRaises(lighting.InvalidValue) as cm:
                lighting.build_record(*args)
            self.assertEqual(cm.exception.code, 6)


class Positions(unittest.TestCase):
    """setZoneEffect takes the effect's position in the zone's list, not its
    id (G Pro, 2026-12-15: id 3 ran breathe, id 0x0A was refused)."""

    def sent(self, effect, colour=None, period=None):
        mouse = FakeMouse()
        lighting.set_effect(transport(mouse), effect, colour, period)
        return mouse.led_writes[0].hex(" ")

    def test_exact_bytes(self):
        self.assertEqual(self.sent("off"), "01 00 00 00 00 00 00 00 00 00 00 00 00")
        self.assertEqual(self.sent("fixed", "#ff0000"), "01 01 ff 00 00 00 00 00 00 00 00 00 00")
        # the write that put the user's logo back on its cycle, 2026-12-15
        self.assertEqual(self.sent("cycle"), "01 02 00 00 00 00 00 1f 40 00 00 00 00")
        self.assertEqual(self.sent("breathe", "#00ff00", "4000"), "01 03 00 ff 00 0f a0 00 00 00 00 00 00")

    def test_default_is_the_profile_record(self):
        self.assertEqual(self.sent("default"), "01 02 00 00 00 00 00 1f 40 00 00 00 00")


class Zones(unittest.TestCase):
    def test_read(self):
        data = lighting.read_led(transport(FakeMouse()))
        z0, z1 = data["zones"]
        self.assertEqual((z0["location"], z0["writable"]), ("primary", False))
        self.assertEqual((z1["location"], z1["writable"]), ("logo", True))
        self.assertEqual([e["name"] for e in z1["effects"]], ["off", "fixed", "cycle", "breathe"])
        self.assertEqual(z1["powerOn"], {"effect": "cycle", "period": 8000})

    def test_unproven_zone_is_never_written(self):
        mouse = FakeMouse()
        with self.assertRaises(lighting.InvalidValue):
            lighting.set_effect(transport(mouse), "fixed", "#ffffff", zone=0)
        with self.assertRaises(lighting.InvalidValue):
            lighting.set_effect(transport(mouse), "fixed", "#ffffff", zone=7)
        self.assertEqual(mouse.led_writes, [])

    def test_reading_never_writes(self):
        mouse = FakeMouse()
        lighting.read_led(transport(mouse))
        self.assertEqual((mouse.led_writes, mouse.dpi_writes), ([], []))


class Cli(unittest.TestCase):
    def run_cli(self, *argv):
        mouse = FakeMouse()
        mouse.close = lambda: None
        real = hidpp.Transport.__init__

        def init(self, device, **kw):
            real(self, device, clock=FakeClock(device), **kw)

        device = {"node": "/dev/hidraw3", "productId": "4079", "hidName": "G Pro", "online": True}
        out = io.StringIO()
        with mock.patch.object(cli.discover, "find_devices", return_value=[device]), \
             mock.patch.object(cli.hidpp, "Hidraw", lambda p: mouse), \
             mock.patch.object(hidpp.Transport, "__init__", init), \
             contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = cli.main(list(argv))
        return code, out.getvalue(), mouse

    def test_set_fixed(self):
        code, out, mouse = self.run_cli("led", "set", "fixed", "#00ff00", "--json")
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out), {"effect": "fixed", "colour": "#00ff00", "zone": 1, "location": "logo", "default": False})
        self.assertEqual(len(mouse.led_writes), 1)

    def test_invalid_exits_6_and_sends_nothing(self):
        for argv in (("led", "set", "fixed", "red"), ("led", "set"), ("led", "set", "fixed", "#00ff00", "--zone", "0")):
            code, _, mouse = self.run_cli(*argv, "--json")
            self.assertEqual(code, 6, argv)
            self.assertEqual(mouse.led_writes, [], argv)

    def test_info_includes_led(self):
        code, out, _ = self.run_cli("info", "--json")
        self.assertEqual(json.loads(out)["led"]["zones"][1]["location"], "logo")


if __name__ == "__main__":
    unittest.main()
