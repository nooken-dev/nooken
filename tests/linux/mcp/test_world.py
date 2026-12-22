"""Exercise world controls with the real controller on a disposable island."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
RUNTIME = Path(os.environ.get("PUFFIN_TEST_PROJECT", Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "puffin/island"))


class TestWorld(unittest.TestCase):
    def test_island(self):
        godot = shutil.which(os.environ.get("GODOT", "godot"))
        self.assertIsNotNone(godot, "Set GODOT to the Linux Godot binary.")
        with tempfile.TemporaryDirectory() as root:
            env = dict(HOME=root, PATH="/usr/bin:/bin", LANG="C.UTF-8",
                       PUFFIN_QA_PROFILES=root, XDG_RUNTIME_DIR=root,
                       XDG_CONFIG_HOME=root, XDG_CACHE_HOME=root, XDG_DATA_HOME=root)
            result = subprocess.run(
                [godot, "--headless", "--audio-driver", "Dummy", "--path", str(RUNTIME),
                 "--script", str(HERE / "test_world.gd")],
                env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=45,
            )
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertNotIn("ERROR:", result.stdout, result.stdout)
        self.assertIn("issues 0", result.stdout, result.stdout)


if __name__ == "__main__":
    unittest.main()
