#!/usr/bin/python3 -I
"""Run an installed Codex app-server against deterministic local events.

Only for --test-crew. Never read an account or inherit backend environment
variables. Start the CLI and loopback fixture together inside a fresh network
namespace. If the host disallows user namespaces this test must fail closed.
"""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time


COMMANDS = ("find . -name sample.txt", "cat sample.txt", "printf qa-check")


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        if self.path != "/v1/responses" or not 0 < length <= 2_000_000:
            self.send_error(400)
            return
        data = json.loads(self.rfile.read(length))
        outputs = [i for i in data["input"] if i["type"] == "function_call_output"]
        step = len(outputs)
        if step:
            time.sleep(2.7 if step <= len(COMMANDS) else 0.15)
        if step < len(COMMANDS):
            tool, args = "exec_command", {"cmd": COMMANDS[step]}
        elif step == len(COMMANDS):
            tool = "request_user_input"
            args = {"questions": [{
                "id": "color", "header": "Paint", "question": "Which colour should we use for the ferry?",
                "options": [{"label": "Harbour blue", "description": "Match the boats at the pier."},
                            {"label": "Orchard green", "description": "Pick up the colour of the hills."}],
            }]}
        elif step == len(COMMANDS) + 1:
            tool = "request_user_input"
            args = {"questions": [{
                "id": "trim", "header": "Trim", "question": "Use the same colour for the trim?",
                "options": [{"label": "No", "description": "Keep the existing trim."},
                            {"label": "Yes", "description": "Match the hull."}],
            }]}
        else:
            tool = ""
        if tool:
            item = {"type": "function_call", "id": f"fx{step}", "name": tool,
                    "call_id": f"tool{step}", "arguments": json.dumps(args)}
        else:
            # Do not echo the answer into logs or conversation history.
            ok = all("Process exited with code 0" in i["output"] for i in outputs[:3])
            try:
                values = json.loads(outputs[-2]["output"])["answers"]["color"]["answers"]
                trim = json.loads(outputs[-1]["output"])["answers"]["trim"]["answers"]
                ok = ok and values == ["Harbour blue"] and trim == ["Yes"]
            except (ValueError, KeyError, AttributeError, IndexError, TypeError):
                ok = False
            item = {"type": "message", "id": "report", "role": "assistant",
                    "content": [{"type": "output_text",
                                 "text": "Harbour blue for the ferry. I found the brief in sample.txt."
                                         if ok else "QA fixture failed."}]}
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        for packet in (
            {"type": "response.created", "response": {"id": f"qa{step}"}},
            {"type": "response.output_item.done", "item": item},
            {"type": "response.completed", "response": {"id": f"qa{step}",
                                                        "status": "completed", "output": []}},
        ):
            self.wfile.write(("data: " + json.dumps(packet) + "\n\n").encode())
        self.wfile.flush()


def isolate():
    base = Path(os.environ.get("PUFFIN_WORKSPACE_QA", ""))
    cli = Path(os.environ.get("PUFFIN_QA_CODEX_EXE", ""))
    script = Path(__file__).resolve()
    if not (sys.argv[1:] == ["app-server", "--stdio"]
            and base.is_absolute() and base.name.startswith("workspace.")
            and script == base / "bin/codex" and cli.is_absolute()
            and cli.resolve() != script and Path.cwd().is_relative_to(base)
            and Path("sample.txt").is_file() and not Path("sample.txt").is_symlink()):
        raise SystemExit("Run the loopback check from a disposable Puffin Bay workspace.")
    home = tempfile.mkdtemp(prefix="loopback.", dir=base)
    os.execve("/usr/bin/unshare", [
        "unshare", "--user", "--map-root-user", "--net",
        "/usr/bin/python3", "-I", str(script), "--isolated",
    ], {"PATH": "/usr/bin:/bin", "HOME": home, "CODEX_HOME": home, "LC_ALL": "C.UTF-8",
        "CLI": str(cli), "PARENT_NS": os.readlink("/proc/self/ns/net")})


if sys.argv[1:] != ["--isolated"]:
    isolate()
if os.readlink("/proc/self/ns/net") == os.environ["PARENT_NS"]:
    raise SystemExit("This check requires a private network namespace.")
subprocess.run(["/usr/sbin/ip", "link", "set", "lo", "up"], check=True)
with HTTPServer(("127.0.0.1", 0), Fixture) as server:
    (Path.home() / "config.toml").write_text(f"""model = "gpt-5.4"
model_provider = "puffin"
check_for_update_on_startup = false
[model_providers.puffin]
name = "Puffin QA"
base_url = "http://127.0.0.1:{server.server_port}/v1"
wire_api = "responses"
requires_openai_auth = false
request_max_retries = 0
stream_max_retries = 0
[features]
enable_request_compression = false
[analytics]
enabled = false
""")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    sys.exit(subprocess.call([os.environ["CLI"], "app-server", "--stdio"]))
