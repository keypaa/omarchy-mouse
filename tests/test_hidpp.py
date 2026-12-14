"""Transport and readers against the emulated mouse (SPEC §4 v0.1, criteria 4-5)."""

import contextlib
import io
import json
import os
import tempfile
import unittest
from unittest import mock

from fakemouse import SERIAL, UNIT_ID, FakeClock, FakeMouse
from mouselib import cli, hidpp, info


def transport(mouse, **kw):
    return hidpp.Transport(mouse, clock=FakeClock(mouse), **kw)


class Framing(unittest.TestCase):
    def test_request_is_a_long_report_with_our_software_id(self):
        mouse = FakeMouse()
        transport(mouse).request(hidpp.ROOT, 1, b"\0\0\x5a")
        msg = mouse.writes[0]
        self.assertEqual(len(msg), 20)
        self.assertEqual(msg[0], 0x11)
        self.assertEqual(msg[2], 0)                 # Root is always index 0
        self.assertEqual(msg[3], (1 << 4) | 0x0A)   # function 1, swid 0xA
        self.assertEqual(msg[4:7], b"\0\0\x5a")

    def test_feature_index_is_looked_up_once(self):
        mouse = FakeMouse()
        t = transport(mouse)
        t.request(hidpp.DEVICE_NAME, 0)
        t.request(hidpp.DEVICE_NAME, 2)
        lookups = [w for w in mouse.writes if w[2] == 0 and w[3] >> 4 == 0]
        self.assertEqual(len(lookups), 1)
        self.assertEqual(lookups[0][4:6], b"\x00\x05")

    def test_missing_feature(self):
        mouse = FakeMouse(features=[f for f in FakeMouse().features if f[0] != 0x0005])
        with self.assertRaises(hidpp.FeatureMissing):
            transport(mouse).request(hidpp.DEVICE_NAME, 0)


class Matching(unittest.TestCase):
    def test_stray_kernel_reply_and_notification_are_skipped(self):
        mouse = FakeMouse()
        kernel_reply = bytes([0x11, 0xFF, 0x06, 0x01]) + b"\x37" * 16   # kernel swid 1
        notification = bytes([0x11, 0xFF, 0x04, 0x00]) + b"\x01" * 16   # swid 0
        short = bytes([0x10, 0xFF, 0x41, 0x04, 0x01, 0x79, 0x40])        # receiver event
        mouse.before_reply = [kernel_reply, notification, short]
        self.assertEqual(transport(mouse).request(hidpp.ROOT, 1, b"\0\0\x5a")[:3], b"\x04\x02\x5a")

    def test_error_reply(self):
        mouse = FakeMouse()
        mouse.errors[(mouse.index_of(0x0005), 2)] = 7
        with self.assertRaises(hidpp.DeviceError) as cm:
            transport(mouse).request(hidpp.DEVICE_NAME, 2)
        self.assertEqual(cm.exception.error, 7)
        self.assertIn("invalid function", str(cm.exception))

    def test_silence_is_not_answering(self):
        mouse = FakeMouse()
        mouse.silent = True
        with self.assertRaises(hidpp.NotAnswering) as cm:
            transport(mouse).request(hidpp.ROOT, 1)
        self.assertEqual(cm.exception.code, 4)

    def test_receiver_error_is_not_answering(self):
        mouse = FakeMouse()
        mouse.offline = True
        with self.assertRaises(hidpp.NotAnswering):
            transport(mouse).request(hidpp.ROOT, 1)


class ReadOnly(unittest.TestCase):
    def test_every_function_outside_the_allow_list_is_refused_before_writing(self):
        mouse = FakeMouse()
        t = transport(mouse)
        refused = 0
        for fid in [f for f, _, _ in mouse.features] + [0x1234]:
            for function in range(16):
                if (fid, function) in hidpp.ALLOWED:
                    continue
                with self.assertRaises(hidpp.NotAllowed):
                    t.request(fid, function, b"\x01\x02")
                refused += 1
        self.assertEqual(mouse.writes, [])
        self.assertGreater(refused, 200)

    def test_allow_list_holds_only_getters(self):
        self.assertEqual(len(hidpp.ALLOWED), 21)
        self.assertNotIn((0x2201, 3), hidpp.ALLOWED)  # setSensorDpi: a setter
        self.assertNotIn((0x8060, 2), hidpp.ALLOWED)  # setReportRate

    def test_one_setter_and_nothing_near_flash_or_mode(self):
        self.assertEqual(hidpp.SETTERS, frozenset({(0x2201, 3), (0x8070, 3)}))
        for fn in (1, 3, 6, 7, 8, 10):   # mode, profile, memory writes, dpi index
            self.assertNotIn((0x8100, fn), hidpp.ALLOWED | hidpp.SETTERS)


class Readers(unittest.TestCase):
    def test_read_info(self):
        data = info.read_info(transport(FakeMouse()))
        self.assertEqual(data["protocol"], "4.2")
        self.assertEqual(data["name"], "G Pro Wireless Gaming Mouse")
        self.assertEqual(data["type"], "mouse")
        self.assertEqual(data["modelId"], "4079C0880000")
        self.assertEqual(data["firmware"][0], {"type": "main", "name": "U1", "version": "51.02", "build": "0016"})
        self.assertEqual(data["firmware"][1]["type"], "bootloader")
        ids = [f["id"] for f in data["features"]]
        self.assertEqual(ids[:4], ["0x0000", "0x0001", "0x0003", "0x0005"])
        self.assertIn("0x2201", ids)
        dpi = data["features"][ids.index("0x2201")]
        self.assertEqual((dpi["name"], dpi["version"]), ("Adjustable DPI", 1))
        hidden = data["features"][ids.index("0x1802")]
        self.assertEqual(hidden["name"], "0x1802")
        self.assertEqual(hidden["flags"], ["hidden", "engineering"])

    def test_long_name_is_read_in_chunks(self):
        name = b"A very long mouse name over sixteen"
        self.assertEqual(info.read_info(transport(FakeMouse(name=name)))["name"], name.decode())

    def test_control_characters_in_name_are_replaced(self):
        data = info.read_info(transport(FakeMouse(name=b"G\x07Pro\x1b[31m")))
        self.assertEqual(data["name"], "G?Pro?[31m")


class Serial(unittest.TestCase):
    def blob(self, data):
        return json.dumps(data)

    def test_no_serial_by_default(self):
        mouse = FakeMouse()
        data = info.read_info(transport(mouse))
        text = self.blob(data)
        self.assertNotIn(SERIAL.decode(), text)
        self.assertNotIn(UNIT_ID.hex().upper(), text)
        self.assertNotIn("serial", data)
        devinfo = mouse.index_of(0x0003)
        self.assertFalse([w for w in mouse.writes if w[2] == devinfo and w[3] >> 4 == 2])

    def test_serial_when_asked(self):
        data = info.read_info(transport(FakeMouse()), with_serial=True)
        self.assertEqual(data["serial"], SERIAL.decode())
        self.assertEqual(data["unitId"], UNIT_ID.hex().upper())

    def test_recording_zeroes_identifiers(self):
        mouse = FakeMouse()
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "rec.json")
            rec = cli._recorder(path, with_serial=False)
            info.read_info(transport(mouse, recorder=rec), with_serial=True)
            text = self.blob(rec.pairs)
        self.assertNotIn(SERIAL.hex(), text)
        self.assertNotIn(UNIT_ID.hex(), text)
        self.assertGreater(len(rec.pairs), 10)


class Cli(unittest.TestCase):
    def run_cli(self, *argv, devices=(), hidraw=None):
        out = io.StringIO()
        with mock.patch.object(cli.discover, "find_devices", return_value=list(devices)), \
             mock.patch.object(cli.hidpp, "Hidraw", hidraw or mock.DEFAULT), \
             contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = cli.main(list(argv))
        return code, out.getvalue()

    DEVICE = {"node": "/dev/hidraw3", "productId": "4079", "hidName": "Logitech G Pro", "online": True}

    def test_no_mouse_exits_2(self):
        code, out = self.run_cli("info", "--json")
        self.assertEqual(code, 2)
        self.assertEqual(json.loads(out)["error"], 2)

    def test_no_access_exits_3(self):
        def denied(path):
            raise hidpp.NoAccess("no permission on %s: run `mouse setup`" % path)
        code, out = self.run_cli("info", "--json", devices=[self.DEVICE], hidraw=denied)
        self.assertEqual(code, 3)
        self.assertIn("mouse setup", json.loads(out)["message"])

    def test_info_json(self):
        mouse = FakeMouse()
        mouse.close = lambda: None
        real = hidpp.Transport.__init__

        def init(self, device, **kw):
            real(self, device, clock=FakeClock(device), **kw)

        with mock.patch.object(hidpp.Transport, "__init__", init):
            code, out = self.run_cli("info", "--json", devices=[self.DEVICE], hidraw=lambda p: mouse)
        self.assertEqual(code, 0)
        data = json.loads(out)
        self.assertEqual(data["node"], "/dev/hidraw3")
        self.assertEqual(data["name"], "G Pro Wireless Gaming Mouse")
        self.assertNotIn("serial", data)


if __name__ == "__main__":
    unittest.main()
