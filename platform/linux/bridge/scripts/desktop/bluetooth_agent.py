"""A BlueZ pairing agent on the system bus, tied to Godot's socket.

Only a device the player chose in Settings can pair. Every other request is
rejected. Codes and PINs pass through the game, never through this helper's
arguments or logs. The agent stays registered while the socket is open.
"""

import json
import re
import sys

from gi.repository import Gio, GLib

BLUEZ = "org.bluez"
AGENT = "/org/puffinbay/bluetooth/agent"
XML = """<node><interface name="org.bluez.Agent1">
  <method name="Release"/>
  <method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
  <method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
  <method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
  <method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
  <method name="RequestAuthorization"><arg type="o" direction="in"/></method>
  <method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Cancel"/>
</interface></node>"""
REJECTED = "org.bluez.Error.Rejected"
CANCELED = "org.bluez.Error.Canceled"
# A prompt left unanswered is refused, so BlueZ never waits on a closed page.
PROMPT_SECONDS = 60
# BlueZ's own Pair call waits this long, so there is time to read or type a code.
PAIR_MILLISECONDS = 90000
# A pairing attempt cannot leave the adapter pairable or armed for longer.
ARM_SECONDS = 120
ADDRESS = re.compile(r"^[0-9A-F]{2}(:[0-9A-F]{2}){5}$")
DEVICE_PATH = re.compile(r"/dev_([0-9A-F]{2}(?:_[0-9A-F]{2}){5})$")
LIMIT = 512


def address_of(path):
    match = DEVICE_PATH.search(path)
    return match.group(1).replace("_", ":") if match else None


class Agent:
    def __init__(self, bus):
        self.bus = bus
        self.owner = None
        self.registered = False
        self.armed = None
        self.adapter = None
        self.device = None
        self.restore_pairable = None
        self.arm_timer = 0
        self.prompt = None
        self.invocation = None
        self.prompt_timer = 0
        self.serial = 0
        self.declined = False
        self.attempt = 0
        self.outcome = None
        self.reason = ""
        info = Gio.DBusNodeInfo.new_for_xml(XML)
        bus.register_object(AGENT, info.interfaces[0], self.method, None, None)
        Gio.bus_watch_name_on_connection(bus, BLUEZ, Gio.BusNameWatcherFlags.NONE, self.appeared, self.vanished)
        # Register before the first request rather than on the first loop turn.
        try:
            owner = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                  "GetNameOwner", GLib.Variant("(s)", (BLUEZ,)), GLib.VariantType.new("(s)"),
                                  Gio.DBusCallFlags.NONE, 3000, None).unpack()[0]
            self.appeared(bus, BLUEZ, owner)
        except GLib.Error:
            pass

    # BlueZ ------------------------------------------------------------------

    def call(self, path, interface, method, args, reply=None, timeout=3000):
        return self.bus.call_sync(
            BLUEZ, path, interface, method, args,
            GLib.VariantType.new(reply) if reply else None,
            Gio.DBusCallFlags.NO_AUTO_START, timeout, None,
        )

    def appeared(self, _bus, _name, owner):
        if self.registered and owner == self.owner:
            return
        self.owner = owner
        try:
            self.call("/org/bluez", "org.bluez.AgentManager1", "RegisterAgent",
                      GLib.Variant("(os)", (AGENT, "KeyboardDisplay")))
        except GLib.Error as error:
            # A previous helper instance on this connection may still hold it.
            if "AlreadyExists" not in error.message:
                return
        try:
            self.call("/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent",
                      GLib.Variant("(o)", (AGENT,)))
            self.registered = True
        except GLib.Error:
            self.registered = False

    def vanished(self, *_):
        self.owner = None
        self.registered = False
        self.close_prompt(None)
        self.armed = None
        self.adapter = None
        self.device = None
        self.restore_pairable = None
        self.outcome = self.outcome or "failed"

    def objects(self):
        reply = self.call("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", None, "(a{oa{sa{sv}}})")
        return reply.unpack()[0]

    def set_pairable(self, adapter, value):
        self.call(adapter, "org.freedesktop.DBus.Properties", "Set",
                  GLib.Variant("(ssv)", ("org.bluez.Adapter1", "Pairable", GLib.Variant("b", value))))

    # Requests from Godot -----------------------------------------------------

    def status(self):
        return dict(agent=self.registered, prompt=self.prompt, declined=self.declined,
                    outcome=self.outcome, reason=self.reason)

    def pair(self, address):
        """Arms the agent for one chosen device and asks BlueZ to bond with it."""
        armed = self.arm(address)
        if "error" in armed:
            return armed
        self.attempt += 1
        attempt = self.attempt
        self.outcome = None
        self.reason = ""
        self.bus.call(BLUEZ, self.device, "org.bluez.Device1", "Pair", None, None,
                      Gio.DBusCallFlags.NO_AUTO_START, PAIR_MILLISECONDS, None, self.paired, attempt)
        return dict(ok=True)

    def paired(self, bus, result, attempt):
        reason = ""
        try:
            bus.call_finish(result)
        except GLib.Error as error:
            reason = (Gio.DBusError.get_remote_error(error) or "").rsplit(".", 1)[-1]
        if attempt != self.attempt:
            return
        self.reason = reason
        if not reason or reason == "AlreadyExists":
            self.outcome = "paired"
        elif self.declined:
            self.outcome = "declined"
        else:
            self.outcome = "failed"
        self.close_prompt(None)

    def arm(self, address):
        if not isinstance(address, str) or not ADDRESS.match(address):
            return dict(error="Choose a Bluetooth device.")
        if not self.registered:
            return dict(error="The Bluetooth pairing service is not ready.")
        self.disarm()
        for path, interfaces in self.objects().items():
            device = interfaces.get("org.bluez.Device1")
            if device and device.get("Address", "").upper() == address:
                if device.get("Paired", False):
                    return dict(error="This device changed. Scan again and select it.")
                self.adapter = device.get("Adapter")
                self.device = path
                break
        else:
            return dict(error="This device changed. Scan again and select it.")
        try:
            adapter = self.objects().get(self.adapter, {}).get("org.bluez.Adapter1", {})
            if not adapter.get("Pairable", False):
                self.set_pairable(self.adapter, True)
                self.restore_pairable = False
        except GLib.Error:
            self.adapter = None
            return dict(error="Bluetooth could not get ready to pair.")
        self.armed = address
        self.declined = False
        self.arm_timer = GLib.timeout_add_seconds(ARM_SECONDS, self.expire)
        return dict(ok=True)

    def expire(self):
        self.arm_timer = 0
        self.disarm()
        return False

    def disarm(self):
        if self.arm_timer:
            GLib.source_remove(self.arm_timer)
            self.arm_timer = 0
        self.close_prompt(CANCELED)
        if self.adapter and self.restore_pairable is not None:
            try:
                self.set_pairable(self.adapter, self.restore_pairable)
            except GLib.Error:
                pass
        if self.armed and self.outcome is None and self.device:
            self.cancel_pairing(self.armed)
        self.armed = None
        self.adapter = None
        self.device = None
        self.restore_pairable = None
        return dict(ok=True)

    def answer(self, args):
        prompt = self.prompt
        if not prompt or args.get("request") != prompt["request"]:
            return dict(error="This pairing request has already closed.")
        accept = args.get("accept") is True
        code = args.get("code")
        invocation = self.invocation
        if not accept:
            self.declined = True
            self.close_prompt(REJECTED)
            self.cancel_pairing(prompt["id"])
            return dict(ok=True)
        if prompt["kind"] == "pin":
            if not isinstance(code, str) or not 1 <= len(code) <= 16 or not code.isascii() or not code.isprintable():
                return dict(error="Enter the PIN shown on or supplied with the device.")
            reply = GLib.Variant("(s)", (code,))
        elif prompt["kind"] == "passkey":
            if not isinstance(code, str) or not code.isdigit() or len(code) > 6:
                return dict(error="Enter the 6-digit code shown on the device.")
            reply = GLib.Variant("(u)", (int(code),))
        elif prompt["kind"] == "confirm":
            reply = None
        else:
            return dict(error="This pairing request has already closed.")
        self.invocation = None
        self.close_prompt(None)
        if invocation:
            invocation.return_value(reply)
        return dict(ok=True)

    def cancel_pairing(self, address):
        for path, interfaces in self.objects().items():
            if interfaces.get("org.bluez.Device1", {}).get("Address", "").upper() == address:
                try:
                    self.call(path, "org.bluez.Device1", "CancelPairing", None)
                except GLib.Error:
                    pass

    def names(self):
        rows = {}
        for _path, interfaces in self.objects().items():
            device = interfaces.get("org.bluez.Device1")
            if not device or len(rows) >= LIMIT:
                continue
            address = device.get("Address", "").upper()
            if ADDRESS.match(address):
                rows[address] = dict(name=device.get("Name", ""), icon=device.get("Icon", ""))
        return dict(devices=rows)

    # Agent1 ------------------------------------------------------------------

    def open_prompt(self, kind, address, code, invocation):
        self.close_prompt(CANCELED)
        self.serial += 1
        self.prompt = dict(request=self.serial, kind=kind, id=address)
        if code is not None:
            self.prompt["code"] = code
        self.invocation = invocation
        self.prompt_timer = GLib.timeout_add_seconds(PROMPT_SECONDS, self.timeout)

    def close_prompt(self, error):
        if self.prompt_timer:
            GLib.source_remove(self.prompt_timer)
            self.prompt_timer = 0
        if self.invocation and error:
            self.invocation.return_dbus_error(error, "Pairing was not confirmed in Puffin Bay.")
        self.invocation = None
        self.prompt = None

    def timeout(self):
        self.prompt_timer = 0
        self.close_prompt(CANCELED)
        return False

    def method(self, _bus, sender, _path, _interface, method, params, invocation):
        # Only bluetoothd may drive the agent. Any other caller is refused.
        if not self.owner or sender != self.owner:
            invocation.return_dbus_error(REJECTED, "Only BlueZ may use this agent.")
            return
        if method == "Release":
            self.registered = False
            self.close_prompt(None)
            invocation.return_value(None)
            return
        if method == "Cancel":
            # BlueZ no longer expects an answer to the open request.
            self.invocation = None
            self.close_prompt(None)
            invocation.return_value(None)
            return
        args = params.unpack()
        address = address_of(args[0])
        if not address or address != self.armed:
            invocation.return_dbus_error(REJECTED, "Pairing was not started in Puffin Bay.")
            return
        if method == "RequestConfirmation":
            self.open_prompt("confirm", address, "%06d" % args[1], invocation)
        elif method == "RequestPinCode":
            self.open_prompt("pin", address, None, invocation)
        elif method == "RequestPasskey":
            self.open_prompt("passkey", address, None, invocation)
        elif method == "DisplayPasskey":
            self.open_prompt("display", address, "%06d" % args[1], None)
            invocation.return_value(None)
        elif method == "DisplayPinCode":
            self.open_prompt("display", address, args[1][:16], None)
            invocation.return_value(None)
        elif method in ("RequestAuthorization", "AuthorizeService"):
            # Just Works and service access for the device the player chose.
            invocation.return_value(None)
        else:
            invocation.return_dbus_error(REJECTED, "Unsupported request.")


class Host:
    def __init__(self):
        self.loop = GLib.MainLoop()
        self.output = open(0, "w", closefd=False)
        self.agent = Agent(Gio.bus_get_sync(Gio.BusType.SYSTEM))

    def reply(self, result):
        print(json.dumps(result), file=self.output, flush=True)

    def handle(self, args):
        action = args.get("action")
        if action == "status":
            return self.agent.status()
        if action == "pair":
            return self.agent.pair(args.get("id"))
        if action == "disarm":
            return self.agent.disarm()
        if action == "answer":
            return self.agent.answer(args)
        if action == "names":
            return self.agent.names()
        return dict(error="Unknown Bluetooth agent request.")

    def read(self, *_):
        line = sys.stdin.buffer.readline(4096)
        if not line:
            self.agent.disarm()
            self.loop.quit()
            return False
        try:
            args = json.loads(line)
            if not isinstance(args, dict):
                raise ValueError
            self.reply(self.handle(args))
        except (GLib.Error, ValueError, TypeError, KeyError):
            self.reply(dict(error="The Bluetooth pairing service did not respond."))
        return True

    def run(self):
        GLib.io_add_watch(0, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.read)
        self.loop.run()


if __name__ == "__main__":
    Host().run()
