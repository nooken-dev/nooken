"""Exercise the source reader inside a disposable Godot island."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
RUNTIME = Path(os.environ.get("PUFFIN_TEST_PROJECT", Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "puffin/island"))


def report():
    text = b"BT /F 22 Tf 12 90 Td (Proposal) Tj ET"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
        b"<< /Type /Page /Parent 2 0 R /Contents 4 0 R /MediaBox [0 0 220 120] "
        b"/Resources << /Font << /F 5 0 R >> >> >>",
        b"<< /Length %d >>\nstream\n%s\nendstream" % (len(text), text),
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    data = bytearray(b"%PDF-1.4\n")
    xref = bytearray(b"xref\n0 6\n0000000000 65535 f \n")
    for index, obj in enumerate(objects, 1):
        xref.extend(b"%010d 00000 n \n" % len(data))
        data.extend(b"%d 0 obj\n%s\nendobj\n" % (index, obj))
    return data + xref + b"trailer << /Root 1 0 R /Size 6 >>\nstartxref\n%d\n%%%%EOF" % len(data)


class TestSources(unittest.TestCase):
    def test_permissions_and_content(self):
        godot = shutil.which(os.environ.get("GODOT", "godot"))
        with tempfile.TemporaryDirectory() as root:
            def copy(index, name):
                folder = Path(root) / "Objects" / (str(index) * 32) / "content"
                folder.mkdir(parents=True)
                return folder / name

            env = dict(HOME=root, PATH="/usr/bin:/bin", LANG="C.UTF-8",
                       XDG_CONFIG_HOME=root, XDG_CACHE_HOME=root, XDG_DATA_HOME=root,
                       XDG_RUNTIME_DIR=root, PUFFIN_MCP_TEST_ROOT=root)
            markdown = copy(1, "brief.md")
            markdown.write_text("Résumé".ljust(12000, "鳥") + "end", encoding="utf-8")
            copy(2, "notes.csv").write_text("a,b\n1,2\n", encoding="utf-8")
            copy(4, "report.pdf").write_bytes(report())
            copy(6, "symlink.md").symlink_to(markdown)
            for index, name, frames in [(3, "icon.png", 1), (5, "demo.mp4", 24)]:
                subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-f", "lavfi", "-i",
                                "color=blue:s=128x96:r=24", "-frames:v", str(frames), copy(index, name)],
                               check=True, env=env, timeout=10)
            result = subprocess.run([godot, "--headless", "--quit-after", "1800",
                                     "--audio-driver", "Dummy", "--path", RUNTIME,
                                     "--script", HERE / "test_sources.gd"], env=env, text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertNotIn("ERROR:", result.stdout, result.stdout)
        self.assertIn("Meeting sources issues 0", result.stdout, result.stdout)


if __name__ == "__main__":
    unittest.main()
