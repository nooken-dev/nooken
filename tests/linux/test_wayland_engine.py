"""Check the packaged Wayland engine and the launcher's capability negotiation."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


HELPER = Path(__file__).resolve().parents[2] / "scripts/launch/wayland-engine.sh"
FEATURES = ("cursor-fd-fixed", "wayland-displays", "wayland-companions", "wayland-focus", "wayland-retarget", "wayland-wakeup")
CURRENT = (*FEATURES, "nooken-env")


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
        self.shell('nooken_package_engine "$2" "$3"')

    def choose(self, **variables):
        return self.shell('nooken_choose_engine "$2" "$3"', **variables)

    def player(self, **variables):
        return self.shell('nooken_choose_engine "$2" "$3" player', **variables)

    def template(self, editor):
        binary = editor.with_name(editor.name + "-run")
        shutil.copyfile(self.cached, binary)
        binary.chmod(0o755)
        for feature in CURRENT:
            self.marker(binary, feature).touch()
        return binary

    def features(self, engine):
        # A parent process may still have the flags of a previous launch.
        return self.shell("""
            export NOOKEN_CURSOR_FD_FIXED=1 NOOKEN_WAYLAND_DISPLAYS=1 NOOKEN_WAYLAND_RETARGET=1
            nooken_export_engine_features "$GODOT"
            echo "${NOOKEN_CURSOR_FD_FIXED-0}${NOOKEN_WAYLAND_DISPLAYS-0}${NOOKEN_WAYLAND_RETARGET-0}"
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

    def test_prepared_player_prefers_current_templates_then_the_existing_editor_choice(self):
        self.package()
        packaged = self.template(self.packaged)
        self.assertEqual(self.player(), str(packaged))
        cached = self.template(self.cached)
        self.assertEqual(self.player(), str(cached))
        self.assertEqual(self.choose(), str(self.cached))
        self.assertEqual(self.player(GODOT="godot"), "godot")
        self.assertEqual(self.player(GODOT=self.packaged), str(self.packaged))
        cached.chmod(0o644)
        self.assertEqual(self.player(), str(packaged))
        packaged.unlink()
        self.assertEqual(self.player(), str(self.cached))
        self.marker(self.cached, "wayland-wakeup").unlink()
        self.assertEqual(self.player(), str(self.packaged))

    def test_template_needs_its_own_fresh_markers(self):
        self.marker(self.cached, "nooken-env").touch()
        self.package()
        cached = self.template(self.cached)
        self.shell('nooken_package_engine "$2-run" "$3-run"')
        packaged = self.packaged.with_name("godot-run")
        for feature in CURRENT:
            with self.subTest(feature=feature):
                marker = self.marker(cached, feature)
                os.utime(marker, (1, 1))
                with self.assertRaises(subprocess.CalledProcessError):
                    self.shell('nooken_package_engine "$2-run" "$3-run"')
                self.assertEqual(self.player(), str(packaged))
                second = self.marker(packaged, feature)
                second.unlink()
                self.assertEqual(self.player(), str(self.cached))
                marker.touch()
                second.touch()
                self.assertEqual(self.player(), str(cached))

    def test_installer_fallback_does_not_mask_a_packaged_release(self):
        player = self.root / "current/scripts/launch/player.py"
        player.parent.mkdir(parents=True)
        player.write_text('import os, shutil\nprint(os.getenv("GODOT", ""), shutil.which("godot"))\n')
        fallback = self.root / "engine/godot"
        fallback.parent.mkdir()
        fallback.symlink_to(self.cached)
        wrapper = HELPER.parents[2] / "platform/linux/desktop/start-player"
        environment = {"NOOKEN_PLAYER_HOME": self.root, "HOME": self.root, "PATH": os.defpath}
        result = subprocess.check_output(["bash", wrapper], env=environment, text=True)
        self.assertEqual(result, f" {fallback}\n")
        result = subprocess.check_output(["bash", wrapper], env=environment | {"GODOT": "/chosen"}, text=True)
        self.assertEqual(result.split()[0], "/chosen")


class LinuxLauncher(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.launcher = HELPER.with_name("linux.sh")
        self.build = self.root / "private build"
        self.editor = self.build / "engine/godot"
        self.template = self.build / "engine/godot-run"
        self.editor.parent.mkdir(parents=True)
        self.record = self.root / "command.json"
        for engine in (self.editor, self.template):
            engine.write_text("""#!/usr/bin/python3
import json, os, sys
with open(os.environ["TRACE"], "w") as out:
    json.dump([sys.argv, dict(os.environ)], out)
""")
            engine.chmod(0o755)
            for feature in CURRENT:
                WaylandEngine.marker(engine, feature).touch()
        for name in ("compositor/libnooken_wayland.so", "island/bin/libgameos_bridge.so", "island/bin/nooken-mcp"):
            path = self.build / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("stub")
            path.chmod(0o755)
        self.env = dict(PATH=os.defpath, HOME=str(self.root), TRACE=str(self.record),
                        NOOKEN_PLAYER_BUILD=str(self.build), NOOKEN_PLAYER_PREPARED="1",
                        NOOKEN_BUILD_REVISION="a" * 40, NOOKEN_RENDERER="system",
                        WAYLAND_DISPLAY="wayland-test", XDG_RUNTIME_DIR=str(self.root))

    def launch(self, *args, **extra):
        self.record.unlink(missing_ok=True)
        subprocess.run(["bash", self.launcher, *args], env=self.env | extra,
                       check=True, capture_output=True, text=True)
        return json.loads(self.record.read_text())

    def test_prepared_launch_and_update_smoke_use_the_same_player_and_project(self):
        args = ["--fullscreen", "--screen", "0", "--audio-driver", "Dummy", "--script", "/probe.gd"]
        command, env = self.launch(*args)
        smoke, smoke_env = self.launch("--update-smoke", WAYLAND_DISPLAY="", NOOKEN_GAME_CONFIG="/smoke.toml")
        common = [str(self.template), "--path", str(self.build / "island"),
                  "--rendering-method", "forward_plus", "--rendering-driver", "vulkan"]
        self.assertEqual(command, [*common, "--display-driver", "wayland", *args, "--", "--desktop-lab"])
        self.assertEqual(smoke, [*common, "--headless", "--audio-driver", "Dummy", "--script",
                                 str(HELPER.parents[2] / "tests/game/update_smoke.gd")])
        for variables in (env, smoke_env):
            self.assertEqual(variables["NOOKEN_GAME_CONFIG_SOURCE"], "res://game.toml")
            for flag in ("NOOKEN_CURSOR_FD_FIXED", "NOOKEN_WAYLAND_DISPLAYS", "NOOKEN_WAYLAND_RETARGET"):
                self.assertEqual(variables[flag], "1")
        self.assertEqual(smoke_env["NOOKEN_GAME_CONFIG"], "/smoke.toml")

    def test_qa_uses_the_editor_and_explicit_overrides_win(self):
        for args in (["--test-launch"], ["--test-file-interactions"], ["--walk"], ["--verify-island"],
                     ["--headless", "--import"], ["--headless", "--export-pack"], ["--editor"]):
            with self.subTest(args=args):
                command, _ = self.launch(*args)
                self.assertEqual(command[0], str(self.editor))
        for args in ([], ["--update-smoke"]):
            command, env = self.launch(*args, GODOT=str(self.editor),
                                       NOOKEN_GAME_CONFIG_SOURCE="/master.toml", NOOKEN_GAME_CONFIG="/patch.toml")
            self.assertEqual(command[0], str(self.editor))
            self.assertEqual(env["NOOKEN_GAME_CONFIG_SOURCE"], "/master.toml")
            self.assertEqual(env["NOOKEN_GAME_CONFIG"], "/patch.toml")

    def test_legacy_wayland_environment_follows_the_actual_executable(self):
        link = self.root / "installer-godot"
        link.symlink_to(self.editor)
        previous = "puffin".upper() + "_WAYLAND_NATIVE_FIFO"
        _, env = self.launch(GODOT=str(link), NOOKEN_WAYLAND_NATIVE_FIFO="1")
        self.assertNotIn(previous, env)
        os.utime(WaylandEngine.marker(self.editor, "nooken-env"), (1, 1))
        _, env = self.launch(GODOT=str(link), NOOKEN_WAYLAND_NATIVE_FIFO="1")
        self.assertEqual(env[previous], "1")

    def test_prepare_source_launch_and_high_refresh_pack_use_the_editor(self):
        # Exercise the real launcher in a tiny checkout with no native compilation.
        repo = self.root / "src"
        self.launcher = repo / "scripts/launch/linux.sh"
        self.launcher.parent.mkdir(parents=True)
        shutil.copyfile(HELPER.with_name("linux.sh"), self.launcher)
        shutil.copyfile(HELPER, self.launcher.with_name(HELPER.name))
        (repo / "scripts/stage-extras.sh").touch()
        (repo / "game").mkdir()
        (repo / "game/project.godot").touch()
        (self.build / "island/.puffin-runtime").touch()
        tools = self.root / ".local/bin"
        tools.mkdir(parents=True)
        for tool in ("cargo", "make", "rsync"):
            (tools / tool).symlink_to("/bin/true")
        binaries = self.root / "target/release"
        binaries.mkdir(parents=True)
        for name in ("nooken-lock", "nooken-outputs", "nooken-mcp", "libgameos_bridge.so"):
            (binaries / name).write_text("stub")
        self.env.update(WSL_DISTRO_NAME="Test", CARGO_TARGET_DIR=str(binaries.parent))
        command, _ = self.launch("--prepare", NOOKEN_PLAYER_PREPARED="")
        self.assertEqual(command[0], str(self.editor))
        self.assertEqual(command[-2:], ["--headless", "--import"])
        cache = self.root / ".cache/puffin/wayland-engine"
        cache.mkdir()
        (cache / "godot-4.8").symlink_to(self.editor)
        (cache / "godot-4.8-run").symlink_to(self.template)
        command, env = self.launch(NOOKEN_PLAYER_PREPARED="", NOOKEN_PLAYER_BUILD="",
                                   NOOKEN_COMPOSITOR_BUILD=str(self.build / "compositor"))
        self.assertEqual(command[0], str(cache / "godot-4.8"))
        self.assertEqual(env["NOOKEN_GAME_CONFIG_SOURCE"], str(repo / "game/game.toml"))
        presenter = repo / "platform/linux/presenter"
        presenter.mkdir(parents=True)
        (presenter / "launch.sh").write_text("build_presenter() { :; }\nrun_presenter() { :; }\n")
        (presenter / "pack.py").write_text("import os, sys\nos.execl(sys.argv[2], sys.argv[2], '--export-pack')\n")
        command, _ = self.launch("--high-refresh")
        self.assertEqual(command, [str(self.editor), "--export-pack"])
