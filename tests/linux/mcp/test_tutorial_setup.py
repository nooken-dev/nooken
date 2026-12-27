"""Provider auth responses and the per-chat game connector configuration."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


SOURCE = Path(__file__).resolve().parents[3] / "platform/linux/agents/tutorial_setup.py"
SPEC = importlib.util.spec_from_file_location("tutorial_setup", SOURCE)
setup = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(setup)


class TutorialSetupTest(unittest.TestCase):
    def test_requires_a_provider_login(self):
        cases = [
            ("codex", 1, "", "signin"),
            ("codex", 0, "", "ready"),
            ("claude", 0, '{"loggedIn": false}', "signin"),
            ("claude", 0, '{"loggedIn": true}', "ready"),
            ("opencode", 0, "[]", "signin"),
            ("opencode", 0, '[{"id":"openai","connections":[]}]', "signin"),
            ("opencode", 0, '[{"id":"openai","connections":[{"type":"environment"}]}]', "ready"),
            ("opencode", 1, "", "unavailable"),
            ("cursor", 0, '{"isAuthenticated": false}', "signin"),
            ("cursor", 0, '{"isAuthenticated": true}', "ready"),
        ]
        for provider, code, data, expected in cases:
            with self.subTest(provider=provider, data=data):
                reply = subprocess.CompletedProcess([], code, stdout=data)
                with patch.object(setup.subprocess, "run", return_value=reply):
                    self.assertEqual(setup.sign_in_status(provider, provider), expected)
        self.assertEqual(setup.sign_in_status(None, "claude"), "missing")

    def test_copilot_uses_account_status_instead_of_starting_a_chat(self):
        for authenticated, expected in [(False, "signin"), (True, "ready")]:
            body = json.dumps({"result": {"isAuthenticated": authenticated}}).encode()
            output = f"Content-Length: {len(body)}\r\n\r\n".encode() + body
            with patch.object(setup.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout=output)) as run:
                self.assertEqual(setup.sign_in_status("copilot", "copilot"), expected)
                self.assertEqual(run.call_args.args[0][1:3], ["--server", "--stdio"])
                self.assertIn(b'"method":"auth.getStatus"', run.call_args.kwargs["input"])

    def test_gemini_checks_that_account_setup_can_create_a_session(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "gemini"
            binary.write_text(f"#!{sys.executable}\n" + """import json, sys
for method, response in [
    ("initialize", {"result": {"protocolVersion": 1}}),
    ("session/new", {"error": {"code": -32000, "message": "Missing API key"}}),
]:
    request = json.loads(sys.stdin.readline())
    assert request["method"] == method
    print(json.dumps({"id": request["id"], **response}), flush=True)
""")
            binary.chmod(0o700)
            self.assertEqual(setup.sign_in_status(binary, "gemini"), "signin")

    def test_chat_configs_connect_the_bundled_game_server(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            launcher = str(SOURCE.parents[1] / "mcp/launch.sh")
            codex = setup.chat_args("codex", work)
            self.assertIn('mcp_servers.nooken_lesson.command="/bin/bash"', codex)
            self.assertIn("mcp_servers.nooken_lesson.args=" + json.dumps([launcher]), codex)
            claude = setup.chat_args("claude", work)
            self.assertEqual(json.loads(claude[1])["mcpServers"]["nooken_lesson"]["args"], [launcher])
            self.assertEqual(setup.chat_args("opencode", work), ["--standalone"])
            open_code = json.loads((work / "opencode.json").read_text())
            self.assertEqual(open_code["mcp"]["servers"]["nooken_lesson"]["command"], ["/bin/bash", launcher])
            copilot = setup.chat_args("copilot", work)
            self.assertEqual(json.loads(copilot[0].split("=", 1)[1])["mcpServers"]["nooken_lesson"]["args"], [launcher])
            for provider, path in [("gemini", ".gemini/settings.json"), ("cursor", ".cursor/mcp.json")]:
                self.assertEqual(setup.chat_args(provider, work), [])
                settings = json.loads((work / path).read_text())
                self.assertEqual(settings["mcpServers"]["nooken_lesson"]["args"], [launcher])

    def test_t3_uses_the_desktop_installer_and_waits_for_a_chat_connection(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(setup, "report") as report:
            home = Path(directory)
            setup.t3_setup("status", home)
            report.assert_called_once_with("missing")
            launcher = home / ".local/bin/nooken-t3"

            def install(command, **kwargs):
                self.assertEqual(command, ["/bin/bash", SOURCE.parents[1] / "install-t3.sh"])
                launcher.parent.mkdir(parents=True)
                launcher.touch(mode=0o700)

            report.reset_mock()
            with patch.object(setup.subprocess, "run", side_effect=install) as run:
                setup.t3_setup("install", home)
                setup.t3_setup("install", home)
                run.assert_called_once()
            self.assertEqual([event.args[0] for event in report.call_args_list], ["installing", "signin", "signin"])

if __name__ == "__main__":
    unittest.main()
