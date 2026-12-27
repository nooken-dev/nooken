"""Exercise the verified archive install in an isolated Linux home."""
import hashlib
import importlib.util
import io
import os
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import Mock, patch


SOURCE = Path(__file__).resolve().parents[3] / "platform/linux/agents/agent_install.py"
SPEC = importlib.util.spec_from_file_location("agent_install", SOURCE)
installer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(installer)


class AgentInstallTest(unittest.TestCase):
    def setUp(self):
        home = self.enterContext(tempfile.TemporaryDirectory())
        self.home = Path(home)
        self.enterContext(patch.dict(os.environ, {"PATH": os.pathsep.join((str(self.home / "bin"), os.defpath))}))
        self.enterContext(patch.object(installer.os, "geteuid", return_value=1000))
        self.enterContext(patch.object(installer.platform, "machine", return_value="x86_64"))
        bundle = io.BytesIO()
        with tarfile.open(fileobj=bundle, mode="w:gz") as archive:
            command = b"#!/bin/sh\n[ \"$1\" = '--version' ]\n"
            info = tarfile.TarInfo("example/nooken-example-agent")
            info.mode = 0o755
            info.size = len(command)
            archive.addfile(info, io.BytesIO(command))
        self.bundle = bundle.getvalue()
        self.package = installer.Package(
            "example-1", "https://example.org/agent.tar.gz",
            hashlib.sha256(self.bundle).hexdigest(), "nooken-example-agent", 1,
        )
        self.enterContext(patch.dict(installer.PACKAGES, {"example": self.package}))
        self.opener = self.enterContext(patch.object(installer, "build_opener"))
        self.opener.return_value.open.side_effect = lambda *args, **kwargs: io.BytesIO(self.bundle)
        self.report = Mock()

    def install(self):
        installer.install_agents(["example"], self.home, self.report)

    def test_verifies_publishes_and_reuses_install(self):
        self.install()
        path = installer.location(self.home, "example")
        self.assertEqual((path.parent / ".sha").read_text().strip(), self.package.sha256)
        self.assertEqual((self.home / ".local/bin/nooken-example-agent").readlink(), path)
        self.assertEqual([event.args[0] for event in self.report.call_args_list], ["downloading", "installing"])
        self.install()
        self.opener.return_value.open.assert_called_once()

    def test_bad_download_leaves_no_install_and_can_be_retried(self):
        with patch.object(self, "bundle", self.bundle + b"bad download"):
            with self.assertRaisesRegex(installer.InstallError, "did not match"):
                self.install()
        self.assertFalse(installer.location(self.home, "example").parent.exists())
        self.assertFalse((self.home / ".local/bin/nooken-example-agent").is_symlink())
        self.assertFalse(list((self.home / ".local/opt/nooken").glob(".agent-install-*")))
        self.install()
        self.assertTrue((self.home / ".local/bin/nooken-example-agent").is_file())

    def test_preserves_an_existing_agent(self):
        existing = self.home / "bin/nooken-example-agent"
        existing.parent.mkdir()
        existing.write_text("#!/bin/sh\n")
        existing.chmod(0o700)
        self.install()
        self.opener.assert_not_called()
        self.assertEqual(installer.find_agent(self.home, "example"), str(existing))


if __name__ == "__main__":
    unittest.main()
