"""Check the packaged Wayland engine and the launcher's capability negotiation."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


HELPER = Path(__file__).resolve().parents[2] / "scripts/launch/wayland-engine.sh"
FEATURES = ("cursor-fd-fixed", "wayland-displays", "wayland-companions", "wayland-focus", "wayland-retarget", "wayland-wakeup")


class WaylandEngine(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.cached = self.root / "private version" / "godot"
        self.packaged = self.root / "release" / "engine" / "godot"
        self.cached.parent.mkdir()
        self.cached.write_text("#!/bin/sh\nexit 0\n")
        self.cached.chmod(0o755)
        for feature in FEATURES:
            self.marker(self.cached, feature).touch()

    @staticmethod
    def marker(executable, feature):
        return executable.with_name(executable.name + "." + feature)

    def shell(self, script, **variables):
        return subprocess.run(
            ["bash", "-euc", 'source "$1"\n' + script, "test", HELPER, self.cached, self.packaged],
            env={"PATH": os.defpath, **variables}, text=True, capture_output=True, check=True,
        ).stdout.rstrip()

    def package(self):
        self.shell('landside_package_engine "$2" "$3"')

    def choose(self, **variables):
        return self.shell('landside_choose_engine "$2" "$3"', **variables)

    def features(self, engine):
        # A parent process may still have the flags of a previous launch.
        return self.shell("""
            export PUFFIN_CURSOR_FD_FIXED=1 PUFFIN_WAYLAND_DISPLAYS=1 PUFFIN_WAYLAND_RETARGET=1
            landside_export_engine_features "$GODOT"
            echo "${PUFFIN_CURSOR_FD_FIXED-0}${PUFFIN_WAYLAND_DISPLAYS-0}${PUFFIN_WAYLAND_RETARGET-0}"
        """, GODOT=engine)

    def test_release_includes_verified_markers_and_installed_symlinks_find_them(self):
        self.package()
        self.assertTrue(os.access(self.packaged, os.X_OK))
        for feature in FEATURES:
            self.assertTrue(self.marker(self.packaged, feature).is_file())
        linked = self.root / "installed"
        linked.symlink_to(self.packaged)
        self.assertEqual(self.features(linked), "111")
        self.assertEqual(self.features("/bin/true"), "000")

    def test_release_never_claims_missing_or_stale_engine_support(self):
        marker = self.marker(self.cached, "wayland-retarget")
        os.utime(marker, (1, 1))
        self.assertEqual(self.features(self.cached), "110")
        with self.assertRaises(subprocess.CalledProcessError):
            self.package()
        marker.unlink()
        with self.assertRaises(subprocess.CalledProcessError):
            self.package()
        self.assertFalse(self.packaged.exists())

    def test_current_private_build_and_explicit_selection_keep_priority(self):
        self.package()
        self.assertEqual(self.choose(), str(self.cached))
        self.marker(self.cached, "wayland-retarget").unlink()
        self.assertEqual(self.choose(), str(self.packaged))
        self.assertEqual(self.choose(GODOT=self.cached), str(self.cached))
        self.assertEqual(self.choose(GODOT="godot"), "godot")
        self.packaged.unlink()
        self.assertEqual(self.choose(), str(self.cached))
        self.cached.unlink()
        self.assertEqual(self.choose(), "godot")

    def test_new_package_replaces_a_private_build_that_can_hang_on_exit(self):
        self.package()
        marker = self.marker(self.cached, "wayland-wakeup")
        os.utime(marker, (1, 1))
        self.assertEqual(self.choose(), str(self.packaged))
        self.assertEqual(self.choose(GODOT=self.cached), str(self.cached))
        with self.assertRaises(subprocess.CalledProcessError):
            self.package()
        marker.unlink()
        self.assertEqual(self.choose(), str(self.packaged))
        self.marker(self.packaged, "wayland-wakeup").unlink()
        self.assertEqual(self.choose(), str(self.cached))

    def test_retargeting_requires_the_display_protocol(self):
        self.package()
        self.marker(self.cached, "wayland-displays").unlink()
        self.assertEqual(self.features(self.cached), "100")
        self.assertEqual(self.choose(), str(self.packaged))

    def test_installer_fallback_does_not_mask_a_packaged_release(self):
        player = self.root / "current/scripts/launch/player.py"
        player.parent.mkdir(parents=True)
        player.write_text('import os, shutil\nprint(os.getenv("GODOT", ""), shutil.which("godot"))\n')
        fallback = self.root / "engine/godot"
        fallback.parent.mkdir()
        fallback.symlink_to(self.cached)
        wrapper = HELPER.parents[2] / "platform/linux/desktop/start-player"
        environment = {"PUFFIN_PLAYER_HOME": self.root, "HOME": self.root, "PATH": os.defpath}
        result = subprocess.check_output(["bash", wrapper], env=environment, text=True)
        self.assertEqual(result, f" {fallback}\n")
        result = subprocess.check_output(["bash", wrapper], env=environment | {"GODOT": "/chosen"}, text=True)
        self.assertEqual(result.split()[0], "/chosen")
