"""Run the stdio server against a headless Godot fixture on an isolated island."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest


HERE = Path(__file__).resolve().parent
GODOT = os.environ.get("GODOT", "godot")
RUNTIME = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "puffin/island"


class TestBridge(unittest.TestCase):
    def test_session(self):
        with tempfile.TemporaryDirectory() as temp:
            env = dict(os.environ, PUFFIN_MCP="1", PUFFIN_MCP_TEST_ROOT=temp, XDG_RUNTIME_DIR=temp,
                       PUFFIN_CLIENT_TOKEN="b"*32,
                       XDG_DATA_HOME=temp, XDG_CONFIG_HOME=temp)
            with subprocess.Popen([sys.executable, str(HERE / "server.py")], env=env,
                                  text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as rpc:
                def call(method, params=None):
                    body = {"id": 11, "method": method, "jsonrpc": "2.0", "params": params or {}}
                    rpc.stdin.write(json.dumps(body) + "\n")
                    rpc.stdin.flush()
                    response = json.loads(rpc.stdout.readline())
                    self.assertEqual(response["id"], 11)
                    return response

                def tool(name, **kwargs):
                    result = call("tools/call", {"name": name, "arguments": kwargs})["result"]
                    data = json.loads(result["content"][0]["text"])
                    self.assertEqual(result["isError"], "error" in data)
                    return data

                self.assertEqual(call("initialize", {"protocolVersion":"2025-06-18"})["result"]["protocolVersion"], "2025-06-18")
                self.assertIn("2026-07-28", call("server/discover")["result"]["supportedVersions"])
                tools = call("tools/list")["result"]["tools"]
                self.assertEqual(len(tools), 5)
                self.assertNotIn(env["PUFFIN_CLIENT_TOKEN"], json.dumps(tools))
                meta = {"io.modelcontextprotocol/protocolVersion": "2026-07-28"}
                for method in ("tools/list", "server/discover"):
                    catalog = call(method, {"_meta": meta})["result"]
                    self.assertEqual(catalog["resultType"], "complete")
                    self.assertEqual(catalog["cacheScope"], "private")
                    self.assertGreater(catalog["ttlMs"], 0)
                meta["io.modelcontextprotocol/protocolVersion"] = "1900-01-01"
                self.assertEqual(call("server/discover", {"_meta": meta})["error"]["code"], -32022)
                self.assertEqual(call("tools/call", {"name":"exec"})["error"]["code"], -32602)
                self.assertIn("error", tool("puffin_scene"))
                self.assertIn("error", tool("puffin_place_decor", kind="file", x=0, z=0))
                self.assertIn("error", tool("puffin_move_screen", screen=True, x=0, y=2, z=0))
                cmd = [GODOT, "--headless", "--path", str(RUNTIME), "--script", str(HERE / "fixture.gd")]
                with subprocess.Popen(cmd, env=env) as gd:
                    try:
                        deadline = time.monotonic() + 6.
                        while not list(Path(temp).glob("puffin-mcp-*")):
                            self.assertIsNone(gd.poll())
                            self.assertLess(time.monotonic(), deadline)
                            time.sleep(.05)
                        folder = next(Path(temp).glob("puffin-mcp-*"))
                        self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
                        expired = folder / ("a"*32 + ".req")
                        expired.write_text(json.dumps({"expiry":time.time()-10, "name":"puffin_place_decor",
                                                        "arguments":{"kind":"flowers", "x":0, "z":8}}))
                        scene = tool("puffin_scene")
                        self.assertIn("screens", scene, scene)
                        self.assertEqual(len(scene["screens"]), 1)
                        self.assertNotIn("filename", json.dumps(scene))
                        self.assertNotIn("title", json.dumps(scene))
                        self.assertIn("error", tool("puffin_activity", status="exec rm"))
                        self.assertIn("error", tool("puffin_activity", status="read", _client="b"*32))
                        self.assertIn("error", tool("puffin_activity", status="search", screen=2))
                        self.assertIn("error", tool("puffin_activity", status="read", screen=True))
                        for status in ("search", "carry", "command", "needs_input", "ready", "idle"):
                            reply = tool("puffin_activity", status=status)
                            self.assertEqual(reply, {"sent":True})
                        self.assertEqual(tool("puffin_activity", status="edit", screen=1), {"sent":True})
                        self.assertIn("error", tool("puffin_notify", status="unknown"))
                        self.assertTrue(tool("puffin_notify", status="ready", screen=1)["sent"])
                        self.assertIn("error", tool("puffin_notify", status="failed"))
                        self.assertIn("error", tool("puffin_move_screen", screen=1, x=1, y=.1, z=1))
                        self.assertIn("error", tool("puffin_move_screen", screen=1, x=1, y=2, z=1, yaw=180))
                        self.assertEqual(tool("puffin_move_screen", screen=1, x=1, y=2, z=1)["x"], 1)
                        self.assertEqual(tool("puffin_scene")["screens"][0]["z"], 1)
                        self.assertIn("error", tool("puffin_place_decor", kind="table", x=-4, z=0))
                        placed = tool("puffin_place_decor", kind="flowers", x=0, z=8)
                        self.assertEqual(placed.get("placed"), "flowers", placed)
                    finally:
                        (Path(temp) / "end").touch()
                        gd.wait(timeout=4)
                    self.assertEqual(gd.returncode, 0)
                    self.assertFalse(list(Path(temp).glob("puffin-mcp-*")))


if __name__ == "__main__":
    unittest.main()
