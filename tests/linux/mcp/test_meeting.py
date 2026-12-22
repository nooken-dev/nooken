"""Drive a real, disposable island over MCP stdio and verify the saved studio."""
import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

from test_sources import HERE, RUNTIME, report
from test_server import SERVER


class TestMeeting(unittest.TestCase):
    def test_prepare(self):
        godot = shutil.which(os.environ.get("GODOT", "godot"))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "agent-tools.toml").write_text("[game.session]\nagent_tools_enabled = true\n")
            env = dict(HOME=tmp, PATH="/usr/bin:/bin", LANG="C.UTF-8", PUFFIN_QA_PROFILES=tmp,
                       XDG_DATA_HOME=tmp, XDG_RUNTIME_DIR=tmp, XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp,
                       PUFFIN_GAME_CONFIG=str(root / "agent-tools.toml"),
                       PUFFIN_MCP_BINARY=str(RUNTIME / "bin/puffin-bay-mcp"))
            (root / "brief.md").write_text("# Shorten the crossing")
            (root / "scope.pdf").write_bytes(report())
            for name, count in [("concept.png", 1), ("demo.mp4", 24)]:
                subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-f", "lavfi", "-i",
                                "color=blue:s=128x96:r=24", "-frames:v", str(count), root / name],
                               check=True, timeout=10, env=env)
            cmd = [godot, "--headless", "--audio-driver", "Dummy", "--path", RUNTIME,
                   "--script", HERE / "test_meeting.gd"]
            log = root / "game.log"
            with log.open("w") as out, subprocess.Popen(cmd, env=env, stdout=out, stderr=out) as game:
                try:
                    for _ in range(240):
                        if (root / "ready").is_file() or game.poll() is not None:
                            break
                        time.sleep(.05)
                    self.assertTrue((root / "ready").is_file(), log.read_text())
                    self.exercise_client(env)
                finally:
                    (root / "done").touch()
                    try:
                        game.wait(5)
                    except subprocess.TimeoutExpired:
                        game.kill()
            self.assertEqual(game.returncode, 0, log.read_text())
            self.assertNotIn("ERROR:", log.read_text())
            replay = subprocess.run(cmd, env=dict(env, READ_BACK="yes"), text=True, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, timeout=20)
            self.assertEqual(replay.returncode, 0, replay.stdout)
            self.assertNotIn("ERROR:", replay.stdout)
            self.assertIn("issues 0", replay.stdout)

    def exercise_client(self, env):
        with subprocess.Popen([str(SERVER)], env=env,
                              text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as rpc:
            def request(method, params=None):
                rpc.stdin.write(json.dumps({"jsonrpc":"2.0", "id":1, "method":method, "params":params or {}}) + "\n")
                rpc.stdin.flush()
                return json.loads(rpc.stdout.readline())["result"]

            def call(tool, error=False, picture=False, **kwargs):
                response = request("tools/call", {"name":"puffin_" + tool, "arguments":kwargs})
                self.assertEqual(response["isError"], error, response["content"][0])
                if picture:
                    image = response["content"][1]
                    self.assertEqual(image["mimeType"], "image/jpeg")
                    self.assertTrue(image["data"].startswith("/9j/"))
                return json.loads(response["content"][0]["text"])

            self.assertIn("prompts", request("initialize")["capabilities"])
            template = request("prompts/list")["prompts"][0]
            prompt = request("prompts/get", {"name":template["name"], "arguments":{"brief":"Review ABC"}})
            self.assertIn("Review ABC", prompt["messages"][0]["content"]["text"])
            names = {spec["name"] for spec in request("tools/list")["tools"]}
            self.assertIn("puffin_prepare_meeting", names)
            box = call("meeting_sources", query="ABC")["containers"][0]
            self.assertEqual(call("objects", area=box["area"], kind="files_drawer")["total"], 1)
            docs = {d["filename"]:d["source"] for d in call("meeting_sources", container=box["container"])["sources"]}
            topic = call("read_source", source=docs["brief.md"])["text"].lstrip("# ")
            heading = call("read_source", source=docs["scope.pdf"], page=1)["text"].strip()
            self.assertIn("Proposal", heading)
            call("read_source", source=docs["demo.mp4"], seconds=.3, picture=True)
            call("read_source", source=docs["concept.png"], picture=True)
            call("prepare_meeting", error=True, topic=topic, slides=[{"title":"Bad", "path":"/etc/passwd"}])
            diagram = [{"type":"rect","x":50,"y":80,"text":topic},
                       {"type":"arrow","x":310,"y":130,"w":140,"h":0},
                       {"type":"diamond","x":470,"y":80,"text":"Pilot?"}]
            plan = dict(topic=topic, video=docs["demo.mp4"], slides=[{"title":heading, "notes":"x"*3000, "photo":docs["concept.png"]},
                                            {"title":"Pilot", "elements":diagram}],
                        elements=diagram, markdown="# " + topic + "\n\n- [ ] Approve pilot")
            other = next(i["id"] for i in call("area")["islands"] if not i["current"])
            pose = call("prepare_meeting", preview=True, island=other, yaw=90, **plan)
            self.assertFalse(pose["saved"])
            self.assertTrue(pose["other_island"])
            self.assertEqual(pose["island"], other)
            self.assertEqual(pose["yaw"], 90)
            call("prepare_meeting", error=True, area=box["area"], island=other, **plan)
            self.assertEqual(call("meetings")["total"], 0)
            result = call("prepare_meeting", **plan, **{k:pose[k] for k in ("island","x","z","yaw")})
            self.assertTrue(result["other_island"])
            self.assertTrue(next(i["current"] for i in call("area")["islands"] if i["home"]))
            ids = result["objects"]
            self.assertEqual(call("objects", area=ids["room"], kind="whiteboard")["items"][0]["id"], ids["board"])
            self.assertEqual(call("meetings")["total"], 4)
            tv = call("meetings", id=ids["display"])
            self.assertEqual(tv["content"]["slides"][0]["title"], heading)
            self.assertNotIn("photo", tv["content"]["slides"][0])
            self.assertTrue(tv["has_video"])
            self.assertNotIn("video", tv["content"])
            call("furnish", area=ids["room"], items=[dict(kind="plant", on=ids["table"], x=-1, z=.2)])
            call("meeting_material", id=ids["board"], content=dict(elements=diagram))
            call("present", id=ids["display"], action="ready")
            self.assertEqual(call("present", id=ids["display"], action="next")["page"], 2)
            call("present", id=ids["display"], action="next", error=True)
            self.assertIn("puffin_upload_artwork", names)
            svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="320" height="160">'
                   '<rect width="320" height="160" fill="orange"/></svg>')
            call("upload_artwork", error=True, svg=svg, data="bad")
            call("upload_artwork", error=True, svg="not an svg")
            art = call("upload_artwork", svg=svg + " " * 240000)
            self.assertEqual(art["width"], 2 * art["height"])
            png = (Path(env["HOME"]) / "concept.png").read_bytes()
            other = call("upload_artwork", data=base64.b64encode(png).decode())["image"]
            slides = [{"image":art["image"], "notes":"Full bleed"}, {"image":other, "fit":"cover", "notes":"x"*3000}]
            call("meeting_material", id=ids["display"], content={"slides":slides})
            tv = call("meetings", id=ids["display"])
            self.assertEqual(tv["content"]["slides"][1]["image"], other)
            workshop = dict(topic="Walkthrough", area=box["area"], layout=[
                dict(key="start", kind="meeting_banner", x=-2, z=-3,
                     content=dict(image=art["image"], width=2.4, height=1.2)),
                dict(key="end", kind="meeting_banner", x=2, z=-3,
                     content=dict(image=other, width=1.6, height=1.2)),
                dict(key="tasks", kind="whiteboard", x=2, z=1, content=dict(infinite=True,
                     elements=[dict(type="check", text="Ship", checked=True, x=-500, y=1900)]))])
            call("prepare_meeting", **workshop, preview=True)
            self.assertEqual(call("meetings")["total"], 4)
            custom = call("prepare_meeting", **workshop)["objects"]
            self.assertEqual(set(custom), {"start", "end", "tasks"})
            self.assertNotIn("display", call("meetings", id=custom["start"]))
            self.assertEqual(call("prepare_meeting", topic="Quiet", area=box["area"], preview=True,
                                  layout=[dict(kind="chair", x=0, z=1)])["pieces"], 1)
            self.assertEqual(call("meetings", id=custom["start"])["width"], 2.4)
            self.assertTrue(call("meetings", id=custom["tasks"])["content"]["elements"][0]["checked"])
            self.assertEqual(call("meetings")["total"], 7)

            def turn_meetings(enabled):
                flag = Path(env["XDG_RUNTIME_DIR"]) / "meetings-toggle"
                pending = flag.with_suffix(".pending")
                pending.write_text("on" if enabled else "off")
                pending.replace(flag)
                for _ in range(100):
                    time.sleep(.05)
                    specs = {spec["name"]: spec for spec in request("tools/list")["tools"]}
                    if ("puffin_prepare_meeting" in specs) == enabled:
                        break
                else:
                    self.fail("Meeting tools did not refresh after toggling the plugin")
                panels = specs["puffin_open_panel"]["inputSchema"]["properties"]["panel"]["enum"]
                self.assertEqual("meetings" in panels, enabled)
                self.assertEqual(bool(request("prompts/list")["prompts"]), enabled)
                self.assertIn("puffin_area", specs)

            turn_meetings(False)
            self.assertIn("Enable Meetings", call("prepare_meeting", error=True, topic="Disabled")["error"])
            self.assertNotIn("whiteboard", {row["kind"] for row in call("build_catalog", section="Studio")["items"]})
            self.assertEqual(call("objects", area=ids["room"], kind="whiteboard")["total"], 1)
            turn_meetings(True)
            self.assertEqual(call("meetings")["total"], 7)
            call("meeting_sources", error=True)
            turn_meetings(False)
            rpc.stdin.close()


if __name__ == "__main__":
    unittest.main()
