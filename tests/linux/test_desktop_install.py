"""Exercise the boot selection and rollback without changing the host."""

import importlib.util
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import tomllib
from types import SimpleNamespace
import unittest
from unittest.mock import patch

FILE = Path(__file__).resolve().parents[2] / "platform/linux/desktop/configure.py"
SPEC = importlib.util.spec_from_file_location("nooken_desktop", FILE)
desktop = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(desktop)


class BootSetup(unittest.TestCase):
    def setUp(self):
        folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.config = folder / "nooken/desktop"
        self.system = folder / "systemd/system"
        self.pam = folder / "pam.d"
        self.pam.mkdir()
        self.state = self.config / "previous-boot.json"
        self.entry = folder / "wayland-sessions" / "nooken.desktop"
        self.enterContext(patch.object(desktop, "ENTRY", self.entry))
        self.current = "graphical.target"
        self.calls = []
        self.enterContext(patch.multiple(desktop, CONFIG=self.config, SYSTEMD=self.system, PAM=self.pam, STATE=self.state))
        self.enterContext(patch.object(desktop, "systemctl", side_effect=self.systemctl))
        self.enterContext(patch.object(desktop.pwd, "getpwnam", return_value=SimpleNamespace(pw_uid=1000)))
        self.enterContext(patch.object(desktop.os, "access", return_value=True))
        self.enterContext(patch.object(desktop.subprocess, "check_output", return_value="visitor P 2026-12-21 0 99999 7 -1\n"))
        self.enterContext(patch.object(desktop, "lock_policy_ok", side_effect=lambda file: file.is_file()))

    def systemctl(self, action, target=None):
        self.calls.append((action, target))
        if action == "get-default":
            return self.current
        if action == "set-default":
            self.current = target

    def test_boot_art_rebuild_and_rollback(self):
        etc = self.pam.parent
        (etc / "os-release").write_text('ID=omarchy\nVERSION_ID="4.6.0"\n')
        art = etc / "nooken/boot-art"
        overlay = etc / "mkinitcpio.conf.d/99-nooken-boot-art.conf"
        png = art / "nooken-lock-banner.png"
        self.enterContext(patch.multiple(desktop, ETC=etc, BOOT_ART=art, BOOT_ART_CONFIG=overlay))
        self.enterContext(patch.object(desktop.subprocess, "check_output", return_value="base\nomarchy-splash\nencrypt\n"))
        self.config.mkdir(parents=True)
        self.state.write_text('{"target":"graphical.target","user":"visitor"}')
        installed_session = self.config / "session"
        installed_session.write_text("old session\n")
        installed_session.chmod(0o755)
        snapshots = []

        def rebuild(*args, **kwargs):
            snapshots.append((overlay.is_file(), png.is_file(), (art / "answer").is_file()))
            if len(snapshots) == 1:
                raise subprocess.CalledProcessError(1, args[0])

        with patch.object(desktop.subprocess, "run", side_effect=rebuild):
            with self.assertRaises(subprocess.CalledProcessError):
                desktop.set_boot_art(True, disk_sign_in=True)
            self.assertFalse(overlay.exists())
            self.assertFalse(png.exists())
            self.assertEqual(installed_session.read_text(), "old session\n")
            self.assertEqual(stat.S_IMODE(installed_session.stat().st_mode), 0o755)
            desktop.set_boot_art(True, disk_sign_in=True)
            self.assertEqual(installed_session.read_bytes(), (desktop.SOURCE / "session").read_bytes())
            desktop.set_boot_art(True)
            source = desktop.SOURCE.parent / "lock/art/nooken-lock-banner.png"
            self.assertEqual(png.read_bytes(), source.read_bytes())
            desktop.set_boot_art(False)
            desktop.set_boot_art(False)
        self.assertFalse(png.exists())
        self.assertEqual(snapshots, [
            (True, True, True), (False, False, False), (True, True, True), (True, True, False), (False, True, False),
        ])

    def test_login_picker_is_reversible_without_changing_boot(self):
        self.entry.parent.mkdir()
        original = self.entry.with_name("gnome.desktop")
        original.write_text("original")
        for _ in range(2):
            desktop.register_login("visitor", "fedora", False)
        self.assertIn("Exec=/etc/nooken/desktop/session", self.entry.read_text())
        self.assertTrue((self.config / "session").is_file())
        self.assertNotIn("greetd", (self.pam / "nooken-lock").read_text())
        self.assertEqual(stat.S_IMODE(self.entry.stat().st_mode), 0o644)
        desktop.remove_login()
        desktop.remove_login()
        self.assertFalse(self.entry.exists())
        self.assertEqual(original.read_text(), "original")
        self.assertFalse(self.state.exists())
        self.assertTrue(all(action == "get-default" for action, _ in self.calls))

    def test_never_replaces_or_deletes_a_foreign_login_entry(self):
        self.entry.parent.mkdir()
        for link in (False, True):
            if link:
                self.entry.symlink_to("other.desktop")
            else:
                self.entry.write_text("custom")
            with self.assertRaisesRegex(ValueError, "existing session"):
                desktop.register_login("visitor", "ubuntu", False)
            with self.assertRaisesRegex(ValueError, "existing session"):
                desktop.remove_login()
            self.entry.unlink()
        self.assertFalse(self.config.exists())

    def test_failed_session_check_does_not_publish_a_login_choice(self):
        with patch.object(desktop.os, "access", return_value=False):
            with self.assertRaisesRegex(ValueError, "Sway"):
                desktop.register_login("visitor", "arch", False)
        with patch.object(desktop.subprocess, "check_output", return_value="visitor L"):
            with self.assertRaisesRegex(ValueError, "account password"):
                desktop.register_login("visitor", "ubuntu", False)
        self.assertFalse(self.entry.exists())
        self.assertEqual(self.current, "graphical.target")

    def test_fedora_greeter_and_login_mode_during_dedicated_boot(self):
        desktop.configure("visitor", "fedora", False)
        config = tomllib.loads((self.config / "greetd.toml").read_text())
        self.assertEqual(config["default_session"]["user"], "greetd")
        self.assertIn("/usr/bin/agreety", config["default_session"]["command"])
        with self.assertRaisesRegex(ValueError, "Restore"):
            desktop.register_login("visitor", "fedora", False)
        self.assertFalse(self.entry.exists())
        self.assertEqual(self.current, desktop.TARGET)
        desktop.restore()
        self.assertEqual(self.current, "graphical.target")

    def test_ubuntu_install_then_restore_the_previous_boot(self):
        original = self.system / "display-manager.service"
        original.parent.mkdir(parents=True)
        original.symlink_to("/usr/lib/systemd/system/gdm3.service")
        desktop.configure("visitor", "ubuntu", False)
        config = tomllib.loads((self.config / "greetd.toml").read_text())
        self.assertEqual(config["terminal"]["vt"], 7)
        self.assertEqual(config["default_session"]["user"], "_greetd")
        self.assertIn("/usr/sbin/agreety", config["default_session"]["command"])
        self.assertEqual(config["initial_session"], {"user": "visitor", "command": f"{self.config}/session boot"})
        self.assertIn("@include common-auth", (self.pam / "nooken-lock").read_text())
        self.assertEqual(self.current, desktop.TARGET)
        self.assertEqual(stat.S_IMODE(self.state.stat().st_mode), 0o600)

        desktop.restore()
        self.assertEqual(self.current, "graphical.target")
        self.assertEqual(os.readlink(original), "/usr/lib/systemd/system/gdm3.service")
        self.assertFalse((self.system / desktop.TARGET).exists())
        self.assertTrue((self.config / "session").is_file())
        self.assertFalse(self.state.exists())
        self.assertTrue(all(call[0] in {"get-default", "set-default", "daemon-reload"} for call in self.calls))

    def test_player_can_reach_the_session_under_a_strict_umask(self):
        previous = os.umask(0o077)
        try:
            desktop.configure("visitor", "omarchy", True)
        finally:
            os.umask(previous)
        for folder in (self.config.parent, self.config):
            self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o755, folder)
        self.assertEqual(stat.S_IMODE((self.config / "session").stat().st_mode), 0o755)
        self.assertEqual(stat.S_IMODE(self.state.stat().st_mode), 0o600)

    def test_arch_and_omarchy_keep_the_original_target_across_retries(self):
        self.current = "multi-user.target"
        desktop.configure("visitor", "arch", False)
        config = tomllib.loads((self.config / "greetd.toml").read_text())
        self.assertEqual(config["terminal"]["vt"], 1)
        self.assertEqual(config["default_session"]["user"], "greeter")
        self.assertIn("auth include system-auth", (self.pam / "nooken-lock").read_text())

        with patch.object(desktop.shutil, "which", return_value="/usr/bin/omarchy-system-wait-drm"):
            desktop.configure("visitor", "omarchy", True)
        self.assertTrue((self.config / "unsupported-gpu").exists())
        self.assertIn("ExecStartPre=-/usr/bin/omarchy-system-wait-drm", (self.system / desktop.SERVICE).read_text())
        with self.assertRaisesRegex(ValueError, "another account"):
            desktop.configure("someone_else", "arch", False)
        desktop.restore()
        self.assertEqual(self.current, "multi-user.target")

    def test_restore_honors_a_newly_selected_boot_target(self):
        desktop.configure("visitor", "arch", False)
        self.current = "rescue.target"
        desktop.restore()
        self.assertEqual(self.current, "rescue.target")
        self.assertFalse(self.state.exists())

    def test_ubuntu_package_does_not_add_a_display_manager_to_regular_boot(self):
        alias = self.system / "display-manager.service"
        alias.parent.mkdir(parents=True)

        def install_package(command, check):
            self.assertEqual(command[-1], "greetd")
            self.assertTrue(check)
            alias.symlink_to("/usr/lib/systemd/system/greetd.service")

        with patch.object(desktop.os, "access", return_value=False), \
                patch.object(desktop.subprocess, "run", side_effect=install_package):
            desktop.provision_ubuntu_greetd("/usr/sbin/greetd")
        self.assertFalse(alias.is_symlink())

    def test_locked_account_leaves_the_old_boot_selected(self):
        with patch.object(desktop.subprocess, "check_output", return_value="visitor L"):
            with self.assertRaisesRegex(ValueError, "account password"):
                desktop.configure("visitor", "arch", False)
        self.assertEqual(self.current, "graphical.target")
        self.assertFalse(self.state.exists())

    def test_broken_lock_policy_leaves_the_old_boot_selected(self):
        with patch.object(desktop, "lock_policy_ok", return_value=False):
            with self.assertRaisesRegex(ValueError, "ownership"):
                desktop.configure("visitor", "arch", False)
        self.assertEqual(self.current, "graphical.target")
        self.assertFalse((self.system / desktop.TARGET).exists())


class ManagedInstallPackages(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        source = self.home / "source"
        (source / "game").mkdir(parents=True)
        (source / "game/project.godot").touch()
        (source / ".revision").touch()
        self.installer = source / "platform/linux/install.sh"
        self.installer.parent.mkdir(parents=True)
        original = FILE.parents[1] / "install.sh"
        self.os_release = self.home / "os-release"
        self.installer.write_text(original.read_text().replace("/etc/os-release", str(self.os_release)))

        commands = self.home / "bin"
        commands.mkdir()
        sudo = commands / "sudo"
        sudo.write_text(
            '#!/bin/bash\n'
            'if [[ "$*" == "apt-get update" ]]; then exit 0; fi\n'
            'printf "%s\\n" "$@" > "$HOME/package-arguments"\n'
            'exit 91\n'
        )
        sudo.chmod(0o755)
        self.env = {**os.environ, "HOME": str(self.home), "PATH": f"{commands}:/usr/bin:/bin"}

    def install(self, distro, version):
        self.os_release.write_text(f"ID={distro}\nVERSION_ID={version}\n")
        return subprocess.run(
            ["bash", self.installer, "--mode", "alongside"], env=self.env,
            capture_output=True, text=True, timeout=10,
        )

    def test_pop_and_cachyos_use_their_base_distribution_packages(self):
        for distro, version, manager, dependency in (
            ("pop", "26.04", "apt-get", "libffi-dev"),
            ("cachyos", "", "pacman", "base-devel"),
        ):
            with self.subTest(distro=distro):
                result = self.install(distro, version)
                self.assertEqual(result.returncode, 91, result.stderr)
                args = (self.home / "package-arguments").read_text().splitlines()
                self.assertEqual(args[0], manager)
                self.assertIn(dependency, args)

    def test_old_pop_stops_before_requesting_packages(self):
        result = self.install("pop", "22.04")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("24.04 or newer", result.stderr)
        self.assertFalse((self.home / "package-arguments").exists())


if __name__ == "__main__":
    unittest.main()
