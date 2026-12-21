#!/usr/bin/env python3
"""Launch the provider's own sign-in and give the tutorial chat Puffin Bay tools."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


SIGN_IN = {
    "codex": ["login"],
    "claude": ["auth", "login"],
    "opencode": ["auth", "login", "--standalone"],
}


def sign_in_status(binary, provider):
    if not binary:
        return "missing"
    commands = {
        "codex": ["login", "status"],
        "claude": ["auth", "status"],
        "opencode": ["auth", "list", "--standalone", "--log-level", "none", "--format", "json"],
    }
    try:
        result = subprocess.run(
            [binary, *commands[provider]], cwd=Path.home(), stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=18, check=False,
        )
        if result.returncode == 1 and provider in {"codex", "claude"}:
            return "signin"
        if result.returncode != 0:
            return "unavailable"
        if provider == "codex":
            return "ready"
        data = json.loads(result.stdout)
        if provider == "claude" and isinstance(data, dict):
            return "ready" if data.get("loggedIn") is True else "signin"
        if provider == "opencode" and isinstance(data, list):
            return "ready" if any(isinstance(row, dict) and row.get("connections") for row in data) else "signin"
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return "unavailable"


def chat_args(provider, work):
    server = str(Path(__file__).resolve().with_name("launch.sh"))
    command = ["/bin/bash", server]
    name = "puffin_lesson"
    if provider == "codex":
        return [
            "-c", f"mcp_servers.{name}.command={json.dumps(command[0])}",
            "-c", f"mcp_servers.{name}.args={json.dumps(command[1:])}",
            "--sandbox", "read-only",
        ]
    if provider == "claude":
        config = {"mcpServers": {name: {"type": "stdio", "command": command[0], "args": command[1:]}}}
        return ["--mcp-config", json.dumps(config)]
    config = {"mcp": {"servers": {name: {"type": "local", "command": command, "codemode": False}}}}
    (work / "opencode.json").write_text(json.dumps(config), encoding="utf-8")
    return ["--standalone"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["status", "signin", "chat"])
    parser.add_argument("provider", choices=SIGN_IN)
    options = parser.parse_args()
    binary = shutil.which(options.provider)
    if options.action == "status":
        print(sign_in_status(binary, options.provider), flush=True)
        return
    if not binary:
        print("Install this agent for your Linux user, then check again in Puffin Bay.")
        return
    if options.action == "signin":
        print("Follow your provider’s sign-in instructions, then return to Puffin Bay.", flush=True)
        subprocess.run([binary, *SIGN_IN[options.provider]], cwd=Path.home(), check=False)
        return

    # The first chat only needs the island. Keep it away from project files
    # and bring in the game connector for this one launch.
    with tempfile.TemporaryDirectory(prefix="puffin-lesson-") as folder:
        work = Path(folder)
        print("Puffin Bay’s tools are connected here. Type or paste a request and send it.", flush=True)
        subprocess.run([binary, *chat_args(options.provider, work)], cwd=work, check=False)


if __name__ == "__main__":
    main()
