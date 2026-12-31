#!/usr/bin/python3
"""Local OpenCode 2.5.1 fixture for Rust Wayland and Godot integration tests.

The parent puts us in fresh user, PID and network namespaces, an empty
environment and an empty temporary folder. The sole network device is lo.
OpenCode and the game share no desktop profile, API account or shell startup.

Use --island for the native tool loop, --island-tabs for concurrent tabs
and a child session, or --island-permission for the handheld approval.
"""

import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread
import time


class Model(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        if self.path != "/v1/chat/completions":
            self.send_error(404)
            return
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        tools = {tool["function"]["name"] for tool in request.get("tools", [])}
        results = [str(m["content"]) for m in request["messages"] if m["role"] == "tool"]
        step = len(results)
        # Title generation uses the same endpoint with no tools.
        read = ("read", {"path": str(Path.cwd() / "local.txt")})
        question = ("question", {"questions": [{
            "question": "Which shade?", "header": "Shade",
            "options": [{"label": "Blue", "description": "Sea"},
                        {"label": "Green", "description": "Trees"}],
        }]})
        if self.server.permission:
            calls = [("read", {"path": str(Path.cwd() / name)}) for name in (".env", ".env.second")]
            if tools and step == len(calls):
                self.server.completed = all("Disposable fixture" in result for result in results)
        elif tools and self.server.tabs:
            text = next(m["content"] for m in request["messages"] if m["role"] == "user")
            if text == "first":
                calls = [("subagent", {"agent": "general", "description": "Read the fixture",
                                       "prompt": "read local.txt"}), question]
                if step == len(calls):
                    self.server.completed = "Blue" in results[-1]
            elif text == "second":
                calls = []
            elif text.endswith("read local.txt"):
                # OpenCode prefixes the child prompt with its own instructions.
                calls = [read]
                if step == len(calls):
                    self.server.child_read = "Blue wave" in results[0]
            else:
                self.send_error(400)
                return
        else:
            calls = [
                ("glob", {"pattern": "*.txt"}), read,
                ("shell", {"command": "pwd"}),
                ("edit", {"path": str(Path.cwd() / "local.txt"),
                          "oldString": "Blue wave", "newString": "Green wave"}),
                question,
            ]
        if tools and step < len(calls):
            name, args = calls[step]
            if name not in tools:
                self.send_error(400)
                return
            answer = {"tool_calls": [{
                "index": 0, "id": f"tool-{step}", "type": "function",
                "function": {"name": name, "arguments": json.dumps(args)},
            }]}
            reason = "tool_calls"
        else:
            if tools and not self.server.tabs and not self.server.permission and step == len(calls):
                # Verify tool effects too. A status can precede a tool error.
                expected = ["local.txt", "Blue wave", str(Path.cwd()), "local.txt", "Blue"]
                self.server.completed = all(text in result for text, result in zip(expected, results))
            answer, reason = {"content": "Done"}, "stop"
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for content, finish in [({"role": "assistant", **answer}, None), ({}, reason)]:
            packet = {
                "id": "chatcmpl-sample", "object": "chat.completion.chunk",
                "created": int(time.time()), "model": "dummy",
                "choices": [{"index": 0, "delta": content, "finish_reason": finish}],
            }
            # Leave time for the consumer to observe the matching phase.
            time.sleep(self.server.delay)
            self.wfile.write(b"data: " + json.dumps(packet).encode() + b"\n\n")
        self.wfile.write(b"data: [DONE]\n\n")


def game_check(mode):
    """Run the chosen scenario in a fresh island and terminal."""
    cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "nooken"
    runtime = cache / "island"
    if not (runtime / ".nooken-runtime").exists():
        raise SystemExit("Prepare the Linux game with bash scripts/launch/linux.sh --prepare.")
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run([
            "/usr/bin/unshare", "--user", "--map-root-user", "--net", "--pid", "--fork",
            "--mount-proc", "--kill-child", "/usr/bin/python3", "-I", "-B", Path(__file__).resolve(),
            Path.home() / ".local/opt/nooken/opencode-2.5.1/opencode",
            cache / "compositor/libnooken_wayland.so",
            Path(os.environ.get("GODOT", Path.home() / ".local/bin/godot")), runtime, mode
        ], check=True, env={}, cwd=folder, timeout=80)


def main():
    base = Path.cwd()
    if os.getpid() != 1 or os.getuid() != 0 or socket.if_nameindex() != [(1, "lo")]:
        raise SystemExit("Run using the ignored opencode_loopback test.")
    if any(base.iterdir()):
        raise SystemExit("Expected an empty disposable test directory.")
    binary, library, tester = map(Path, sys.argv[1:4])
    game = len(sys.argv) > 4
    os.umask(0o077)
    subprocess.run(["/usr/sbin/ip", "link", "set", "lo", "up"], check=True)
    home = base / "home"
    target = home / ".local/opt/nooken/opencode-2.5.1/opencode"
    target.parent.mkdir(parents=True)
    shutil.copyfile(binary, target)
    target.chmod(0o700)
    (home / ".local/bin").mkdir()
    (home / ".local/bin/opencode").symlink_to(target)
    # Exercise the same optional per-user terminal as the player. The
    # disposable home still has no agent settings or authentication.
    foot = binary.parent.parent / "foot"
    if (foot / "launch").is_file():
        (target.parent.parent / "foot").symlink_to(foot, target_is_directory=True)
    for folder in ("run", "project", "config/opencode", "tmp"):
        (base / folder).mkdir(parents=True)
    os.chdir(base / "project")
    Path("local.txt").write_text("Blue wave\n")
    with ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
        server.completed = False
        server.tabs = game and sys.argv[-1] == "--island-tabs"
        server.permission = game and sys.argv[-1] == "--island-permission"
        if server.permission:
            Path(".env").write_text("TEST_NOTE=Disposable fixture\n")
            Path(".env.second").write_text("TEST_NOTE=Disposable fixture too\n")
        server.child_read = False
        server.delay = .72 if game else .26
        provider = {
            "name": "Local fixture", "package": "@ai-sdk/openai-compatible",
            "settings": {"baseURL": f"http://127.0.0.1:{server.server_port}/v1",
                         "apiKey": "fixture"},
            "models": {"dummy": {"name": "Dummy", "limit": {"context": 65536, "output": 4096},
                                  "capabilities": {"tools": True}}},
        }
        plugin = base / "plugin"
        plugin.mkdir()
        # The game must coexist with plugin configuration in this fresh home.
        (plugin / "server.js").write_text("""
import {writeFileSync} from "node:fs"
export default {
  id: "extra",
  setup() { writeFileSync(new URL("./loaded", import.meta.url), "") }
}
""")
        if server.tabs:
            shutil.copyfile(Path(__file__).with_name("opencode_tabs.js"), plugin / "tui.js")
        config = base / "config/opencode/opencode.json"
        config.write_text(json.dumps({
            "plugins": [str(plugin)],
            "providers": {"fixture": provider}, "model": "fixture/dummy",
        }))
        Thread(target=server.serve_forever, daemon=True).start()
        if game:
            command = [tester, "--headless", "--path", sys.argv[4], "--script",
                       "res://qa/opencode_world.gd", "--", "--desktop-lab"]
        else:
            command = [tester, "--ignored", "--nocapture", "--exact",
                       "desktop::agent::tests::opencode_loopback"]
        environment = {
            "HOME": home, "PATH": f"{home}/.local/bin:/usr/bin:/bin",
            "XDG_RUNTIME_DIR": base / "run", "XDG_CONFIG_HOME": base / "config",
            "XDG_DATA_HOME": base / "data", "XDG_STATE_HOME": base / "state",
            "XDG_CACHE_HOME": base / "cache", "TMPDIR": base / "tmp", "LANG": "C.UTF-8",
            "OPENCODE_DISABLE_AUTOUPDATE": "1", "OPENCODE_DISABLE_MODELS_FETCH": "1",
            "OPENCODE_DISABLE_PROJECT_CONFIG": "1", "OPENCODE_TELEMETRY_DISABLED": "1",
            "NOOKEN_COMPOSITOR_LIBRARY": library, "NOOKEN_OPENCODE_EVENTS": "1",
            "NOOKEN_OPENCODE_LOOPBACK": "1", "NOOKEN_OPENCODE_QA": base / "project",
            "NOOKEN_OPENCODE_TABS": "1" if server.tabs else "0",
            "NOOKEN_OPENCODE_PERMISSION": "1" if server.permission else "0",
        }
        if game:
            # The physical desk has its own XDG config directory.
            environment["OPENCODE_CONFIG"] = config
        subprocess.run(command, check=True, timeout=65,
                       stdin=subprocess.DEVNULL, env=environment)
        server.shutdown()
        if not (plugin / "loaded").is_file():
            raise SystemExit("The game plugin displaced another plugin.")
        if server.tabs:
            if not server.child_read or not Path("parallel").is_file():
                raise SystemExit("Expected two same-title busy tabs and a real subagent read.")
        elif not server.permission and Path("local.txt").read_text() != "Green wave\n":
            raise SystemExit("The native app did not edit the synthetic file.")
        if not server.completed:
            raise SystemExit("OpenCode did not return all expected tool results and the selected answer.")


if __name__ == "__main__":
    if sys.argv[1:] in (["--island"], ["--island-tabs"], ["--island-permission"]):
        game_check(sys.argv[1])
    else:
        main()
