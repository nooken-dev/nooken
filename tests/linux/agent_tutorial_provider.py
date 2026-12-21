#!/usr/bin/python3
"""A provider CLI fixture. Its chat exercises the real local MCP transport."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time


def main():
    fixture = Path(os.environ["PUFFIN_AGENT_TEST_FIXTURE"]).resolve()
    profiles = Path(os.environ["PUFFIN_QA_PROFILES"]).resolve()
    assert fixture.is_relative_to(profiles)
    runtime = Path(os.environ["XDG_RUNTIME_DIR"]).resolve()
    assert runtime.parent == Path("/tmp") and runtime.name.startswith("pb-agent.")
    assert runtime == Path((fixture / "runtime").read_text().strip())
    signed_in = fixture / "signed-in"
    if sys.argv[1:] == ["login", "status"]:
        return 0 if signed_in.is_file() else 1
    if sys.argv[1:] == ["login"]:
        signed_in.touch()
        return 0
    assert signed_in.is_file()
    arguments = dict(arg.split("=", 1) for arg in sys.argv if arg.startswith("mcp_servers.puffin_lesson."))
    command = json.loads(arguments["mcp_servers.puffin_lesson.command"])
    args = json.loads(arguments["mcp_servers.puffin_lesson.args"])
    with subprocess.Popen([command, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as server:
        def rpc(method, params):
            print(json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}),
                  file=server.stdin, flush=True)
            return json.loads(server.stdout.readline())["result"]

        def build(preview):
            reply = rpc("tools/call", {"name": "puffin_build_starter_village", "arguments": {"preview": preview}})
            assert not reply.get("isError"), reply
            return json.loads(reply["content"][0]["text"])

        rpc("initialize", {"protocolVersion": "2025-11-25"})
        preview = build(True)
        assert preview["saved"] is False and preview["pieces"] > 5
        (fixture / "previewed").touch()
        until = time.monotonic() + 20
        while not (fixture / "build").exists():
            assert time.monotonic() < until
            time.sleep(.05)
        assert build(False)["saved"] is True
        (fixture / "saved").touch()
        server.stdin.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
