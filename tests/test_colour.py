"""Runs tests/colour.test.js under Node (SPEC §4 v0.7, criterion 2)."""

import os
import shutil
import subprocess
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


# MOUSE_REQUIRE_NODE=1 (set in CI): fail rather than skip without Node.
@unittest.skipUnless(shutil.which("node") or os.environ.get("MOUSE_REQUIRE_NODE") == "1", "node not installed")
class Colour(unittest.TestCase):
    def test_colour_logic(self):
        r = subprocess.run(["node", os.path.join(HERE, "colour.test.js")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
