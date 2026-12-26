"""Keep app sign-ins in the player's keyring across private app buses.

Run `python3 -B tests/linux/secret_service_relay.py` on Linux with dbus-daemon,
gnome-keyring-daemon, secret-tool and python3-gi. Everything runs in a
temporary home and runtime directory with its own keyring and password, so the
player's real keyring is never opened. Missing tools report a skip.
"""

from contextlib import contextmanager, ExitStack
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
from time import monotonic, sleep
import unittest

PORTAL = Path(__file__).resolve().parents[2] / "platform/linux/bridge/scripts/desktop/portal"
TOOLS = ("dbus-daemon", "gnome-keyring-daemon", "secret-tool", "gdbus")
# Stands in for the app supervisor: claim the name, then serve until stdin closes.
RELAY = """
import os, stat, sys
from gi.repository import Gio, GLib
{source}
service = SecretService(sys.argv[1], host_keyring_address(os.environ))
print("relaying" if service.relaying else "failing fast", flush=True)
loop = GLib.MainLoop()
GLib.io_add_watch(0, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, lambda *_: loop.quit())
loop.run()
service.close()
"""


def missing():
    if not sys.platform.startswith("linux"):
        return "Linux only"
    absent = [tool for tool in TOOLS if not shutil.which(tool)]
    try:
        import gi  # noqa: F401
    except ImportError:
        absent.append("python3-gi")
    return ", ".join(absent)


@contextmanager
def bus(env, address=None, config=None):
    reader, writer = socket.socketpair()
    with reader, writer:
        reader.settimeout(3)
        fd = writer.fileno()
        mode = f"--config-file={config}" if config else "--session"
        command = ["dbus-daemon", mode, "--nofork", "--nopidfile", f"--print-address={fd}"]
        if address:
            command.append(f"--address={address}")
        with subprocess.Popen(command, env=env, pass_fds=(fd,), stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as process:
            writer.close()
            try:
                with reader.makefile("rb") as stream:
                    yield os.fsdecode(stream.readline(4096)).strip()
            finally:
                process.terminate()
                process.wait(timeout=3)


class Relay(unittest.TestCase):
    def setUp(self):
        reason = missing()
        if reason:
            self.skipTest(f"Missing {reason}")
        stack = self.enterContext(ExitStack())
        root = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.runtime = root / "run"
        home = root / "home"
        self.runtime.mkdir(mode=0o700)
        home.mkdir()
        self.env = {"HOME": str(home), "XDG_RUNTIME_DIR": str(self.runtime), "PATH": os.environ["PATH"],
                    "XDG_DATA_HOME": str(home / ".local/share"), "XDG_CONFIG_HOME": str(home / ".config"),
                    "LANG": "C.UTF-8"}
        self.stack = stack

    def quiet_bus_config(self):
        # A session bus that cannot start any service, like a desktop without
        # an installed keyring.
        config = self.runtime / "bus.conf"
        config.write_text("""<busconfig>
          <type>session</type>
          <listen>unix:tmpdir=/tmp</listen>
          <policy context="default">
            <allow own="*"/>
            <allow send_destination="*"/>
            <allow receive_sender="*"/>
          </policy>
        </busconfig>""")
        return config

    def start_player_keyring(self, config=None):
        # The player's desktop bus at $XDG_RUNTIME_DIR/bus with its own keyring.
        address = self.stack.enter_context(bus(self.env, f"unix:path={self.runtime / 'bus'}", config))
        env = dict(self.env, DBUS_SESSION_BUS_ADDRESS=address)
        keyring = subprocess.Popen(
            ["gnome-keyring-daemon", "--foreground", "--components=secrets", "--unlock",
             f"--control-directory={self.runtime / 'keyring'}"],
            env=env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        keyring.stdin.write(b"test-only-password")
        keyring.stdin.close()
        self.keyring = keyring
        self.stack.callback(self.stop_player_keyring)
        deadline = monotonic() + 10
        while monotonic() < deadline:
            if self.tool(address, "lookup", "puffin", "absent")[0] in (0, 1):
                return address
            sleep(0.2)
        self.fail("The test keyring did not start")

    def stop_player_keyring(self):
        if self.keyring.poll() is None:
            self.keyring.terminate()
        self.keyring.wait(timeout=3)

    def app_bus(self, keyring=True, qa=False):
        """One app launch: a fresh private bus with the supervisor's relay."""
        address = self.stack.enter_context(bus(self.env))
        source = "\n".join((PORTAL / name).read_text() for name in ("secret_service.py",))
        env = dict(self.env)
        if keyring is not None:
            env["PUFFIN_APP_KEYRING"] = "1" if keyring else "0"
        if qa:
            env["PUFFIN_QA_PROFILES"] = str(self.runtime / "qa")
        relay = subprocess.Popen([sys.executable, "-I", "-B", "-c", RELAY.format(source=source), address],
                                 env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.stack.callback(lambda: (relay.stdin.close(), relay.wait(timeout=3), relay.stdout.close()))
        state = relay.stdout.readline().strip()
        return address, state, relay

    def tool(self, address, *args, secret=None):
        start = monotonic()
        result = subprocess.run(["secret-tool", *args], input=secret, capture_output=True, text=True,
                                env=dict(self.env, DBUS_SESSION_BUS_ADDRESS=address), timeout=40)
        return result.returncode, result.stdout, monotonic() - start

    def test_sign_in_survives_a_restart(self):
        player = self.start_player_keyring()
        first, state, relay = self.app_bus()
        self.assertEqual(state, "relaying")
        code, _, took = self.tool(first, "store", "--label=Puffin relay test", "puffin", "relay", secret="token-1")
        self.assertEqual(code, 0)
        self.assertLess(took, 5)
        # The same entry is in the player's keyring, not on the app bus.
        self.assertEqual(self.tool(player, "lookup", "puffin", "relay")[1], "token-1")
        relay.stdin.close()
        relay.wait(timeout=3)
        # The next launch gets a new bus and relay, and still finds it.
        second, state, _ = self.app_bus()
        self.assertEqual(state, "relaying")
        self.assertNotEqual(first, second)
        code, value, took = self.tool(second, "lookup", "puffin", "relay")
        self.assertEqual((code, value), (0, "token-1"))
        self.assertLess(took, 5)

    def test_keyring_signals_reach_the_app(self):
        self.start_player_keyring()
        address, _, _ = self.app_bus()
        monitor = subprocess.Popen(
            ["gdbus", "monitor", "--address", address, "--dest", "org.freedesktop.secrets"],
            env=self.env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.stack.callback(lambda: (monitor.terminate(), monitor.wait(timeout=3), monitor.stdout.close()))
        sleep(0.5)
        self.assertEqual(self.tool(address, "store", "--label=Signal", "puffin", "signal", secret="x")[0], 0)
        deadline = monotonic() + 5
        seen = ""
        os.set_blocking(monitor.stdout.fileno(), False)
        while monotonic() < deadline and "ItemCreated" not in seen:
            seen += monitor.stdout.read() or ""
            sleep(0.1)
        self.assertIn("ItemCreated", seen)

    def test_no_player_keyring_fails_fast(self):
        address, state, _ = self.app_bus()
        self.assertEqual(state, "failing fast")
        code, _, took = self.tool(address, "lookup", "puffin", "relay")
        self.assertNotEqual(code, 0)
        self.assertLess(took, 1)

    def test_stopped_keyring_fails_fast_on_the_next_launch(self):
        player = self.start_player_keyring(self.quiet_bus_config())
        address, _, _ = self.app_bus()
        code, _, took = self.tool(address, "store", "--label=Puffin relay test", "puffin", "stop", secret="x")
        self.assertEqual(code, 0)
        self.assertLess(took, 1)
        self.stop_player_keyring()
        self.assertNotEqual(self.tool(player, "lookup", "puffin", "stop")[0], 0)
        # This test bus cannot start a keyring, so a new app learns at once.
        address, _, _ = self.app_bus()
        code, _, took = self.tool(address, "lookup", "puffin", "stop")
        self.assertNotEqual(code, 0)
        self.assertLess(took, 1)

    def test_session_bus_without_a_provider_fails_fast(self):
        self.stack.enter_context(bus(self.env, f"unix:path={self.runtime / 'bus'}", self.quiet_bus_config()))
        address, state, _ = self.app_bus()
        self.assertEqual(state, "relaying")
        # The first call can arrive before the bus has answered that nothing
        # provides a keyring. It must not wait out the start-up grace.
        code, _, took = self.tool(address, "lookup", "puffin", "relay")
        self.assertNotEqual(code, 0)
        self.assertLess(took, 1)

    def test_disposable_profiles_never_reach_the_player_keyring(self):
        player = self.start_player_keyring()
        self.tool(player, "store", "--label=Private", "puffin", "private", secret="player-only")
        for keyring, qa in ((False, False), (None, False), (True, True)):
            with self.subTest(keyring=keyring, qa=qa):
                address, state, _ = self.app_bus(keyring=keyring, qa=qa)
                self.assertEqual(state, "failing fast")
                code, value, took = self.tool(address, "lookup", "puffin", "private")
                self.assertNotEqual(value, "player-only")
                self.assertLess(took, 3)


if __name__ == "__main__":
    unittest.main()
