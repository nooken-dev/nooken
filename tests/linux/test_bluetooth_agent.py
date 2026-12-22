"""Drive the Bluetooth pairing agent against a fake BlueZ on a private bus.

Run with `python3 -m unittest tests.linux.test_bluetooth_agent`. It needs
dbus-run-session and Python GObject, and never touches the host's Bluetooth.
"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import threading
import time
import unittest

HELPER = Path(__file__).resolve().parents[2] / "platform/linux/bridge/scripts/desktop/bluetooth_agent.py"
HEADPHONES = "AA:BB:CC:DD:EE:FF"
STRANGER = "11:22:33:44:55:66"
ADAPTER = "/org/bluez/hci0"


def device_path(address):
    return ADAPTER + "/dev_" + address.replace(":", "_")


FAKE_XML = """<node>
<interface name="org.freedesktop.DBus.ObjectManager">
  <method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method>
</interface>
<interface name="org.bluez.AgentManager1">
  <method name="RegisterAgent"><arg type="o"/><arg type="s"/></method>
  <method name="RequestDefaultAgent"><arg type="o"/></method>
</interface>
<interface name="org.freedesktop.DBus.Properties">
  <method name="Set"><arg type="s"/><arg type="s"/><arg type="v"/></method>
</interface>
<interface name="org.bluez.Device1">
  <method name="Pair"/>
  <method name="CancelPairing"/>
</interface>
</node>"""


class FakeBluez:
    """Just enough of bluetoothd to register an agent and pair two devices."""

    def __init__(self, Gio, GLib):
        self.Gio, self.GLib = Gio, GLib
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        self.agent = None
        self.pairable = False
        self.pairable_changes = []
        self.cancelled = []
        # The agent request bluetoothd makes for the next Pair call, and replies to it.
        self.pair_request = "RequestConfirmation"
        self.replies = []
        self.devices = {
            HEADPHONES: dict(Paired=False, Name="", Icon="audio-headset"),
            STRANGER: dict(Paired=False, Name="Stranger phone", Icon="phone"),
        }
        info = Gio.DBusNodeInfo.new_for_xml(FAKE_XML)
        interfaces = {interface.name: interface for interface in info.interfaces}
        self.bus.register_object("/", interfaces["org.freedesktop.DBus.ObjectManager"], self.method, None, None)
        self.bus.register_object("/org/bluez", interfaces["org.bluez.AgentManager1"], self.method, None, None)
        self.bus.register_object(ADAPTER, interfaces["org.freedesktop.DBus.Properties"], self.method, None, None)
        for address in self.devices:
            self.bus.register_object(device_path(address), interfaces["org.bluez.Device1"], self.method, None, None)
        Gio.bus_own_name_on_connection(self.bus, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, None)

    def objects(self):
        V = self.GLib.Variant
        rows = {ADAPTER: {"org.bluez.Adapter1": {"Pairable": V("b", self.pairable)}}}
        for address, device in self.devices.items():
            rows[device_path(address)] = {"org.bluez.Device1": {
                "Address": V("s", address), "Adapter": V("o", ADAPTER), "Paired": V("b", device["Paired"]),
                "Name": V("s", device["Name"]), "Icon": V("s", device["Icon"]),
            }}
        return V("(a{oa{sa{sv}}})", (rows,))

    def ask(self, address, method="RequestConfirmation", args=None, done=None):
        """Calls the registered agent the way bluetoothd would."""
        owner, path = self.agent
        args = args or self.GLib.Variant("(ou)", (device_path(address), 12345))
        self.bus.call(owner, path, "org.bluez.Agent1", method, args, None,
                      self.Gio.DBusCallFlags.NONE, 10000, None, done or (lambda *_: None), None)

    def method(self, _bus, sender, path, _interface, method, params, invocation):
        if method == "GetManagedObjects":
            invocation.return_value(self.objects())
        elif method == "RegisterAgent":
            self.agent = (sender, params.unpack()[0])
            invocation.return_value(None)
        elif method == "RequestDefaultAgent":
            invocation.return_value(None)
        elif method == "Set":
            _iface, name, value = params.unpack()
            if name == "Pairable":
                self.pairable = value
                self.pairable_changes.append(value)
            invocation.return_value(None)
        elif method == "CancelPairing":
            self.cancelled.append(path)
            invocation.return_value(None)
        elif method == "Pair":
            address = path.rsplit("dev_", 1)[1].replace("_", ":")

            def answered(bus, result, _data):
                try:
                    self.replies.append(bus.call_finish(result).unpack())
                    self.devices[address]["Paired"] = True
                    invocation.return_value(None)
                except self.GLib.Error:
                    invocation.return_dbus_error("org.bluez.Error.AuthenticationRejected", "Rejected")

            args = None if self.pair_request == "RequestConfirmation" else self.GLib.Variant("(o)", (path,))
            self.ask(address, self.pair_request, args, answered)


def inner():
    """Runs inside dbus-run-session, where the session bus stands in for the system bus."""
    import gi  # noqa: F401
    from gi.repository import Gio, GLib

    bluez = FakeBluez(Gio, GLib)
    loop = GLib.MainLoop()
    threading.Thread(target=loop.run, daemon=True).start()
    env = dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=os.environ["DBUS_SESSION_BUS_ADDRESS"])
    ours, theirs = socket.socketpair()
    helper = subprocess.Popen([sys.executable, "-I", "-B", "-c", HELPER.read_text()], stdin=theirs, env=env)
    theirs.close()
    reader = ours.makefile("rb")

    def send(**request):
        ours.sendall(json.dumps(request).encode() + b"\n")
        return json.loads(reader.readline())

    def wait(check, what):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            status = send(action="status")
            if check(status):
                return status
            time.sleep(0.05)
        raise AssertionError(f"timed out waiting for {what}: {status}")

    try:
        wait(lambda status: status["agent"], "the agent to register")
        assert bluez.agent is not None

        # A device the player did not choose is refused without a prompt.
        refused = []
        bluez.ask(STRANGER, done=lambda bus, result, _: refused.append(_error(bus, result, GLib)))
        _until(lambda: refused, "a refusal")
        assert refused == ["org.bluez.Error.Rejected"], refused
        assert send(action="status")["prompt"] is None

        # Only bluetoothd may answer for the agent.
        other = Gio.DBusConnection.new_for_address_sync(
            os.environ["DBUS_SESSION_BUS_ADDRESS"],
            Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        try:
            other.call_sync(bluez.agent[0], bluez.agent[1], "org.bluez.Agent1", "RequestAuthorization",
                            GLib.Variant("(o)", (device_path(HEADPHONES),)), None, Gio.DBusCallFlags.NONE, 3000, None)
            raise AssertionError("a stranger drove the agent")
        except GLib.Error as error:
            assert "Rejected" in error.message, error.message

        # The chosen device shows its code; confirming pairs it.
        assert send(action="pair", id=HEADPHONES) == dict(ok=True)
        assert bluez.pairable is True
        prompt = wait(lambda status: status["prompt"], "a prompt")["prompt"]
        assert prompt["kind"] == "confirm" and prompt["code"] == "012345" and prompt["id"] == HEADPHONES, prompt
        assert "error" in send(action="answer", request=prompt["request"] + 1, accept=True)
        assert send(action="answer", request=prompt["request"], accept=True) == dict(ok=True)
        status = wait(lambda status: status["outcome"], "the pairing outcome")
        assert status["outcome"] == "paired" and bluez.devices[HEADPHONES]["Paired"], status
        assert send(action="disarm") == dict(ok=True)
        assert bluez.pairable is False and bluez.pairable_changes == [True, False], bluez.pairable_changes

        # Declining reports a cancelled pairing and leaves the device unpaired.
        assert send(action="pair", id=STRANGER) == dict(ok=True)
        prompt = wait(lambda status: status["prompt"], "a second prompt")["prompt"]
        assert send(action="answer", request=prompt["request"], accept=False) == dict(ok=True)
        status = wait(lambda status: status["outcome"], "the declined outcome")
        assert status["outcome"] == "declined" and not bluez.devices[STRANGER]["Paired"], status
        send(action="disarm")

        # PIN and passkey prompts take the player's typed code, within limits.
        for method, kind, typed, expected in [("RequestPinCode", "pin", "0000", ("0000",)),
                                              ("RequestPasskey", "passkey", "004321", (4321,))]:
            bluez.pair_request = method
            bluez.replies.clear()
            bluez.devices[STRANGER]["Paired"] = False
            assert send(action="pair", id=STRANGER) == dict(ok=True)
            prompt = wait(lambda status: status["prompt"], "a code prompt")["prompt"]
            assert prompt["kind"] == kind and "code" not in prompt, prompt
            assert "error" in send(action="answer", request=prompt["request"], accept=True, code="1" * 17)
            assert "error" in send(action="answer", request=prompt["request"], accept=True, code="")
            assert send(action="answer", request=prompt["request"], accept=True, code=typed) == dict(ok=True)
            assert wait(lambda status: status["outcome"], "the pairing outcome")["outcome"] == "paired"
            assert bluez.replies == [expected], bluez.replies
            send(action="disarm")

        # Late names and device types reach the game.
        names = send(action="names")["devices"]
        assert names[HEADPHONES] == dict(name="", icon="audio-headset"), names
    finally:
        # Closing the socket is the helper's signal to unregister and exit.
        reader.close()
        ours.close()
        try:
            helper.wait(10)
        except subprocess.TimeoutExpired:
            helper.kill()
            raise
    print("bluetooth agent ok")


def _error(bus, result, GLib):
    try:
        bus.call_finish(result)
        return None
    except GLib.Error as error:
        from gi.repository import Gio
        return Gio.DBusError.get_remote_error(error)


def _until(check, what):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(0.05)
    raise AssertionError(f"timed out waiting for {what}")


class BluetoothAgent(unittest.TestCase):
    def test_pairs_only_the_chosen_device_through_game_prompts(self):
        if not shutil.which("dbus-run-session"):
            self.skipTest("dbus-run-session is not installed")
        if subprocess.run([sys.executable, "-c", "import gi"], capture_output=True).returncode:
            self.skipTest("Python GObject is not installed")
        result = subprocess.run(["dbus-run-session", "--", sys.executable, "-I", __file__, "--inner"],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("bluetooth agent ok", result.stdout)


if __name__ == "__main__":
    if sys.argv[1:] == ["--inner"]:
        inner()
    else:
        unittest.main()
