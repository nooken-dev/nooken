"""Run the stdio server against a headless Godot fixture on an isolated island."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


HERE = Path(__file__).resolve().parent
SERVER = HERE.parents[2] / "platform/linux/mcp/launch.sh"
GODOT = os.environ.get("GODOT", "godot")
RUNTIME = Path(os.environ.get("NOOKEN_TEST_PROJECT", Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "puffin/island"))


class TestBridge(unittest.TestCase):
    def test_session(self):
        with tempfile.TemporaryDirectory() as temp:
            settings = Path(temp) / "agent-tools.toml"
            settings.write_text("[game.session]\nagent_tools_enabled = true\n")
            env = dict(os.environ, NOOKEN_GAME_CONFIG=str(settings), NOOKEN_MCP_TEST_ROOT=temp,
                       XDG_RUNTIME_DIR=temp, NOOKEN_CLIENT_TOKEN="b"*32,
                       XDG_DATA_HOME=temp, XDG_CONFIG_HOME=temp)
            env.setdefault("NOOKEN_MCP_BINARY", str(RUNTIME / "bin/nooken-mcp"))
            env.pop("NOOKEN_MCP_WEATHER_TEST", None)
            with subprocess.Popen([str(SERVER)], env=env,
                                  text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as rpc:
                def call(method, params=None):
                    body = {"id": 11, "method": method, "jsonrpc": "2.0", "params": params or {}}
                    rpc.stdin.write(json.dumps(body) + "\n")
                    rpc.stdin.flush()
                    response = json.loads(rpc.stdout.readline())
                    self.assertEqual(response["id"], 11)
                    return response

                def tool(tool_name, **kwargs):
                    result = call("tools/call", {"name": tool_name, "arguments": kwargs})["result"]
                    data = json.loads(result["content"][0]["text"])
                    self.assertEqual(result["isError"], "error" in data)
                    return data

                welcome = call("initialize", {"protocolVersion":"2025-06-18"})["result"]
                self.assertEqual(welcome["protocolVersion"], "2025-06-18")
                self.assertIn("nooken_clear_area", welcome["instructions"])
                self.assertIn("nooken_despawn", welcome["instructions"])
                self.assertIn("2026-07-28", call("server/discover")["result"]["supportedVersions"])
                tools = call("tools/list")["result"]["tools"]
                names = {t["name"] for t in tools}
                self.assertEqual(len(names), len(tools))
                self.assertTrue({"nooken_scene", "nooken_activity", "nooken_notify",
                                 "nooken_move_screen", "nooken_place_decor", "nooken_settings",
                                 "nooken_set_weather", "nooken_set_lighting", "nooken_set_graphics",
                                 "nooken_set_sound", "nooken_set_wearables", "nooken_radio"} <= names)
                for spec in tools:
                    schema = spec["inputSchema"]
                    self.assertFalse(schema["additionalProperties"], spec["name"])
                    self.assertTrue(set(schema["required"]) <= schema["properties"].keys(), spec["name"])
                self.assertTrue({"nooken_workspace", "nooken_list_apps", "nooken_open_app",
                                 "nooken_ui", "nooken_control", "nooken_app_set",
                                 "nooken_position_window"} <= names)
                self.assertTrue({"nooken_debug_logs", "nooken_debug_metrics", "nooken_debug_window"} <= names)
                self.assertNotIn(env["NOOKEN_CLIENT_TOKEN"], json.dumps(tools))
                destructive = {t["name"] for t in tools if t["annotations"]["destructiveHint"]}
                self.assertTrue({"nooken_despawn", "nooken_clear_area"} <= destructive)
                meta = {"io.modelcontextprotocol/protocolVersion": "2026-07-28"}
                for method in ("tools/list", "server/discover"):
                    catalog = call(method, {"_meta": meta})["result"]
                    self.assertEqual(catalog["resultType"], "complete")
                    self.assertEqual(catalog["cacheScope"], "private")
                    self.assertGreater(catalog["ttlMs"], 0)
                meta["io.modelcontextprotocol/protocolVersion"] = "1900-01-01"
                self.assertEqual(call("server/discover", {"_meta": meta})["error"]["code"], -32022)
                self.assertEqual(call("tools/call", {"name":"exec"})["error"]["code"], -32602)
                self.assertIn("error", tool("nooken_scene"))
                self.assertIn("error", tool("nooken_place_decor", kind="file", x=0, z=0))
                self.assertIn("error", tool("nooken_move_screen", screen=True, x=0, y=2, z=0))
                cmd = [GODOT, "--headless", "--path", str(RUNTIME), "--script", str(HERE / "fixture.gd")]
                with subprocess.Popen(cmd, env=env) as gd:
                    try:
                        deadline = time.monotonic() + 6.
                        while not list(Path(temp).glob("puffin-mcp-*")):
                            self.assertIsNone(gd.poll())
                            self.assertLess(time.monotonic(), deadline)
                            time.sleep(.05)
                        folder = next(Path(temp).glob("puffin-mcp-*"))
                        metrics = tool("nooken_debug_metrics")
                        oversized = tool("nooken_open_app", app="chrome", url="https://example.org/" + "鳥" * 840)
                        self.assertIn("too large", oversized["error"])
                        self.assertEqual(metrics["display_driver"], "headless")
                        self.assertGreaterEqual(metrics["save_revision"], 0)
                        self.assertIn("error", tool("nooken_debug_metrics", raw=True))
                        recent = tool("nooken_debug_logs", query="FIXTURE WINDOW")
                        self.assertFalse(recent["engine_logs_shared"])
                        self.assertEqual([entry["message"] for entry in recent["entries"]],
                                         ["Fixture window opened", "Fixture window resized",
                                          "Fixture window validated"])
                        self.assertFalse(tool("nooken_debug_logs", after=recent["cursor"])["entries"])
                        self.assertFalse(tool("nooken_debug_logs", query="Private engine diagnostic fixture")["entries"])
                        cursor = recent["cursor"].split(":")[0] + ":0"
                        first = tool("nooken_debug_logs", after=cursor, source="game", limit=1)
                        self.assertTrue(first["more"])
                        self.assertEqual(first["entries"][0]["message"], "Fixture window opened")
                        rest = tool("nooken_debug_logs", after=first["cursor"], query="resized")
                        self.assertEqual([entry["message"] for entry in rest["entries"]],
                                         ["Fixture window resized"])
                        self.assertFalse(rest["more"])
                        restart = tool("nooken_debug_logs", after="0"*16 + ":99999", limit=1)
                        self.assertTrue(restart["cursor_reset"])
                        self.assertIn("error", tool("nooken_debug_logs", source="engine"))
                        self.assertIn("error", tool("nooken_debug_logs", source="terminal"))
                        self.assertIn("error", tool("nooken_debug_window", app="Calculator"))
                        self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
                        expired = folder / ("a"*32 + ".req")
                        expired.write_text(json.dumps({"expiry":time.time()-10, "name":"nooken_place_decor",
                                                        "arguments":{"kind":"flowers", "x":0, "z":8}}))
                        scene = tool("nooken_scene")
                        self.assertIn("screens", scene, scene)
                        self.assertEqual(len(scene["screens"]), 1)
                        self.assertNotIn("filename", json.dumps(scene))
                        self.assertNotIn("title", json.dumps(scene))
                        self.assertEqual(scene["weather"], "Clear")
                        defaults = tool("nooken_settings")
                        self.assertEqual(defaults["lighting"], "Day")
                        self.assertEqual(defaults["graphics"]["quality"], "High")
                        self.assertEqual(defaults["sound"]["switch"], "Off")
                        self.assertEqual(defaults["sound"]["music"], 42)
                        self.assertIn("Rain", defaults["choices"]["weather"])
                        self.assertNotIn("outfit", defaults)
                        self.assertNotIn("outfit", defaults["choices"])
                        self.assertIn("error", tool("nooken_set_weather", weather=True))
                        self.assertIn("error", tool("nooken_set_weather", weather="x"*500))
                        self.assertIn("error", tool("nooken_set_weather", weather="rain", lighting="mist"))
                        self.assertEqual(tool("nooken_scene")["weather"], "Clear")
                        self.assertEqual(tool("nooken_set_weather", weather="RaInY")["weather"], "Rain")
                        self.assertEqual(tool("nooken_set_lighting", lighting="local")["lighting"], "Local time")
                        self.assertEqual(tool("nooken_set_weather", weather="snow", lighting="night")["weather"], "Snow")
                        self.assertEqual(tool("nooken_scene")["lighting"], "Night")
                        day = tool("nooken_set_weather", weather="Rainy day")
                        self.assertEqual((day["weather"], day["lighting"]), ("Rain", "Day"))
                        self.assertIn("error", tool("nooken_set_graphics", wildlife=1))
                        self.assertIn("error", tool("nooken_set_graphics", fps="on"))
                        self.assertIn("error", tool("nooken_set_graphics"))
                        # The new UI labels accept commands without changing legacy readbacks.
                        low = tool("nooken_set_graphics", quality="Low", app_theme="System")
                        self.assertEqual((low["quality"], low["app_theme"]), ("Light", "Default"))
                        graphics = tool("nooken_set_graphics", quality="balanced", focus=True,
                                        wildlife=False, fps=True, vsync=False)
                        self.assertEqual(graphics["quality"], "Balanced")
                        self.assertFalse(graphics["distance_blur_active"])
                        self.assertTrue(graphics["fps"])
                        self.assertIn("error", tool("nooken_set_sound", effects=52.3))
                        self.assertIn("error", tool("nooken_set_sound", master=False))
                        self.assertIn("error", tool("nooken_set_sound", ambience=-1))
                        self.assertIn("error", tool("nooken_set_sound", footsteps=101))
                        self.assertIn("error", tool("nooken_set_sound", key_level=8))
                        self.assertIn("error", tool("nooken_set_sound", switch="felt"))
                        levels = tool("nooken_set_sound", master=82, footsteps=44, effects=76, ambience=25,
                                      directional=False)
                        self.assertEqual((levels["master"], levels["footsteps"]), (82, 44))
                        self.assertIn("error", tool("nooken_set_wearables", hat="Sun hat"))
                        self.assertTrue(tool("nooken_set_wearables", visor=True)["visor"])
                        self.assertIn("error", tool("nooken_radio", station="jazz", track="fog"))
                        tune = tool("nooken_radio", station="jazz", track="low_tide",
                                    play_at_work=True, separate=True)
                        self.assertEqual((tune["station"], tune["track"]), ("jazz", "low_tide"))
                        self.assertEqual(tool("nooken_radio", action="next")["track"], "lanterns")
                        self.assertTrue(tool("nooken_radio", action="pause")["paused"])
                        deadline = time.monotonic() + 2
                        while not tool("nooken_settings")["radio"]["ready"]:
                            self.assertLess(time.monotonic(), deadline, "radio did not load the song")
                        self.assertTrue(tool("nooken_radio", position=1.5)["paused"])
                        settings = tool("nooken_settings")
                        self.assertEqual(settings["radio"]["track"], "lanterns")
                        self.assertEqual(settings["sound"]["ambience"], 25)
                        self.assertEqual(settings["sound"]["master"], 82)
                        self.assertNotIn("token", json.dumps(settings))
                        self.assertNotIn("where", json.dumps(settings))
                        self.assertIn("error", tool("nooken_activity", status="exec rm"))
                        self.assertIn("error", tool("nooken_activity", status="read", _client="b"*32))
                        self.assertIn("error", tool("nooken_activity", status="search", screen=2))
                        self.assertIn("error", tool("nooken_activity", status="read", screen=True))
                        self.assertIn("error", tool("nooken_activity", status="read", browser="a"*24))
                        self.assertIn("error", tool("nooken_activity", status="web", browser="!"*24))
                        self.assertIn("error", tool("nooken_activity", status="web", browser="b"*24))
                        self.assertTrue(tool("nooken_activity", status="web", browser="a"*24)["sent"])
                        self.assertTrue(tool("nooken_activity", status="read", source="c"*24)["sent"])
                        self.assertIn("error", tool("nooken_confirm", prompt=" ", screen=1))
                        self.assertIn("error", tool("nooken_confirm", prompt="Proceed?", screen=2))
                        self.assertIn("error", tool("nooken_confirm", prompt="Proceed?", request="d"*32))
                        pending = tool("nooken_confirm", prompt="Use teal paint?")
                        self.assertEqual(pending["state"], "pending")
                        self.assertEqual(tool("nooken_confirm", request=pending["request"]), pending)
                        self.assertIn("error", tool("nooken_confirm", request=pending["request"], state="accepted"))
                        for status in ("search", "carry", "command", "needs_input", "ready", "idle"):
                            reply = tool("nooken_activity", status=status)
                            self.assertEqual(reply, {"sent":True})
                        self.assertEqual(tool("nooken_activity", status="edit", screen=1), {"sent":True})
                        self.assertIn("error", tool("nooken_notify", status="unknown"))
                        self.assertTrue(tool("nooken_notify", status="ready", screen=1)["sent"])
                        self.assertIn("error", tool("nooken_notify", status="failed"))
                        self.assertIn("error", tool("nooken_move_screen", screen=1, x=1, y=.1, z=1))
                        self.assertIn("error", tool("nooken_move_screen", screen=1, x=1, y=2, z=1, yaw=180))
                        for angle in ({"pitch": 21}, {"pitch": -21}, {"roll": 1}):
                            self.assertIn("error", tool("nooken_move_screen", screen=1, x=1, y=2, z=1, **angle))
                        for tilt in (20, -20):
                            moved = tool("nooken_move_screen", screen=1, x=1, y=2, z=1, pitch=tilt, roll=0)
                            self.assertAlmostEqual(moved["pitch"], tilt, places=4)
                            self.assertEqual(moved["roll"], 0)
                        self.assertEqual(tool("nooken_move_screen", screen=1, x=1, y=2, z=1)["x"], 1)
                        self.assertEqual(tool("nooken_scene")["screens"][0]["z"], 1)
                        self.assertIn("error", tool("nooken_place_decor", kind="table", x=-4, z=0))
                        placed = tool("nooken_place_decor", kind="flowers", x=0, z=8)
                        self.assertEqual(placed.get("placed"), "flowers", placed)
                        if "nooken_area" in names:
                            self.assertTrue(tool("nooken_area")["can_undo"])
                            catalog = tool("nooken_build_catalog", section="Homes", limit=2)
                            self.assertTrue(all(row["section"] == "Homes" for row in catalog["items"]))
                            self.assertIn("items", tool("nooken_inventory"))
                            houses = tool("nooken_objects", kind="house")
                            self.assertTrue(all(len(row["id"]) == 24 for row in houses["items"]))
                            self.assertTrue(tool("nooken_history", action="undo")["can_redo"])
                            self.assertTrue(tool("nooken_history", action="redo")["can_undo"])
                            area = tool("nooken_area")["area"]
                            self.assertIn(placed["id"], {row["id"] for row in tool("nooken_scene")["decor"]})
                            self.assertIn("error", tool("nooken_clear_area"))
                            self.assertIn("error", tool("nooken_clear_area", area=area, preview=1))
                            self.assertFalse(tool("nooken_despawn", id=placed["id"], preview=True)["saved"])
                            self.assertEqual(tool("nooken_despawn", id=placed["id"])["by_kind"], {"flowers": 1})
                            self.assertIn("error", tool("nooken_despawn", id=placed["id"]))
                            self.assertTrue(tool("nooken_history", action="undo")["can_redo"])
                            preview = tool("nooken_clear_area", area=area, kind="flowers", preview=True)
                            removed = tool("nooken_clear_area", area=area, kind="flowers")
                            self.assertGreater(removed["pieces"], 1)
                            self.assertEqual(removed, {**preview, "saved": True})
                            self.assertEqual(tool("nooken_objects", kind="flowers")["total"], 0)
                            self.assertTrue(tool("nooken_history", action="undo")["can_redo"])
                    finally:
                        (Path(temp) / "end").touch()
                        gd.wait(timeout=4)
                    self.assertEqual(gd.returncode, 0)
                    self.assertFalse(list(Path(temp).glob("puffin-mcp-*")))


if __name__ == "__main__":
    unittest.main()
