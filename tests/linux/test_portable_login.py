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


class PortableLogin(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.home = root / "tester"
        self.session_dir = root / "usr/local/libexec/puffin-bay-portable"
        self.entry = root / "usr/share/wayland-sessions/puffin-bay-portable.desktop"
        self.entry.parent.mkdir(parents=True)
        self.gnome = self.entry.with_name("gnome.desktop")
        self.gnome.write_text("[Desktop Entry]\nName=GNOME\nExec=/usr/bin/gnome-session\n")
        self.original = self.entry.with_name("puffin-bay.desktop")
        self.original.write_text("[Desktop Entry]\nName=Puffin Bay\nExec=/usr/local/bin/puffin-bay\n")
        self.player = self.home / ".custom share/puffin-bay-portable-login/Puffin-Bay.run"
        self.player.parent.mkdir(parents=True)
        self.player.touch(mode=0o755)
        self.pointer = self.home / ".local/share/puffin-bay-portable-login/login-player"
        self.calls = []
        self.enterContext(patch.multiple(login, SESSION_DIR=self.session_dir, ENTRY=self.entry))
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
        self.assertEqual(entry["Desktop Entry"]["Name"], "Puffin Bay (Portable)")
        self.assertEqual(entry["Desktop Entry"]["Exec"], "/usr/local/libexec/puffin-bay-portable/session")
        self.assertEqual(self.pointer.resolve(strict=True), self.player)
        self.assertTrue(os.access(self.session_dir / "session", os.X_OK))
        self.assertEqual(self.original.read_bytes(), original)
        self.assertEqual(self.gnome.read_bytes(), gnome)

        self.calls.clear()
        login.register(self.home, self.player)
        self.assertEqual(self.calls, [])

        login.remove()
        self.assertEqual(self.calls, [("remove", False)])
        self.assertFalse(self.entry.exists())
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
        self.assertTrue(self.player.is_file())


if __name__ == "__main__":
    unittest.main()
