"""Regression checks for the install that runs outside Godot."""
import hashlib
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from zipfile import ZipFile

from scripts.launch import player


OLD = "a" * 40
NEW = "b" * 40


class PlayerUpdateTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name)
        self.root = self.home / "player"
        (self.root / "releases").mkdir(parents=True)
        for name, value in [("ROOT", self.root), ("HOME", self.home)]:
            replace = patch.object(player, name, value)
            replace.start()
            self.addCleanup(replace.stop)
        env = patch.dict("os.environ", {"XDG_CONFIG_HOME": str(self.home / ".config"),
                                       "CODEX_HOME": "", "CLAUDE_CONFIG_DIR": ""})
        env.start()
        self.addCleanup(env.stop)

    def test_install_from_tag_without_git_checkout(self):
        source = self.home / "nooken-1.7.0"
        for folder in ("game", "platform/bridge", "platform/linux", "platform/window-manager",
                       "scripts/launch", "tests/game", "plugins/scripts", "plugins/plugins/tutorial"):
            (source / folder).mkdir(parents=True)
        for name in ("scripts/stage-extras.sh", "tests/game/update_smoke.gd", "platform/linux/install.sh",
                     "game/project.godot", "plugins/scripts/package_tutorial.py",
                     "plugins/plugins/tutorial/manifest.json", ".revision", "unrelated"):
            (source / name).write_text(NEW)
        with patch.object(player, "SOURCE", source), patch.object(player, "build") as build, \
                patch.object(player, "validate") as verify, patch.object(subprocess, "run") as run:
            installed = player.seed()
            self.assertEqual(installed, self.root / "releases" / NEW)
            self.assertTrue((installed / "platform/linux/install.sh").is_file())
            self.assertFalse((installed / "extensions").exists())
            self.assertTrue((installed / "plugins/scripts/package_tutorial.py").is_file())
            self.assertTrue((installed / "plugins/plugins/tutorial/manifest.json").is_file())
            self.assertFalse((installed / "unrelated").exists())
            self.assertEqual(player.seed(), installed)
            build.assert_called_once()
            verify.assert_called_once()
            run.assert_not_called()
            (source / ".revision").write_text("../unexpected")
            with self.assertRaises(player.UpdateError):
                player.seed()

    def test_anonymous_public_request_has_no_authorization_header(self):
        with patch.object(player, "build_opener") as opener:
            player.github("/commits/main", "")
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.full_url, "https://api.github.com/repos/nooken-dev/nooken/commits/main")
            self.assertIsNone(request.get_header("Authorization"))

    def release(self, commit):
        folder = self.root / "releases" / commit
        mcp = folder / "platform/linux/mcp"
        skill = mcp / "skills/nooken"
        skill.mkdir(parents=True)
        (folder / ".revision").write_text(commit)
        (skill / "SKILL.md").write_text(commit)
        (mcp / "launch.sh").write_text(commit)
        return folder

    def test_install_command_and_desktop_link_only_queue_valid_catalog_requests(self):
        release = self.release(NEW)
        launcher = release / "platform/linux/desktop/start-player"
        launcher.parent.mkdir()
        launcher.write_text("#!/bin/bash\n")
        with patch.dict(os.environ, {"XDG_DATA_HOME": str(self.home / "data")}), patch.object(player, "launch") as launch:
            player.install_plugin_handler(release)
            entry = (self.home / "data/applications/nooken-plugin.desktop").read_text()
            self.assertIn("x-scheme-handler/nooken;", entry)
            self.assertIn("--plugin-link %u", entry)
            inbox = self.home / "data/GameOS/Nooken/plugin-install.request"
            for slug in ("../file", "--shell", "office;exit", "office\n", "x"*201):
                with self.assertRaises(player.UpdateError):
                    player.request_plugin(["plugin", "install", slug])
            with self.assertRaises(player.UpdateError):
                player.request_plugin(["--plugin-link", "https://example.com/office"])
            self.assertFalse(inbox.exists())
            with player.lock("player.lock"):
                self.assertEqual(player.request_plugin(["plugin", "install", "hermes"]), 0)
                self.assertEqual(inbox.read_text(), "nooken://install/hermes")
                launch.assert_not_called()
            player.request_plugin(["--plugin-link", "nooken://install/office"])
            self.assertEqual(inbox.read_text(), "nooken://install/office")
            launch.assert_called_once_with([])

    def test_windows_link_uses_wsl_exec_and_preserves_existing_associations(self):
        program = Path("/home/nooken/.local/bin/nooken")
        with patch("shutil.which", return_value="reg.exe"), patch("subprocess.run") as run:
            player.register_windows_link(program, 'Invalid" --exec', "nooken")
            run.assert_not_called()
            run.return_value.returncode = 0
            player.register_windows_link(program, "Nooken", "nooken")
            self.assertEqual(run.call_count, 1)
            self.assertEqual(run.call_args.args[0][1], "query")
            run.reset_mock()
            run.side_effect = [subprocess.CompletedProcess([], code) for code in (1, 0, 0, 0)]
            player.register_windows_link(program, "Nooken", "nooken")
            command = run.call_args_list[1].args[0][-2]
            self.assertIn('--distribution Nooken --user nooken', command)
            self.assertTrue(command.endswith(f'--exec {program} --plugin-link "%1"'))
            self.assertIn("URL Protocol", run.call_args.args[0])

    def test_zip_requires_the_published_sha256(self):
        data = b"one specific archive"
        asset = {"id": 1, "name": player.ASSETS["github"], "state": "uploaded",
                 "digest": "sha256:" + hashlib.sha256(data).hexdigest(), "size": len(data)}
        out = self.root / "download.zip"
        release = {"tag_name": "v1.2.3", "draft": False, "assets": [
            asset, {"name": player.ASSETS["client"], "state": "uploaded"},
        ]}
        with patch.object(player, "github_json", side_effect=[[release], {"sha": NEW}] * 2):
            with patch.object(player, "github", return_value=io.BytesIO(data)):
                player.download("github", NEW, "fixture", out)
            self.assertEqual(out.read_bytes(), data)
            with patch.object(player, "github", return_value=io.BytesIO(data[::-1])):
                with self.assertRaisesRegex(player.UpdateError, "failed its SHA-256 check"):
                    player.download("github", NEW, "fixture", out)

    def test_updates_follow_completed_game_tags(self):
        assets = [{"name": name, "state": "uploaded"} for name in player.ASSETS.values()]
        releases = [
            {"tag_name": f"dev-{NEW}", "draft": False, "assets": assets},
            {"tag_name": "office-v2.0.0", "draft": False, "assets": assets},
            {"tag_name": "v2.0.0", "draft": True, "assets": assets},
            {"tag_name": "v1.3.0", "draft": False, "assets": assets[:1]},
            {"tag_name": "v1.2.3-beta.1", "draft": False, "assets": assets},
        ]
        for status, expected in (("ahead", NEW), ("behind", OLD)):
            with self.subTest(status=status), patch.object(
                player, "github_json", side_effect=[releases, {"sha": NEW}, {"status": status}],
            ) as github_json:
                self.assertEqual(player.latest(OLD, "fixture"), expected)
                self.assertEqual([call.args[0] for call in github_json.call_args_list], [
                    "/releases?per_page=100&page=1", "/commits/refs/tags/v1.2.3-beta.1",
                    f"/compare/{OLD}...{NEW}?per_page=1",
                ])
        with patch.object(player, "github_json", return_value=releases[:-1]):
            self.assertEqual(player.latest(OLD, "fixture"), OLD)
        no_common_ancestor = HTTPError("", 404, "No common ancestor", {}, None)
        with patch.object(player, "github_json", side_effect=[releases, {"sha": NEW}, no_common_ancestor]):
            self.assertEqual(player.latest(OLD, "fixture"), OLD)

    def test_zip_stays_inside_staging_and_matches_the_commit(self):
        archive = self.root / "download.zip"
        with ZipFile(archive, "w") as bundle:
            bundle.writestr(".revision", NEW)
            bundle.writestr("../escaped", "")
        with self.assertRaisesRegex(player.UpdateError, "invalid path"):
            player.unpack(archive, self.root / "staging", NEW)
        self.assertFalse((self.root / "escaped").exists())
        with ZipFile(archive, "w") as bundle:
            bundle.writestr(".revision", OLD)
        with self.assertRaisesRegex(player.UpdateError, "different commit"):
            player.unpack(archive, self.root / "staging", NEW)

    def test_zip_extracts_the_engine_before_its_capability_markers(self):
        archive = self.root / "download.zip"
        engines = ("build/engine/godot", "build/engine/godot-run")
        with ZipFile(archive, "w") as bundle:
            bundle.writestr(".revision", NEW)
            for engine in engines:
                bundle.writestr(engine + ".wayland-retarget", "")
                bundle.writestr(engine, "engine")
        staged = self.root / "staging"
        with patch.object(ZipFile, "extract", autospec=True, side_effect=ZipFile.extract) as extract:
            player.unpack(archive, staged, NEW)
        paths = [call.args[1].filename for call in extract.call_args_list]
        for engine in engines:
            marker = engine + ".wayland-retarget"
            self.assertLess(paths.index(engine), paths.index(marker))
            self.assertLessEqual((staged / engine).stat().st_mtime_ns, (staged / marker).stat().st_mtime_ns)

    def test_client_build_preserves_both_engines_and_their_marker_times(self):
        old, new = self.release(OLD), self.release(NEW)
        player.set_selected("current", old)
        engines = old / "build/engine"
        engines.mkdir(parents=True)
        for name in ("godot", "godot-run"):
            (engines / name).write_text(name)
            (engines / name).chmod(0o700)
            marker = engines / (name + ".cursor-fd-fixed")
            marker.touch()
            # A stale marker must stay stale across a client build.
            if name == "godot-run":
                os.utime(marker, (1, 1))
        log = self.root / "update.log"
        with patch.object(player, "run_logged") as run:
            player.build(new, log)
            player.validate(new, log)
        prepare, smoke = [call.args for call in run.call_args_list]
        self.assertEqual(prepare[1], "--prepare")
        self.assertNotIn("NOOKEN_PLAYER_PREPARED", prepare[2])
        self.assertEqual(smoke[1], "--update-smoke")
        self.assertEqual(smoke[2]["NOOKEN_PLAYER_PREPARED"], "1")
        for item in engines.iterdir():
            copy = new / "build/engine" / item.name
            self.assertEqual(copy.read_bytes(), item.read_bytes())
            self.assertEqual(copy.stat().st_mode, item.stat().st_mode)
            self.assertEqual(copy.stat().st_mtime_ns, item.stat().st_mtime_ns)

    def test_bad_preflight_keeps_the_current_player(self):
        old = self.release(OLD)
        player.set_selected("current", old)
        with (patch.object(player, "github_token", return_value="fixture"),
              patch.object(player, "latest", return_value=NEW),
              patch.object(player, "download"), patch.object(player, "unpack"),
              patch.object(player, "validate", side_effect=player.UpdateError("boot failed"))):
            with self.assertRaisesRegex(player.UpdateError, "boot failed"):
                player.stage("github", OLD, NEW)
        self.assertEqual(player.selected("current"), old)
        self.assertIsNone(player.selected("pending"))

    def test_failed_launch_reopens_the_current_player(self):
        old, new = self.release(OLD), self.release(NEW)
        player.set_selected("current", old)
        player.set_selected("pending", new)
        with patch.object(player, "launch_one", side_effect=[(1, False), (0, True)]) as boot:
            self.assertEqual(player.launch([]), 0)
        self.assertEqual([call.args for call in boot.call_args_list], [(new, [], True), (old, [], False, True)])
        self.assertEqual(player.selected("current"), old)
        self.assertIsNone(player.selected("pending"))

    def test_mcp_and_skills_follow_the_installed_revision(self):
        old, new = self.release(OLD), self.release(NEW)
        personal = self.home / ".agents/skills/personal/SKILL.md"
        personal.parent.mkdir(parents=True)
        personal.write_text("personal")
        player.install_agent_links(old)
        player.set_selected("current", old)
        cmd = self.home / ".local/bin/nooken-mcp"
        skill = self.home / ".agents/skills/nooken/SKILL.md"
        self.assertEqual(cmd.read_text(), OLD)
        self.assertEqual(skill.read_text(), OLD)
        player.install_agent_links(new)
        player.set_selected("current", new)
        self.assertEqual(cmd.read_text(), NEW)
        self.assertEqual(skill.read_text(), NEW)
        self.assertEqual(personal.read_text(), "personal")


    def test_migrates_only_the_managed_mcp_links(self):
        new = self.release(NEW)
        player.set_selected("current", new)
        old_mcp = self.root / "current/linux/mcp"
        command = self.home / ".local/bin/nooken-mcp"
        command.parent.mkdir(parents=True)
        command.symlink_to(old_mcp / "launch.sh")
        skill = self.home / ".agents/skills/nooken"
        skill.parent.mkdir(parents=True)
        skill.symlink_to(old_mcp / "skills/nooken")
        custom = self.home / ".codex/skills/nooken"
        custom.parent.mkdir(parents=True)
        custom.symlink_to(self.home / "personal-skill")
        player.install_agent_links(new)
        self.assertEqual(command.resolve(), new / "platform/linux/mcp/launch.sh")
        self.assertEqual(skill.resolve(), new / "platform/linux/mcp/skills/nooken")
        self.assertEqual(custom.readlink(), self.home / "personal-skill")


if __name__ == "__main__":
    unittest.main()
