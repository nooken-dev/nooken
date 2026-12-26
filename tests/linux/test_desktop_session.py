"""Relaunch the dedicated game after restarts without leaving the session.

Run with `python3 -m unittest tests.linux.test_desktop_session`. Only stub
programs run: no compositor, greeter or game starts.
"""

import os
from pathlib import Path
import socket
import subprocess
import tempfile
import textwrap
import unittest

SESSION = Path(__file__).resolve().parents[2] / "platform/linux/desktop/session"
KILLED = 137  # SIGKILL, as used for a forced restart.


class Relaunch(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.home = root / "home"
        tools = root / "bin"
        runtime = root / "run"
        for folder in (self.home / ".local/bin", tools, runtime):
            folder.mkdir(parents=True)
        runtime.chmod(0o700)
        self.plan = root / "plan"
        self.runs = root / "runs"
        game = self.home / ".local/bin/puffin-bay"
        # Each line of the plan is "<seconds to stay up> <exit status>".
        game.write_text(textwrap.dedent(f"""\
            #!/bin/bash
            n=$(( $(wc -l < {self.runs} 2>/dev/null || echo 0) + 1 ))
            echo "$*" >> {self.runs}
            read -r up status < <(sed -n "${{n}}p" {self.plan})
            sleep "${{up:-0}}"
            exit "${{status:-0}}"
            """))
        for name, body in {"swayidle": "exec sleep 30", "swaymsg": "exit 0"}.items():
            (tools / name).write_text(f"#!/bin/bash\n{body}\n")
            (tools / name).chmod(0o755)
        game.chmod(0o755)
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{tools}:/usr/bin:/bin",
            "XDG_RUNTIME_DIR": str(runtime),
            "PUFFIN_RESTART_WINDOW": "1",
        }

    def play(self, *plan):
        self.plan.write_text("".join(f"{up} {status}\n" for up, status in plan))
        result = subprocess.run(["bash", str(SESSION), "play"], env=self.env, capture_output=True,
                                text=True, timeout=60)
        runs = self.runs.read_text().splitlines() if self.runs.exists() else []
        return result.returncode, len(runs), result.stderr

    def test_forced_restarts_never_end_the_session(self):
        # Joe's restarts: the game is killed after real use, again and again.
        status, runs, log = self.play(*[(1.2, KILLED)] * 5, (0, 0))
        self.assertEqual((status, runs), (0, 6), log)
        self.assertNotIn("quick failure 2 of 3", log)

    def test_three_quick_failures_return_to_the_login(self):
        status, runs, log = self.play((0, 1), (0, 1), (0, 1), (0, 0))
        self.assertEqual((status, runs), (1, 3), log)
        self.assertIn("quick failure 3 of 3", log)

    def test_a_long_run_resets_the_quick_failure_count(self):
        # Without the reset, the third exit would end the session.
        status, runs, log = self.play((0, KILLED), (0, KILLED), (1.2, KILLED), (0, KILLED), (0, KILLED), (0, 0))
        self.assertEqual((status, runs), (0, 6), log)

    def test_quitting_ends_the_session(self):
        self.assertEqual(self.play((0, 0))[:2], (0, 1))

    def graphical_session(self, active=False):
        runtime = Path(self.env["XDG_RUNTIME_DIR"])
        for name in ("bus", "sway.sock"):
            with socket.socket(socket.AF_UNIX) as sock:
                sock.bind(str(runtime / name))
        self.env["SWAYSOCK"] = str(runtime / "sway.sock")
        tools = self.home.parent / "bin"
        for name, body in {
            "systemctl": f"""
                echo "$*" >> "$HOME/actions"
                if [[ $2 == is-active ]]; then exit {int(not active)}; fi
                if [[ $2 == start ]]; then
                    cp "$XDG_RUNTIME_DIR/systemd/user/landside-session.target" "$HOME/target"
                    cp "$XDG_RUNTIME_DIR/landside-portals/portals.conf" "$HOME/portals"
                fi""",
            "dbus-update-activation-environment": 'echo "$*" >> "$HOME/actions"',
            "swaymsg": 'echo "$*" >> "$HOME/actions"',
        }.items():
            (tools / name).write_text(f"#!/bin/bash\n{body}\n")
            (tools / name).chmod(0o755)
        self.assertEqual(self.play((0, 0))[:2], (0, 1))
        return (self.home / "actions").read_text()

    def test_starts_and_cleans_up_its_own_graphical_session(self):
        (self.home / ".local/bin/voxtype").touch(mode=0o755)
        actions = self.graphical_session()
        self.assertLess(actions.index("WAYLAND_DISPLAY SWAYSOCK"), actions.index("start landside-session.target"))
        self.assertIn("BindsTo=graphical-session.target", (self.home / "target").read_text())
        self.assertIn("GlobalShortcuts=landside", (self.home / "portals").read_text())
        self.assertIn("voxtype record toggle", actions)
        self.assertIn("stop landside-session.target", actions)
        runtime = Path(self.env["XDG_RUNTIME_DIR"])
        self.assertFalse((runtime / "landside-portals").exists())
        self.assertFalse(list((runtime / "systemd/user").rglob("landside*")))

    def test_leaves_an_existing_graphical_session_alone(self):
        actions = self.graphical_session(active=True)
        self.assertEqual(actions.splitlines(), ["--user is-active --quiet graphical-session.target", "exit"])


if __name__ == "__main__":
    unittest.main()
