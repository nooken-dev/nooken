#!/usr/bin/python3 -I
"""Isolated local provider for the ignored Rust codex_tui_loopback test."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import threading
import time


class Model(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        size = int(self.headers.get("Content-Length", "0"))
        if self.path != "/v1/responses" or not 0 < size <= 2_000_000:
            self.send_error(400)
            return
        item = {"type": "message", "id": "result", "role": "assistant",
                "content": [{"type": "output_text", "text": "Finished."}]}
        if json.loads(self.rfile.read(size)).get("tools"):
            # The pinned TUI advertises this namespace to the test provider.
            # Keep both turns alive while the terminal is detached.
            if not self.server.received:
                item = {"type": "function_call", "namespace": "multi_agent_v1",
                        "name": "spawn_agent", "id": "fc_42", "call_id": "call_42",
                        "arguments": json.dumps({"message": "abc"})}
            self.server.received = True
            time.sleep(1)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for event in (
            {"type": "response.created", "response": {"id": "fixture"}},
            {"type": "response.output_item.done", "item": item},
            {"type": "response.completed", "response": {
                "id": "fixture", "status": "completed", "output": []}},
        ):
            self.wfile.write(("data: " + json.dumps(event) + "\n\n").encode())


def main():
    # Requiring both private namespaces also ensures all children die on exit.
    if os.getpid() != 1 or socket.if_nameindex() != [(1, "lo")]:
        raise SystemExit("Run from the isolated Rust test only.")
    subprocess.run(["/usr/sbin/ip", "link", "set", "lo", "up"], check=True)
    cli, managed, library, test = map(Path, sys.argv[1:])
    base = Path.cwd()
    home = base / "home"
    for directory in ["run", "project", "home/.codex", "home/.local/bin", "tmp"]:
        (base / directory).mkdir(mode=0o700, parents=True)
    target = home / managed
    target.parent.mkdir(parents=True)
    shutil.copy(cli, target)
    (home / ".local/bin/codex").symlink_to(target)
    with ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
        server.received = False
        config = home / ".codex/config.toml"
        # Don't count Codex's one-time accessibility probe as a profile edit.
        # An existing title preference must survive this per-process override.
        settings = f"""model = "gpt-5.4"
model_provider = "fixture"
check_for_update_on_startup = false
[tui]
screen_reader_detection_done = true
terminal_title = ["app-name"]
[model_providers.fixture]
name = "Fixture"
base_url = "http://127.0.0.1:{server.server_port}/v1"
wire_api = "responses"
requires_openai_auth = false
request_max_retries = 0
stream_max_retries = 0
[features]
enable_request_compression = false
[analytics]
enabled = false
"""
        config.write_text(settings)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        subprocess.run([test, "--ignored", "--exact", "--nocapture",
                        "desktop::codex_events::tests::codex_tui_loopback"],
                       cwd=base / "project", check=True, timeout=25,
                       stdin=subprocess.DEVNULL, env={
            "HOME": home, "CODEX_HOME": home / ".codex", "TMPDIR": base / "tmp",
            "PATH": f"{home}/.local/bin:/usr/bin:/bin", "LC_ALL": "C.UTF-8",
            "XDG_RUNTIME_DIR": base / "run", "XKB_DEFAULT_LAYOUT": "us",
            "PUFFIN_CODEX_EVENTS": "1", "PUFFIN_CODEX_LOOPBACK": "1",
            "PUFFIN_COMPOSITOR_LIBRARY": library,
        })
        server.shutdown()
        if not server.received or config.read_text() != settings:
            raise SystemExit("Expected a loopback turn and an unchanged test profile.")


if __name__ == "__main__":
    main()
