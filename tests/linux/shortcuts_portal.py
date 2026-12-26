"""Run inside an isolated Sway seat and session bus with the real portal frontend."""

import os
import subprocess
import time
import unittest

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

NAME = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
API = "org.freedesktop.portal.GlobalShortcuts"


def wait_for(predicate):
    context = GLib.MainContext.default()
    deadline = time.monotonic() + 4
    while not predicate() and time.monotonic() < deadline:
        context.iteration(False)
        time.sleep(.005)
    return predicate()


class Shortcuts(unittest.TestCase):
    def setUp(self):
        if os.environ.get("PUFFIN_SHORTCUTS_QA") != "1":
            self.skipTest("Use a private Sway display and D-Bus session.")
        DBusGMainLoop(set_as_default=True)
        self.bus = dbus.SessionBus(private=True)
        self.addCleanup(self.bus.close)
        desktop = self.bus.get_object(NAME, PATH)
        dbus.Interface(desktop, "org.freedesktop.host.portal.Registry").Register("io.puffinbay.ShortcutsQA", {})
        self.api = dbus.Interface(desktop, API)
        self.responses = {}
        self.edges = []
        self.bus.add_signal_receiver(self.response, "Response", "org.freedesktop.portal.Request",
                                     path_keyword="path")
        self.bus.add_signal_receiver(self.edge, dbus_interface=API, member_keyword="edge")

    def response(self, code, result, path):
        self.responses[path] = (code, result)

    def edge(self, path, ident, timestamp, options, edge):
        self.edges.append((path, ident, edge))

    def request(self, path):
        self.assertTrue(wait_for(lambda: path in self.responses))
        code, result = self.responses.pop(path)
        self.assertEqual(code, 0)
        return result

    def test_press_release_and_session_cleanup(self):
        for attempt in range(2):
            session = self.request(self.api.CreateSession({"session_handle_token": f"dictation{attempt}"}))["session_handle"]
            self.assertEqual(self.request(self.api.ListShortcuts(session, {}))["shortcuts"], [])
            rows = [("hold", {"description": "Voice input", "preferred_trigger": "F9"}),
                    ("denied", {"description": "Reserved", "preferred_trigger": "Escape; exec false"})]
            bound = self.request(self.api.BindShortcuts(session, rows, "", {}))["shortcuts"]
            self.assertEqual([(k, v["trigger_description"]) for k, v in bound], [("hold", "Ctrl+Alt+S")])
            self.assertEqual(self.request(self.api.ListShortcuts(session, {}))["shortcuts"], bound)
            subprocess.run(["wtype", "-M", "ctrl", "-M", "alt", "-P", "s", "-s", "100", "-p", "s"], check=True)
            self.assertTrue(wait_for(lambda: len(self.edges) >= 2), self.edges)
            self.assertEqual(self.edges, [(session, "hold", "Activated"), (session, "hold", "Deactivated")])
            self.edges.clear()
            self.bus.get_object(NAME, session).Close(dbus_interface="org.freedesktop.portal.Session")


if __name__ == "__main__":
    unittest.main()
