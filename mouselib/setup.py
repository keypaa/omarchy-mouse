"""Setting the plugin up, checking it, taking it down (SPEC §4 v0.2).

Three pieces: the widget on the bar, the `mouse` link in ~/.local/bin, and
the udev rule. Only the rule needs root, which goes through bin/mouse-root.
Nothing here writes inside the plugin folder.
"""

import json
import os
import shutil
import subprocess

from . import discover

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGIN_ID = "keypaa.mouse"
RULE_SRC = os.path.join(ROOT, "udev", "70-keypaa-mouse.rules")
RULE_DST = "/etc/udev/rules.d/70-keypaa-mouse.rules"
ROOT_HELPER = os.path.join(ROOT, "bin", "mouse-root")
CLI_SRC = os.path.join(ROOT, "bin", "mouse")

CANCELLED = 5      # the password dialog was dismissed: a change of mind
PKEXEC_DISMISSED = 126


def bin_dir():
    return os.environ.get("XDG_BIN_HOME") or os.path.expanduser("~/.local/bin")


def cli_link():
    return os.path.join(bin_dir(), "mouse")


def _points_here(link):
    """A link of ours: it resolves to bin/mouse of this plugin."""
    if not os.path.islink(link):
        return False
    return os.path.realpath(link) == os.path.realpath(CLI_SRC)


def cli_state():
    link = cli_link()
    if _points_here(link):
        return "ready"
    if os.path.lexists(link):
        return "taken"     # someone else's file: never replaced
    return "missing"


def rule_state(dst=RULE_DST):
    try:
        with open(dst, "rb") as f:
            installed = f.read()
    except FileNotFoundError:
        return "missing"
    except OSError:
        return "unreadable"
    with open(RULE_SRC, "rb") as f:
        ours = f.read()
    return "ready" if installed == ours else "outdated"


def bar_state():
    if not shutil.which("omarchy-plugin-list"):
        return "unknown"
    try:
        out = subprocess.run(["omarchy-plugin-list", "--json"], capture_output=True,
                             text=True, timeout=5).stdout
        for p in json.loads(out or "[]"):
            if p.get("id") == PLUGIN_ID:
                return "ready" if p.get("enabled") else "missing"
    except (OSError, ValueError, subprocess.SubprocessError):
        return "unknown"
    return "missing"


def access_state():
    devices = discover.find_devices()
    if not devices:
        return "nomouse"
    return "ready" if os.access(devices[0]["node"], os.R_OK | os.W_OK) else "missing"


def status(check_bar=True):
    s = {
        "bar": bar_state() if check_bar else "unknown",
        "cli": cli_state(),
        "rule": rule_state(),
        "access": access_state(),
        "root": ROOT,
    }
    # The bar is set up by Omarchy (and is obviously there when the popup
    # asks); the CLI and the rule are ours to finish.
    s["ready"] = s["cli"] in ("ready", "taken") and s["rule"] == "ready" and s["access"] in ("ready", "nomouse")
    return s


def link_cli(say=print):
    state = cli_state()
    if state == "ready":
        return True
    link = cli_link()
    if state == "taken":
        say("skip  %s exists and is not ours; left in place" % link)
        return False
    os.makedirs(os.path.dirname(link), exist_ok=True)
    os.symlink(CLI_SRC, link)
    say("ok    linked %s" % link)
    return True


def unlink_cli(say=print):
    link = cli_link()
    if _points_here(link):
        os.unlink(link)
        say("ok    removed %s" % link)
    elif os.path.lexists(link):
        say("skip  %s is not ours; left in place" % link)


def has_display():
    return bool(os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY"))


def root_command(action, how):
    """argv to run bin/mouse-root, or None when only a printed line will do."""
    if how == "sudo":
        return ["sudo", ROOT_HELPER, action]
    if how == "pkexec" and shutil.which("pkexec"):
        return ["pkexec", ROOT_HELPER, action]
    return None


def sudo_line(action):
    return "sudo %s %s" % (ROOT_HELPER, action)


def run_root(action, how, say=print, run=subprocess.run):
    """0 done, CANCELLED when the dialog was dismissed, 1 failed or not run."""
    argv = root_command(action, how)
    if argv is None:
        say("todo  run in a terminal: %s" % sudo_line(action))
        return 1
    # The helper's own step lines are for debugging; show a summary instead.
    result = run(argv, capture_output=True, text=True)
    if result.returncode == 0:
        say("ok    udev rule %s" % ("installed" if action == "install" else "removed"))
        return 0
    if how == "pkexec" and result.returncode == PKEXEC_DISMISSED:
        say("skip  cancelled; nothing changed")
        return CANCELLED
    reason = (result.stderr or "").strip().splitlines()
    say("fail  bin/mouse-root %s exited %d%s" % (action, result.returncode,
                                                 (": " + reason[-1][:200]) if reason else ""))
    return 1


def pick_how(sudo=False):
    if sudo:
        return "sudo"
    return "pkexec" if has_display() else "print"
