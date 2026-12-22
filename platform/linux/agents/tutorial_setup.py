#!/usr/bin/env python3
"""Launch the provider's own sign-in and give the tutorial chat Puffin Bay tools."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import select
import subprocess
import tempfile
import time


_spec = importlib.util.spec_from_file_location("agent_install", Path(__file__).with_name("agent_install.py"))
installer = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(installer)


SIGN_IN = {
    "codex": ["login"],
    "claude": ["auth", "login"],
    "opencode": ["auth", "login", "--standalone"],
    "gemini": [],
    "copilot": ["login"],
    "cursor": ["login"],
}


def copilot_status(binary):
    # The Copilot SDK queries this RPC before opening a model session.
    request = b'{"jsonrpc":"2.0","id":1,"method":"auth.getStatus","params":{}}'
    framed = f"Content-Length: {len(request)}\r\n\r\n".encode() + request
    reply = subprocess.run([binary, "--server", "--stdio", "--log-level", "error"],
                           input=framed, capture_output=True, timeout=18, check=False)
    _, sep, body = reply.stdout.partition(b"\r\n\r\n")
    if reply.returncode or not sep:
        return "unavailable"
    authenticated = json.loads(body).get("result", {}).get("isAuthenticated")
    return "ready" if authenticated is True else "signin" if authenticated is False else "unavailable"


def gemini_status(binary):
    # ACP checks account setup when it creates a session. It sends no prompt.
    with tempfile.TemporaryDirectory(prefix="puffin-gemini-check-") as work:
        proc = subprocess.Popen([binary, "--acp"], cwd=work, stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        deadline = time.monotonic() + 18
        pending = b""

        def request(number, method, params):
            nonlocal pending
            payload = {"jsonrpc": "2.0", "id": number, "method": method, "params": params}
            proc.stdin.write(json.dumps(payload).encode() + b"\n")
            proc.stdin.flush()
            while time.monotonic() < deadline:
                if b"\n" not in pending:
                    ready, _, _ = select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))
                    block = os.read(proc.stdout.fileno(), 16384) if ready else b""
                    if not block or len(pending) > 65536:
                        break
                    pending += block
                    continue
                line, pending = pending.split(b"\n", 1)
                reply = json.loads(line)
                if reply.get("id") == number:
                    return reply
            return {}

        try:
            init = request(1, "initialize", {"protocolVersion": 1, "clientCapabilities": {}})
            if not init.get("result"):
                return "unavailable"
            reply = request(2, "session/new", {"cwd": work, "mcpServers": []})
            if reply.get("result", {}).get("sessionId"):
                return "ready"
            error = reply.get("error", {})
            if error.get("code") == -32000:
                return "signin"
            return "unavailable"
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            proc.stdin.close()
            proc.stdout.close()


def sign_in_status(binary, provider):
    if not binary:
        return "missing"
    commands = {
        "codex": ["login", "status"],
        "claude": ["auth", "status"],
        "opencode": ["auth", "list", "--standalone", "--log-level", "none", "--format", "json"],
        "cursor": ["status", "--format", "json"],
    }
    try:
        if provider == "copilot":
            return copilot_status(binary)
        if provider == "gemini":
            return gemini_status(binary)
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
        if provider == "cursor" and isinstance(data, dict):
            return "ready" if data.get("isAuthenticated") is True else "signin"
        if provider == "opencode" and isinstance(data, list):
            return "ready" if any(isinstance(row, dict) and row.get("connections") for row in data) else "signin"
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return "unavailable"


def chat_args(provider, work):
    server = str(Path(__file__).resolve().parents[1] / "mcp/launch.sh")
    command = ["/bin/bash", server]
    name = "puffin_lesson"
    if provider == "codex":
        return [
            "-c", f"mcp_servers.{name}.command={json.dumps(command[0])}",
            "-c", f"mcp_servers.{name}.args={json.dumps(command[1:])}",
            "--sandbox", "read-only",
        ]
    if provider in {"claude", "gemini", "copilot", "cursor"}:
        settings = {"command": command[0], "args": command[1:]}
        if provider in {"claude", "copilot"}:
            settings["type"] = "stdio" if provider == "claude" else "local"
            if provider == "copilot":
                settings["tools"] = ["*"]
            config = json.dumps({"mcpServers": {name: settings}})
            return ["--mcp-config", config] if provider == "claude" else ["--additional-mcp-config=" + config]
        folder = work / (".gemini" if provider == "gemini" else ".cursor")
        folder.mkdir()
        filename = "settings.json" if provider == "gemini" else "mcp.json"
        (folder / filename).write_text(json.dumps({"mcpServers": {name: settings}}), encoding="utf-8")
        return []
    config = {"mcp": {"servers": {name: {"type": "local", "command": command, "codemode": False}}}}
    (work / "opencode.json").write_text(json.dumps(config), encoding="utf-8")
    return ["--standalone"]


def report(state, message=""):
    try:
        print(json.dumps({"state": state, "message": message}), flush=True)
    except BrokenPipeError:
        # A player can leave the tutorial after requesting an install.
        pass


def t3_setup(action, home):
    launcher = home / ".local/bin/puffin-t3"
    if action == "install" and not os.access(launcher, os.X_OK):
        report("installing")
        script = Path(__file__).resolve().parents[1] / "install-t3.sh"
        try:
            subprocess.run(["/bin/bash", script], check=True, timeout=300,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            report("install_failed", "Couldn’t install T3 Code. Check your connection and try again.")
            return
    report("signin" if os.access(launcher, os.X_OK) else "missing")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["status", "install", "signin", "chat"])
    parser.add_argument("provider", choices=(*SIGN_IN, "t3"))
    options = parser.parse_args()
    home = Path.home()
    if options.provider == "t3":
        t3_setup(options.action, home)
        return
    binary = installer.find_agent(home, options.provider)
    if options.action == "status":
        report(sign_in_status(binary, options.provider))
        return
    if options.action == "install":
        os.umask(0o077)
        try:
            installer.install_agents([options.provider], home, report)
        except installer.InstallError as error:
            report("install_failed", str(error))
            return
        except (OSError, subprocess.SubprocessError, ValueError):
            report("install_failed", "Couldn’t finish the download or installation. Check your connection and try again.")
            return
        binary = installer.find_agent(home, options.provider)
        report(sign_in_status(binary, options.provider) if binary else "install_failed")
        return
    if not binary:
        print("Install this agent for your Linux user, then check again in Puffin Bay.")
        return
    # The first chat only needs the island. Keep it away from project files
    # and bring in the game connector for this one launch.
    with tempfile.TemporaryDirectory(prefix="puffin-lesson-") as folder:
        work = Path(folder)
        if options.action == "signin":
            print("Follow your provider’s sign-in instructions, then return to Puffin Bay.", flush=True)
            subprocess.run([binary, *SIGN_IN[options.provider]], cwd=work, check=False)
            return
        print("Puffin Bay’s tools are connected here. Type or paste a request and send it.", flush=True)
        subprocess.run([binary, *chat_args(options.provider, work)], cwd=work, check=False)


if __name__ == "__main__":
    main()
