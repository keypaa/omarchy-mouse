"""Live DPI (SPEC §4 v0.3, criteria 6-7)."""

import contextlib
import io
import json
import unittest
from unittest import mock

from fakemouse import FakeClock, FakeMouse
from mouselib import cli, dpi, hidpp


def transport(mouse):
    return hidpp.Transport(mouse, clock=FakeClock(mouse))


class WriteGate(unittest.TestCase):
    def test_setter_needs_write_true(self):
        mouse = FakeMouse()
        with self.assertRaises(hidpp.NotAllowed):
            transport(mouse).request(0x2201, 3, b"\0\x03\x20")
        self.assertEqual(mouse.dpi_writes, [])

    def test_getter_refused_with_write_true(self):
        mouse = FakeMouse()
        with self.assertRaises(hidpp.NotAllowed):
            transport(mouse).request(0x2201, 2, b"\0", write=True)
        self.assertEqual(mouse.writes, [])

    def test_flash_and_mode_refused_in_every_form(self):
        mouse = FakeMouse()
        t = transport(mouse)
        for fn in (1, 3, 6, 7, 8, 10):
            for write in (False, True):
                with self.assertRaises(hidpp.NotAllowed):
                    t.request(0x8100, fn, b"\x02", write=write)
        self.assertEqual(mouse.writes, [])


class Decoding(unittest.TestCase):
    def test_range_with_step(self):
        self.assertEqual(dpi.decode_dpi_list(bytes.fromhex("0064e03264000000")),
                         [{"min": 100, "max": 25600, "step": 50}])

    def test_plain_list(self):
        self.assertEqual(dpi.decode_dpi_list(bytes.fromhex("0190032006400c800000")),
                         [{"value": 400}, {"value": 800}, {"value": 1600}, {"value": 3200}])

    def test_mixed(self):
        entries = dpi.decode_dpi_list(bytes.fromhex("00c8e0640320" "0640" "0000"))
        self.assertEqual(entries, [{"min": 200, "max": 800, "step": 100}, {"value": 1600}])
        self.assertTrue(dpi.fits(600, entries))
        self.assertTrue(dpi.fits(1600, entries))
        self.assertFalse(dpi.fits(650, entries))
        self.assertFalse(dpi.fits(1000, entries))

    def test_profile_from_the_recorded_g_pro(self):
        got = dpi.decode_profile(bytes.fromhex("010100900120034006800c0019ffffff"))
        self.assertEqual(got, {"default": 1, "levels": [400, 800, 1600, 3200, 6400]})

    def test_unused_levels(self):
        got = dpi.decode_profile(bytes.fromhex("0102009001ffff0000800cffff000000"))
        self.assertEqual(got["levels"], [400, None, None, 3200, None])
        self.assertIsNone(got["default"])


class Reading(unittest.TestCase):
    def test_read_dpi(self):
        data = dpi.read_dpi(transport(FakeMouse()))
        self.assertEqual((data["current"], data["default"], data["sensors"]), (1600, 800, 1))
        self.assertEqual(data["onboard"]["levels"], [400, 800, 1600, 3200, 6400])
        self.assertEqual(data["onboard"]["mode"], "onboard")

    def test_host_mode_has_no_levels(self):
        mouse = FakeMouse()
        mouse.onboard_mode = 2
        data = dpi.read_dpi(transport(mouse))
        self.assertEqual(data["onboard"]["mode"], "host")
        self.assertEqual(data["onboard"]["levels"], [])

    def test_reading_never_writes(self):
        mouse = FakeMouse()
        dpi.read_dpi(transport(mouse))
        self.assertEqual(mouse.dpi_writes, [])


class Writing(unittest.TestCase):
    def test_set_and_read_back(self):
        mouse = FakeMouse()
        self.assertEqual(dpi.set_dpi(transport(mouse), "1200"), 1200)
        self.assertEqual(mouse.dpi_writes, [1200])

    def test_invalid_values_write_nothing(self):
        for bad in ("99", "25650", "1225", "abc", "-5", "", "1e3"):
            mouse = FakeMouse()
            with self.assertRaises(dpi.InvalidValue) as cm:
                dpi.set_dpi(transport(mouse), bad)
            self.assertEqual(cm.exception.code, 6)
            self.assertEqual(mouse.dpi_writes, [], bad)

    def test_read_back_mismatch_is_an_error(self):
        mouse = FakeMouse()
        mouse.ignore_dpi_writes = True
        with self.assertRaises(hidpp.HidppError) as cm:
            dpi.set_dpi(transport(mouse), "800")
        self.assertIn("reports 1600", str(cm.exception))


class Cli(unittest.TestCase):
    def run_cli(self, *argv, mouse=None):
        mouse = mouse or FakeMouse()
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

    def test_dpi_json(self):
        code, out, _ = self.run_cli("dpi", "--json")
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out)["current"], 1600)

    def test_dpi_set(self):
        code, out, mouse = self.run_cli("dpi", "set", "3200", "--json")
        self.assertEqual((code, json.loads(out)["current"], mouse.dpi_writes), (0, 3200, [3200]))

    def test_dpi_set_invalid_exits_6(self):
        code, out, mouse = self.run_cli("dpi", "set", "1225", "--json")
        self.assertEqual(code, 6)
        self.assertEqual(json.loads(out)["error"], 6)
        self.assertEqual(mouse.dpi_writes, [])

    def test_info_includes_dpi(self):
        code, out, _ = self.run_cli("info", "--json")
        self.assertEqual(json.loads(out)["dpi"]["onboard"]["levels"][2], 1600)


if __name__ == "__main__":
    unittest.main()
