"""Setup, the root helper and SKILL.md (SPEC §4 v0.2, criteria 6-8)."""

import os
import pathlib
import re
import subprocess
import tempfile
import unittest
from unittest import mock

import fakemouse  # noqa: F401  (puts the repo on sys.path)
from mouselib import cli, setup

ROOT = pathlib.Path(__file__).resolve().parent.parent


class TempHome(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.bin = os.path.join(self.tmp.name, "bin")
        patcher = mock.patch.dict(os.environ, {"XDG_BIN_HOME": self.bin})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(self.tmp.cleanup)
        self.said = []


class CliLink(TempHome):
    def test_link_is_made_once(self):
        self.assertEqual(setup.cli_state(), "missing")
        self.assertTrue(setup.link_cli(self.said.append))
        self.assertEqual(setup.cli_state(), "ready")
        self.assertTrue(setup.link_cli(self.said.append))
        self.assertEqual(len(self.said), 1)

    def test_someone_elses_file_is_never_replaced(self):
        os.makedirs(self.bin)
        theirs = os.path.join(self.bin, "mouse")
        pathlib.Path(theirs).write_text("#!/bin/sh\necho theirs\n")
        self.assertEqual(setup.cli_state(), "taken")
        self.assertFalse(setup.link_cli(self.said.append))
        setup.unlink_cli(self.said.append)
        self.assertEqual(pathlib.Path(theirs).read_text(), "#!/bin/sh\necho theirs\n")

    def test_unlink_removes_only_ours(self):
        setup.link_cli(self.said.append)
        setup.unlink_cli(self.said.append)
        self.assertFalse(os.path.lexists(setup.cli_link()))


class Rule(unittest.TestCase):
    def test_states(self):
        with tempfile.TemporaryDirectory() as tmp:
            dst = os.path.join(tmp, "rule")
            self.assertEqual(setup.rule_state(dst), "missing")
            pathlib.Path(dst).write_bytes(pathlib.Path(setup.RULE_SRC).read_bytes())
            self.assertEqual(setup.rule_state(dst), "ready")
            pathlib.Path(dst).write_text('SUBSYSTEM=="hidraw", MODE="0666"\n')
            self.assertEqual(setup.rule_state(dst), "outdated")

    def test_embedded_rule_is_byte_identical(self):
        out = subprocess.run([setup.ROOT_HELPER, "--print-rule"], capture_output=True, check=True).stdout
        self.assertEqual(out, pathlib.Path(setup.RULE_SRC).read_bytes())

    @unittest.skipIf(os.geteuid() == 0, "running as root")
    def test_root_helper_refuses_without_root(self):
        for action in ("install", "uninstall"):
            r = subprocess.run([setup.ROOT_HELPER, action], capture_output=True, text=True)
            self.assertEqual(r.returncode, 1)
            self.assertIn("must run as root", r.stderr)

    def test_root_helper_takes_nothing_else(self):
        for argv in ([], ["install", "/tmp/x"], ["rm"]):
            r = subprocess.run([setup.ROOT_HELPER] + argv, capture_output=True)
            self.assertEqual(r.returncode, 2)


class RunRoot(unittest.TestCase):
    def run_with(self, code, how="pkexec"):
        said = []
        fake = mock.Mock(return_value=subprocess.CompletedProcess([], code))
        with mock.patch.object(setup.shutil, "which", return_value="/usr/bin/pkexec"):
            result = setup.run_root("install", how, said.append, run=fake)
        return result, said, fake

    def test_ok(self):
        result, _, fake = self.run_with(0)
        self.assertEqual(result, 0)
        self.assertEqual(fake.call_args[0][0], ["pkexec", setup.ROOT_HELPER, "install"])

    def test_dismissed_dialog_is_cancelled_quietly(self):
        result, said, _ = self.run_with(126)
        self.assertEqual(result, setup.CANCELLED)
        self.assertIn("nothing changed", said[0])

    def test_failure_shows_the_helpers_reason(self):
        said = []
        fake = mock.Mock(return_value=subprocess.CompletedProcess([], 1, "step rule\n", "mouse-root: not ours\n"))
        with mock.patch.object(setup.shutil, "which", return_value="/usr/bin/pkexec"):
            self.assertEqual(setup.run_root("uninstall", "pkexec", said.append, run=fake), 1)
        self.assertIn("not ours", said[0])
        self.assertTrue(fake.call_args.kwargs["capture_output"])

    def test_no_display_prints_the_sudo_line(self):
        said = []
        run = mock.Mock()
        self.assertEqual(setup.run_root("install", "print", said.append, run=run), 1)
        run.assert_not_called()
        self.assertIn("sudo %s install" % setup.ROOT_HELPER, said[0])

    def test_sudo(self):
        self.assertEqual(setup.root_command("install", "sudo"), ["sudo", setup.ROOT_HELPER, "install"])


class Revoke(unittest.TestCase):
    def test_uninstall_clears_acls_before_reapplying(self):
        text = pathlib.Path(setup.ROOT_HELPER).read_text()
        body = text[text.index("rm -f \"$RULE\""):]
        self.assertLess(body.index("revoke"), body.index("reapply"))


class Skill(unittest.TestCase):
    text = (ROOT / "SKILL.md").read_text()

    def test_frontmatter(self):
        m = re.match(r"^---\n(.*?)\n---\n", self.text, re.S)
        self.assertIsNotNone(m)
        fields = dict(line.split(": ", 1) for line in m.group(1).splitlines())
        self.assertEqual(fields["name"], "mouse")
        self.assertIn("Use when", fields["description"])

    def test_every_command_is_documented(self):
        commands = cli.build_parser()._subparsers._group_actions[0].choices
        for name in commands:
            self.assertIn("`mouse %s`" % name, self.text)

    def test_every_exit_code_is_documented(self):
        for code in cli.EXIT_CODES:
            self.assertRegex(self.text, r"\n\| %d \|" % code)
        rows = re.findall(r"\n\| (\d+) \|", self.text)
        self.assertEqual(sorted(int(r) for r in rows), sorted(cli.EXIT_CODES))

    def test_help_points_to_it(self):
        self.assertIn("SKILL.md", cli.build_parser().epilog)


if __name__ == "__main__":
    unittest.main()
