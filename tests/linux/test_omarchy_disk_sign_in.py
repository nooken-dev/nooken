"""Exercise the Omarchy boot answer with disposable commands and runtime paths."""

import os
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest


DESKTOP = Path(__file__).resolve().parents[2] / "platform/linux/desktop"
ANSWER = DESKTOP / "boot-art/answer"


class DiskSignIn(unittest.TestCase):
    def setUp(self):
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.marker = self.folder / "marker"
        self.cmdline = self.folder / "cmdline"
        self.cmdline.write_text("quiet root=/dev/mapper/root rw\n")
        self.answer = self.executable("answer", ANSWER.read_text()
                                      .replace("/usr/bin/ash", "/bin/sh")
                                      .replace("/usr/lib/omarchy-splash", str(self.folder))
                                      .replace("/proc/cmdline", str(self.cmdline))
                                      .replace('! -e "/dev/mapper/$mapper"',
                                               f'! -e "{self.folder}/devices/$mapper"')
                                      .replace("/run/nooken-disk-unlock", str(self.marker)))
        self.executable("answer.omarchy", '#!/bin/sh\nshift\nexec "$@"\n')
        self.executable("cryptsetup", """#!/bin/sh
case $1 in
  luksDump) printf '{\\n  "tokens":%s,\\n  "config":{}\\n}\\n' "$TOKENS" ;;
  open) [ "$(cat)" = 'test input' ] && [ "$RESULT" = success ] ;;
  *) exit 2 ;;
esac
""")

    def executable(self, name, content):
        path = self.folder / name
        path.write_text(content)
        path.chmod(0o755)
        return path

    def unlock(self, mapper="root", tokens="{}", result="success", key_file="--key-file=-"):
        return subprocess.run(
            [self.answer, "1", "cryptsetup", "open", "--type", "luks", key_file,
             "/dev/test", mapper, "--allow-discards", ">/dev/null"],
            env={**os.environ, "PATH": f"{self.folder}:/usr/bin:/bin", "TOKENS": tokens, "RESULT": result},
            input="test input", text=True, check=False,
        ).returncode

    def test_successful_interactive_root_unlock_records_only_mapper(self):
        self.assertEqual(self.unlock(), 0)
        self.assertEqual(self.marker.read_text(), "root\n")
        self.assertEqual(self.marker.stat().st_mode & 0o777, 0o644)

    def test_unsuccessful_unlock_remains_unsuccessful(self):
        self.assertEqual(self.unlock(result="failure"), 1)
        self.assertFalse(self.marker.exists())

    def test_other_unlocks_succeed_without_granting_sign_in(self):
        for kwargs in ({"mapper": "data"}, {"tokens": '{"0":{"type":"test"}}'},
                       {"key_file": "--key-file=/etc/keyfile"}):
            with self.subTest(kwargs=kwargs):
                self.assertEqual(self.unlock(**kwargs), 0)
                self.assertFalse(self.marker.exists())

    @unittest.skipIf(os.geteuid() == 0, "The real session requires an unprivileged account")
    def test_dedicated_session_uses_a_trusted_marker_for_the_mounted_root(self):
        devices = self.folder / "devices"
        devices.mkdir()
        (devices / "root").touch()
        (devices / "data").touch()
        runtime = self.folder / "runtime"
        runtime.mkdir()
        with socket.socket(socket.AF_UNIX) as bus:
            bus.bind(str(runtime / "bus"))

        stat = self.executable("stat", '#!/bin/sh\nprintf "%s\\n" "$MARKER_MODE"\n')
        findmnt = self.executable("findmnt", '#!/bin/sh\nprintf "%s[/@]\\n" "$ROOT_DEVICE"\n')
        sway = self.executable("sway", '#!/bin/sh\nprintf "%s\\n" "${NOOKEN_BOOT_LOCK:-0}"\n')
        session = (DESKTOP / "session").read_text() \
            .replace("/etc/nooken/boot-art/answer", str(self.answer)) \
            .replace("/run/nooken-disk-unlock", str(self.marker)) \
            .replace("-b /dev/mapper/", "-e /dev/mapper/") \
            .replace("/dev/mapper/", f"{devices}/") \
            .replace("/usr/bin/stat", str(stat)) \
            .replace("/usr/bin/findmnt", str(findmnt)) \
            .replace("/usr/bin/sway", str(sway))
        launcher = self.executable("session", session)
        env = {**os.environ, "XDG_RUNTIME_DIR": str(runtime), "ROOT_DEVICE": str(devices / "root"),
               "MARKER_MODE": "0:644"}

        def boot_lock(**overrides):
            return subprocess.check_output([launcher, "boot"], env={**env, **overrides}, text=True).strip()

        self.assertEqual(boot_lock(), "1")
        self.marker.write_text("root\n")
        self.assertEqual(boot_lock(), "0")
        self.assertEqual(boot_lock(ROOT_DEVICE=str(devices / "data")), "1")
        self.assertEqual(boot_lock(MARKER_MODE="1000:644"), "1")
