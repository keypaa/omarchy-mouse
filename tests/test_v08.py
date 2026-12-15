"""Runs tests/battery.test.js under Node (SPEC §4 v0.8, criterion 2)."""

import os
import shutil
import subprocess
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


@unittest.skipUnless(shutil.which("node"), "node not installed")
class V08(unittest.TestCase):
    def test_estimate_and_follow(self):
        r = subprocess.run(["node", os.path.join(HERE, "battery.test.js")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
