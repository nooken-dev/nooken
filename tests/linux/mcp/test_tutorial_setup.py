"""Provider auth responses and the per-chat game connector configuration."""
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SOURCE = Path(__file__).resolve().parents[3] / "platform/linux/mcp/tutorial_setup.py"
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
        ]
        for provider, code, data, expected in cases:
            with self.subTest(provider=provider, data=data):
                reply = subprocess.CompletedProcess([], code, stdout=data)
                with patch.object(setup.subprocess, "run", return_value=reply):
                    self.assertEqual(setup.sign_in_status(provider, provider), expected)
        self.assertEqual(setup.sign_in_status(None, "claude"), "missing")

    def test_chat_configs_connect_the_bundled_game_server(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            launcher = str(SOURCE.with_name("launch.sh"))
            codex = setup.chat_args("codex", work)
            self.assertIn('mcp_servers.puffin_lesson.command="/bin/bash"', codex)
            self.assertIn("mcp_servers.puffin_lesson.args=" + json.dumps([launcher]), codex)
            claude = setup.chat_args("claude", work)
            self.assertEqual(json.loads(claude[1])["mcpServers"]["puffin_lesson"]["args"], [launcher])
            self.assertEqual(setup.chat_args("opencode", work), ["--standalone"])
            open_code = json.loads((work / "opencode.json").read_text())
            self.assertEqual(open_code["mcp"]["servers"]["puffin_lesson"]["command"], ["/bin/bash", launcher])


if __name__ == "__main__":
    unittest.main()
