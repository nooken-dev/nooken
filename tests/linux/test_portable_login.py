"""Exercise the portable sign-in entry with a disposable system and home."""

import configparser
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


FILE = Path(__file__).resolve().parents[2] / "platform/linux/portable/login_setup.py"
SPEC = importlib.util.spec_from_file_location("login_setup", FILE)
login = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(login)
AUTHORIZE = login.authorize


class PortableLogin(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.home = root / "tester"
        self.session_dir = root / "usr/local/libexec/puffin-bay-portable"
        self.entry = root / "usr/share/wayland-sessions/puffin-bay-portable.desktop"
        self.x11_entry = root / "usr/share/xsessions/puffin-bay-portable-x11.desktop"
        self.entry.parent.mkdir(parents=True)
        self.gnome = self.entry.with_name("gnome.desktop")
        self.gnome.write_text("[Desktop Entry]\nName=GNOME\nExec=/usr/bin/gnome-session\n")
        self.original = self.entry.with_name("puffin-bay.desktop")
        self.original.write_text("[Desktop Entry]\nName=Landside\nExec=/usr/local/bin/puffin-bay\n")
        self.player = self.home / ".custom share/puffin-bay-portable-login/Puffin-Bay.run"
        self.player.parent.mkdir(parents=True)
        self.player.touch(mode=0o755)
        self.pointer = self.home / ".local/share/puffin-bay-portable-login/login-player"
        self.calls = []
        self.enterContext(patch.multiple(login, SESSION_DIR=self.session_dir, ENTRY=self.entry, X11_ENTRY=self.x11_entry))
        self.distribution = self.enterContext(patch.object(login, "distribution", return_value="fedora"))
        self.packages = self.enterContext(patch.object(login, "missing_packages", return_value=[]))

        def authorize(action, assets, graphical):
            self.calls.append((action, graphical))
            login.apply_system(action, assets, graphical)

        self.approval = self.enterContext(patch.object(login, "authorize", side_effect=authorize))

    def test_registration_adds_its_own_session_and_can_repeat(self):
        original = self.original.read_bytes()
        gnome = self.gnome.read_bytes()
        login.register(self.home, self.player, graphical=True)
        self.assertEqual(self.calls, [("add", True)])
        entry = configparser.ConfigParser(interpolation=None)
        entry.read(self.entry)
        self.assertEqual(entry["Desktop Entry"]["Name"], "Landside (Portable)")
        self.assertEqual(entry["Desktop Entry"]["Exec"], "/usr/local/libexec/puffin-bay-portable/session")
        self.assertEqual(self.pointer.resolve(strict=True), self.player)
        self.assertTrue(os.access(self.session_dir / "session", os.X_OK))
        for name in ("graphical-session", "shortcuts.py"):
            self.assertEqual((self.session_dir / name).read_bytes(), (FILE.parents[1] / "desktop" / name).read_bytes())
        self.assertEqual(self.original.read_bytes(), original)
        self.assertEqual(self.gnome.read_bytes(), gnome)

        self.calls.clear()
        login.register(self.home, self.player)
        self.assertEqual(self.calls, [])

        login.remove()
        self.assertEqual(self.calls, [("remove", False)])
        self.assertFalse(self.entry.exists())
        self.assertFalse((self.session_dir / "shortcuts.py").exists())
        self.assertTrue(self.player.is_file())
        self.assertEqual(self.original.read_bytes(), original)
        self.assertEqual(self.gnome.read_bytes(), gnome)

    def test_registration_rejects_a_taken_session_name_before_approval(self):
        self.entry.symlink_to(self.original)
        with self.assertRaisesRegex(ValueError, "existing path"):
            login.register(self.home, self.player)
        self.assertEqual(self.calls, [])
        self.assertFalse(self.pointer.exists())

    def test_installs_only_missing_sway_packages(self):
        self.packages.return_value = ["swayidle", "swaylock"]
        with patch.object(login.subprocess, "run") as run:
            login.register(self.home, self.player, graphical=True)
        run.assert_called_once_with(
            ["/usr/bin/dnf", "--repo=fedora,updates", "install", "--assumeyes", "swayidle", "swaylock"],
            check=True,
        )

    def test_declining_approval_leaves_the_account_player_available(self):
        self.approval.side_effect = subprocess.CalledProcessError(126, "/usr/bin/pkexec")
        with self.assertRaises(subprocess.CalledProcessError):
            login.register(self.home, self.player, graphical=True)
        self.assertFalse(self.entry.exists())
        self.assertFalse(self.pointer.is_symlink())

    def test_upgrade_replaces_only_a_known_session(self):
        self.session_dir.mkdir(parents=True)
        old = self.session_dir / "session"
        old.write_text("local change")
        with self.assertRaisesRegex(ValueError, "existing file"):
            login.register(self.home, self.player)
        self.assertEqual(self.calls, [])
        with patch.dict(login.PREVIOUS, {"session": {login.hashlib.sha256(old.read_bytes()).hexdigest()}}):
            login.register(self.home, self.player)
        self.assertIn("landside_session_start", old.read_text())
        self.assertEqual(self.calls, [("add", False)])
        self.assertTrue(self.player.is_file())

    def test_cachyos_x11_adds_a_distinct_fallback_and_removes_both_entries(self):
        self.distribution.return_value = "cachyos"
        self.x11_entry.parent.mkdir()
        original_x11 = self.x11_entry.with_name("plasma.desktop")
        original_x11.write_text("[Desktop Entry]\nName=Plasma\nExec=/usr/bin/startplasma-x11\n")
        with patch.dict(os.environ, XDG_SESSION_TYPE="x11"):
            login.register(self.home, self.player, graphical=True)
        self.assertTrue(self.entry.is_file())
        self.assertIn("Name=Landside (Portable, X11)\n", self.x11_entry.read_text())
        self.assertIn("Exec=/usr/local/libexec/puffin-bay-portable/x11-session\n", self.x11_entry.read_text())
        self.assertTrue(os.access(self.session_dir / "x11-session", os.X_OK))
        with patch.dict(os.environ, XDG_SESSION_TYPE="wayland"):
            login.remove()
        self.assertFalse(self.entry.exists())
        self.assertFalse(self.x11_entry.exists())
        self.assertTrue(original_x11.is_file())

    def test_cachyos_uses_the_local_pacman_catalog(self):
        self.distribution.return_value = "cachyos"
        self.packages.return_value = ["sway", "swayidle", "swaylock"]
        with patch.object(login.subprocess, "run") as run:
            login.register(self.home, self.player, graphical=True)
        run.assert_called_once_with(
            ["/usr/bin/pacman", "-S", "--needed", "--noconfirm", "sway", "swayidle", "swaylock"], check=True,
        )

    def test_cachyos_uses_a_terminal_when_the_graphical_agent_is_missing(self):
        self.distribution.return_value = "cachyos"
        with (
            patch.object(login, "TERMINALS", (("/usr/bin/kitty", "--title=Landside sign-in setup"),)),
            patch.object(login.os, "access", return_value=True),
            patch.object(login.subprocess, "run", side_effect=[subprocess.CalledProcessError(127, "pkexec"), None]) as run,
        ):
            AUTHORIZE("add", {}, True)
        self.assertEqual(run.call_args_list[0].args[0][:2], ["/usr/bin/pkexec", "--disable-internal-agent"])
        self.assertEqual(run.call_args_list[1].args[0][:4],
                         ["/usr/bin/kitty", "--title=Landside sign-in setup", "/usr/bin/sudo", "--"])

    def test_cachyos_canceled_approval_does_not_prompt_again(self):
        self.distribution.return_value = "cachyos"
        declined = subprocess.CalledProcessError(126, "pkexec")
        with patch.object(login.subprocess, "run", side_effect=declined) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                AUTHORIZE("add", {}, True)
        self.assertEqual(run.call_count, 1)


if __name__ == "__main__":
    unittest.main()
