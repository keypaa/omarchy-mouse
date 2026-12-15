"""Runs tests/alerts.test.js under Node (SPEC §4 v0.5, criterion 4)."""

import os
import shutil
import subprocess
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


@unittest.skipUnless(shutil.which("node"), "node not installed")
class Alerts(unittest.TestCase):
    def test_alert_logic(self):
        r = subprocess.run(["node", os.path.join(HERE, "alerts.test.js")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
