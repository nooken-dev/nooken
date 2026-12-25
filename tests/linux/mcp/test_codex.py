"""Exercise the real Codex app-server and Landside MCP in an offline Linux session."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest


HERE = Path(__file__).resolve().parent
SERVER = HERE.parents[2] / "platform/linux/mcp/launch.sh"


class TestCodex(unittest.TestCase):
    def test_weather(self):
        """Both programs run with disposable homes, no account and no network."""
        runtime = Path(os.environ.get("PUFFIN_TEST_PROJECT", Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "puffin/island"))
        godot = shutil.which(os.environ.get("GODOT", "godot"))
        codex = shutil.which("codex")
        self.assertTrue(godot and codex and (runtime / "project.godot").is_file(),
                        "Install Codex and Godot, then run bash scripts/launch/linux.sh --prepare.")
        with tempfile.TemporaryDirectory(prefix="puffin-codex-") as temp:
            root = Path(temp).resolve()
            for directory in ("home", "codex", "runtime", "tmp", "work"):
                (root / directory).mkdir(mode=0o700)
            env = {
                "PATH": "/usr/bin:/bin", "LC_ALL": "C.UTF-8", "HOME": str(root / "home"),
                "CODEX_HOME": str(root / "codex"), "TMPDIR": str(root / "tmp"),
                "XDG_RUNTIME_DIR": str(root / "runtime"), "XDG_CACHE_HOME": str(root / "cache"),
                "GODOT": str(Path(godot).absolute()), "CLI": str(Path(codex).absolute()),
                "ISLAND": str(runtime.resolve()), "PARENT_NS": os.readlink("/proc/self/ns/net"),
                "PUFFIN_MCP_BINARY": str(runtime.resolve() / "bin/puffin-bay-mcp"),
            }
            # A missing namespace capability fails the test. Never retry on the
            # host network. The PID namespace also bounds all child lifetimes.
            subprocess.run([
                "/usr/bin/unshare", "--user", "--map-root-user", "--net", "--pid",
                "--fork", "--mount-proc", "--kill-child", "/usr/bin/python3",
                "-I", "-B", str(Path(__file__).resolve()), "--isolated",
            ], env=env, cwd=root / "work", timeout=40, check=True)


def exercise():
    # Codex must pass the isolated inbox to the stdio adapter. Do not start a
    # model turn, modify project trust, or depend on any user configuration.
    with (Path(os.environ["CODEX_HOME"]) / "config.toml").open("x") as config:
        config.write(f"""check_for_update_on_startup = false
[analytics]
enabled = false
[mcp_servers.puffin]
command = {json.dumps(str(SERVER))}
env_vars = ["XDG_RUNTIME_DIR", "PUFFIN_CLIENT_TOKEN", "PUFFIN_MCP_BINARY"]
""")
    with subprocess.Popen([os.environ["CLI"], "app-server", "--stdio"], text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as codex:
        sequence = 0

        def send(payload):
            codex.stdin.write(json.dumps(payload) + "\n")
            codex.stdin.flush()

        def request(method, **params):
            nonlocal sequence
            sequence += 1
            send({"id": sequence, "method": method, "params": params})
            for line in codex.stdout:
                reply = json.loads(line)
                if "method" in reply:  # startup notifications
                    continue
                assert reply["id"] == sequence and "result" in reply, reply
                return reply["result"]
            raise RuntimeError(f"Codex exited during {method}")

        init = request("initialize", clientInfo={"name": "puffin_test", "version": "1.0.0"},
                       capabilities={"experimentalApi": True, "requestAttestation": False})
        assert init["codexHome"] == os.environ["CODEX_HOME"]
        send({"method": "initialized"})
        session = request("thread/start", cwd=os.getcwd(), ephemeral=True, sandbox="read-only")
        thread = session["thread"]["id"]
        servers = request("mcpServerStatus/list", threadId=thread, serverName="puffin",
                          detail="toolsAndAuthOnly")["data"]
        assert len(servers) == 1 and servers[0]["runtimeStatus"] == "connected", servers
        tools = servers[0]["tools"]
        assert {"puffin_set_weather", "puffin_settings"} <= tools.keys(), tools.keys()

        def check_sky(tool, expected, **arguments):
            result = request("mcpServer/tool/call", threadId=thread, server="puffin",
                             tool=tool, arguments=arguments)
            assert not result.get("isError"), result
            data = json.loads(result["content"][0]["text"])
            actual = data["weather"], data["lighting"]
            assert actual == expected, (tool, actual, expected)

        check_sky("puffin_settings", ("Snow", "Night"))
        check_sky("puffin_set_weather", ("Rain", "Day"), weather="rainy day")
        check_sky("puffin_settings", ("Rain", "Day"))
        request("thread/unsubscribe", threadId=thread)
    assert codex.returncode == 0, "Codex app-server failed to shut down"
    return len(tools)


def isolated():
    if os.getpid() != 1 or os.readlink("/proc/self/ns/net") == os.environ["PARENT_NS"]:
        raise SystemExit("The Codex test requires private PID and network namespaces.")
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    settings = runtime / "agent-tools.toml"
    settings.write_text("[game.session]\nagent_tools_enabled = true\n")
    env = dict(os.environ, PUFFIN_GAME_CONFIG=str(settings), PUFFIN_MCP_TEST_ROOT=str(runtime),
               PUFFIN_MCP_WEATHER_TEST="1", XDG_CONFIG_HOME=str(runtime), XDG_DATA_HOME=str(runtime))
    with subprocess.Popen([env["GODOT"], "--headless", "--path", env["ISLAND"],
                           "--script", str(HERE / "fixture.gd")], env=env) as game:
        try:
            deadline = time.monotonic() + 10
            while not any(runtime.glob("puffin-mcp-*")):
                assert game.poll() is None and time.monotonic() < deadline, "Game fixture startup failed"
                time.sleep(.05)
            count = exercise()
        finally:
            (runtime / "end").touch()
            game.wait(timeout=4)
        assert game.returncode == 0, "The fixture did not apply and save Rain and Day."
        assert not any(runtime.glob("puffin-mcp-*"))
        print(f"Codex discovered {count} tools. Verified Rain and Day on the island and in saved settings.")


if __name__ == "__main__":
    if sys.argv[1:] == ["--isolated"]:
        isolated()
    else:
        unittest.main()
