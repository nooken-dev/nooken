"""Exercise authoring through the stdio MCP and a normal game on an isolated save."""

from contextlib import contextmanager
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import time
import unittest
import zipfile


SERVER = Path(__file__).resolve().parents[3] / "platform/linux/mcp/launch.sh"
KIND = "shared.harbor.bench"
PLUGIN = "example.authoring"


def glb(width):
    positions = struct.pack("<18f", 0, 0, 0, width, 0, 0, 0, 0.7, 0, 0, 0, 0, 0, 0.7, 0, 0, 0, 0.4)
    indices = struct.pack("<6H", *range(6))
    geometry = positions + indices
    value = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
             "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}],
             "buffers": [{"byteLength": len(geometry)}],
             "bufferViews": [{"buffer": 0, "byteLength": len(positions)},
                             {"buffer": 0, "byteOffset": len(positions), "byteLength": len(indices)}],
             "accessors": [{"bufferView": 0, "componentType": 5126, "count": 6, "type": "VEC3",
                            "min": [0, 0, 0], "max": [width, 0.7, 0.4]},
                           {"bufferView": 1, "componentType": 5123, "count": 6, "type": "SCALAR"}]}
    description = json.dumps(value).encode()
    description += b" " * (-len(description) % 4)
    body = (struct.pack("<I4s", len(description), b"JSON") + description
            + struct.pack("<I4s", len(geometry), b"BIN\0") + geometry)
    return struct.pack("<4sII", b"glTF", 2, len(body) + 12) + body


class TestAuthoring(unittest.TestCase):
    def call(self, tool, **arguments):
        request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": "nooken_" + tool, "arguments": arguments}}
        self.rpc.stdin.write(json.dumps(request) + "\n")
        self.rpc.stdin.flush()
        reply = json.loads(self.rpc.stdout.readline())["result"]
        result = json.loads(reply["content"][0]["text"])
        self.assertEqual(reply["isError"], "error" in result)
        return result

    def wait_for(self, read, condition, seconds=12):
        deadline = time.monotonic() + seconds
        while True:
            value = read()
            if condition(value):
                return value
            self.assertIsNone(self.process.poll(), self.log.read_text())
            self.assertLess(time.monotonic(), deadline, (value, self.log.read_text()))
            time.sleep(0.15)

    @contextmanager
    def game(self, root, project):
        runtime = root / "run"
        runtime.mkdir(mode=0o700, exist_ok=True)
        config = root / "qa.toml"
        config.write_text("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = true\n")
        env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime), XDG_DATA_HOME=str(root / "data"),
                   XDG_CONFIG_HOME=str(root / "config"), XDG_STATE_HOME=str(root / "state"),
                   NOOKEN_GAME_CONFIG=str(config), NOOKEN_BUILD_REVISION="authoring-qa")
        env.setdefault("NOOKEN_MCP_BINARY", str(Path(project) / "bin/nooken-mcp"))
        self.game_env = env
        self.log = root / "game.log"
        with self.log.open("w") as log, subprocess.Popen(
            [os.environ.get("GODOT", "godot"), "--headless", "--path", project, "--audio-driver", "Dummy"],
            env=env, stdout=log, stderr=subprocess.STDOUT,
        ) as self.process, subprocess.Popen(
            [SERVER], env=env, text=True,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        ) as self.rpc:
            try:
                yield self.wait_for(lambda: self.call("authoring"), lambda result: "revision" in result)
            finally:
                self.process.terminate()
                self.rpc.terminate()
                self.process.wait(timeout=10)
                self.rpc.wait(timeout=10)
            self.assertNotIn("SCRIPT ERROR", self.log.read_text())

    def write_collection(self, folder, width):
        asset = f"shape-{width}.glb"
        (folder / asset).write_bytes(glb(width))
        manifest = {"api": 1, "id": "harbor", "name": "Harbor collection",
                    "objects": [{"id": "bench", "name": "Bench", "asset": asset},
                                {"id": "figure", "name": "Figure", "asset": asset, "type": "character"}]}
        pending = folder / ".manifest"
        pending.write_text(json.dumps(manifest))
        pending.replace(folder / "collection.json")

    def test_live_authoring_and_reopen(self):
        project = os.environ.get("NOOKEN_TEST_PROJECT", str(Path.home() / ".cache/puffin/island"))
        with tempfile.TemporaryDirectory(prefix="puffin-authoring-qa-") as temp:
            root = Path(temp)
            with self.game(root, project) as info:
                clip_guide = Path(info["playable_character_guide"]).read_text(encoding="utf-8")
                self.assertIn("`carry_walk`", clip_guide)
                self.assertIn("`travel`", clip_guide)
                directory = Path(info["shared_objects"]["directory"])
                staging = directory / ".work"
                folder = directory / "harbor"
                asset = root / "indexed.glb"
                asset.write_bytes(glb(0.8))
                def import_piece(id_, name, kind="model"):
                    return self.call("import_collection", collection="harbor", name="Harbor collection",
                                     objects=[{"id": id_, "name": name, "glb_path": str(asset), "type": kind}])

                collection = import_piece("bench", "Bench")
                self.assertTrue(collection.get("loaded"), collection)
                collection = import_piece("figure", "Figure", "character")
                self.assertTrue(collection.get("loaded"), collection)
                asset.write_bytes(b"bad model")
                self.assertIn("error", import_piece("bench", "Broken bench"))
                read_collection = lambda: self.call("shared_objects", collection="harbor")
                self.assertEqual(read_collection(), collection)
                self.assertNotIn("error", collection)
                catalog = self.call("build_catalog", section=collection["section"])
                self.assertEqual([entry["kind"] for entry in catalog["items"]], [KIND, "shared.harbor.figure"])
                self.assertEqual(catalog["items"][1]["type"], "character")
                for x, z in [(3, 7), (8, 5), (-8, 4), (6, -5)]:
                    placement = {"kind": KIND, "x": x, "z": z}
                    if "error" not in self.call("build", preview=True, **placement):
                        break
                result = self.call("build", **placement)
                self.assertIn("id", result, result)
                original = self.call("objects", kind=KIND)["items"][0]
                asset.write_bytes(glb(1.2))
                updated = import_piece("bench", "Larger bench")
                self.assertTrue(updated.get("loaded"), updated)
                self.assertEqual(len(updated["objects"]), 2)
                self.assertGreater(updated["objects"][0]["size"][0], original["size"][0])
                (folder / "collection.json").write_text("[]")
                self.wait_for(read_collection, lambda value: value.get("loaded") and value.get("error"))
                self.write_collection(folder, 1.6)
                new = self.wait_for(read_collection, lambda value: value["loaded"] and "error" not in value)
                self.assertGreater(new["objects"][0]["size"][0], original["size"][0])
                self.assertEqual(self.call("objects", kind=KIND)["items"][0], original)
                folder.rename(staging)
                self.wait_for(read_collection, lambda value: not value["loaded"])
                self.assertEqual(self.call("build_catalog", section="shared.harbor")["items"], [])
                self.assertEqual(self.call("objects", kind=KIND)["items"][0], original)
                self.exercise_plugins(info)
            with self.game(root, project):
                restored = self.call("objects", kind=KIND)["items"][0]
                self.assertEqual(restored["size"], original["size"])
                self.assertEqual((restored["x"], restored["z"]), (original["x"], original["z"]))
                self.assertFalse(self.call("plugins", id=PLUGIN)["enabled"])
                staging.rename(folder)
                self.wait_for(read_collection, lambda value: value["loaded"] and "error" not in value)

    def exercise_plugins(self, info):
        folder = Path(info["plugins"]["directory"])
        filename = "authoring.zip"
        manifest = {"id": PLUGIN, "name": "Authoring QA", "api": info["plugins"]["api"], "version": "1.0.0",
                    "min_game_version": info["game_version"],
                    "models": [{"id": "shape", "name": "Shape", "asset": "shape.glb"}]}

        def stage():
            with zipfile.ZipFile(folder / filename, "w") as bundle:
                bundle.writestr("plugin.json", json.dumps(manifest))
                bundle.writestr("shape.glb", glb(0.8))
                if "wasm" in manifest:
                    fixture = Path(__file__).resolve().parents[2] / "game/fixtures/plugin_qa.wasm"
                    bundle.write(fixture, manifest["wasm"])

        stage()
        manifest["id"] = PLUGIN + ".terminal"
        stage()
        terminal = [SERVER, "--install-plugin", folder / filename]
        installed = json.loads(subprocess.check_output(terminal, env=self.game_env, text=True))
        self.assertTrue(installed["installed"])
        self.assertFalse(installed["active"])
        self.assertEqual(installed["id"], manifest["id"])
        repeat = json.loads(subprocess.check_output(terminal, env=self.game_env, text=True))
        self.assertEqual(repeat["installed_digest"], installed["digest"])
        self.assertEqual(list(folder.glob("puffin-install-*.zip")), [])
        manifest["id"] = PLUGIN
        stage()
        self.assertIn("error", self.call("install_plugin", filename="../" + filename))
        first = self.call("install_plugin", filename=filename)
        self.assertEqual(first["min_game_version"], info["game_version"])
        self.assertIn("error", self.call("plugins", id=PLUGIN))
        self.assertTrue(self.call("install_plugin", filename=filename, digest=first["digest"], enable=True)["active"])
        manifest.update(version="2.0.0", min_game_version="999.0.0")
        stage()
        blocked = self.call("install_plugin", filename=filename)
        self.assertIn("999.0.0", blocked["error"])
        self.assertNotIn("digest", blocked)
        self.assertTrue(self.call("plugins", id=PLUGIN)["active"])
        self.assertEqual(self.call("plugins", id=PLUGIN)["version"], "1.0.0")
        manifest["min_game_version"] = info["game_version"]
        manifest["version"] = "1.1.0"
        stage()
        second = self.call("install_plugin", filename=filename)
        self.assertIn("error", self.call("install_plugin", filename=filename, digest=first["digest"]))
        self.assertIn("error", self.call("install_plugin", filename=filename, digest=second["digest"]))
        self.assertTrue(self.call("plugins", id=PLUGIN)["active"])
        updated = self.call("install_plugin", filename=filename, digest=second["digest"],
                            replaces=second["installed_digest"], enable=True)
        self.assertTrue(updated["active"])
        self.assertEqual(self.call("plugins", id=PLUGIN)["version"], "1.1.0")
        manifest.update(version="1.2.0", wasm="guest.wasm", permissions=["theme_overrides", "system_metrics"])
        stage()
        third = self.call("install_plugin", filename=filename)
        self.assertEqual(third["permissions"], ["system_metrics"])
        review = self.call("install_plugin", filename=filename, digest=third["digest"],
                           replaces=third["installed_digest"], enable=True)
        self.assertTrue(review["requires_review"])
        self.assertFalse(review["active"])


if __name__ == "__main__":
    unittest.main()
