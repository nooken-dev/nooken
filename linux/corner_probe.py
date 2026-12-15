#!/usr/bin/python3
"""Only installed on the private PATH used by --test-corners.

Exercise Xfce's actual --execute argument and working directory. Do not open
an interactive agent, contact a provider or read profiles in this test. A short
loopback fixture also proves a clicked link opens the requested page.
"""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import json
import os
import sys
import time

base = Path(os.environ["PUFFIN_WORKSPACE_QA"])
program = Path(sys.argv[0]).name
if not (base.is_absolute() and base.name.startswith("workspace.")
        and Path(__file__).resolve().parent == base / "bin"
        and program in ("cornerprobe", "cornerweb", "codex", "opencode")):
    raise SystemExit("Run through the Puffin Bay corner test launcher.")

def worker():
    """A deterministic offline peer for the actual Rust job queue and stdio."""
    if os.getenv("CODEX_HOME") != str(base / "qa-codex") or not Path.cwd().is_relative_to(base):
        raise SystemExit(2)
    identity = ""
    for line in sys.stdin:
        request = json.loads(line)
        method = request["method"]
        params = request.get("params", {})
        if method == "initialized":
            continue
        if method == "initialize":
            reply = {}
        elif method == "model/list":
            reply = {"data": [{"model": "test-studio", "displayName": "Test model",
                               "description": "Local test catalogue",
                               "supportedReasoningEfforts": [{"reasoningEffort": "high"}]}],
                     "nextCursor": None}
        elif method in ("thread/start", "thread/resume"):
            identity = {"test-paper": "paper", "test-studio": "studio"}[params["model"]]
            thread_id = "local-" + identity
            if params.get("threadId", thread_id) != thread_id:
                raise SystemExit("Crossed thread")
            settings = {"cwd": os.getcwd(), "requested": params["cwd"],
                        "sandbox": params["sandbox"], "method": method}
            reply = {"thread": {"id": thread_id}, "model": params["model"]}
        elif method == "turn/start" and identity:
            if params.get("threadId") != thread_id:
                raise SystemExit("Wrong thread")
            settings.update(model=params.get("model"), effort=params.get("effort"))
            record = base / (identity + "-worker.json")
            tmp = record.with_suffix(".tmp")
            tmp.write_text(json.dumps(settings))
            tmp.replace(record)
            reply = {"turn": {"id": "run-" + identity}}
        else:
            raise SystemExit(2)
        print(json.dumps({"id": request["id"], "result": reply}), flush=True)
        if method == "turn/start":
            deadline = time.monotonic() + 20
            while not (base / (identity + ".release")).exists():
                if time.monotonic() >= deadline:
                    raise SystemExit("The game did not release the offline turn.")
                time.sleep(0.03)
            for name, body in (("item/completed", {"item": {"type": "agentMessage",
                                                           "text": "Reviewed " + identity}}),
                               ("turn/completed", {"turn": {"status": "completed"}})):
                print(json.dumps({"method": name, "params": dict(body, threadId=thread_id)}),
                      flush=True)
            return


if program == "codex" and sys.argv[1:] == ["app-server", "--stdio"]:
    worker()
elif program == "cornerweb":
    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_GET(self):
            pages = {"/puffin-test": "Corner link verified", "/blue": "Blue report", "/green": "Green report"}
            if self.path in pages:
                (base / (self.path[1:] + ".visit")).write_text("ok")
            title = pages.get(self.path, "Missing")
            body = f"<!doctype html><title>{title}</title>Local test".encode()
            self.send_response(200 if self.path in pages else 404)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Content-Type", "text/html")
            self.end_headers()
            self.wfile.write(body)

    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.timeout = 0.5
        (base / "cornerweb.port").write_text(str(server.server_port))
        deadline = time.monotonic() + 25
        while time.monotonic() < deadline:
            server.handle_request()
            if all((base / (page + ".visit")).exists() for page in ("puffin-test", "blue", "green")):
                break
else:
    snapshot = {"cwd": os.getcwd(), "project": os.getenv("PUFFIN_PROJECT"),
                "pwd": os.getenv("PWD"), "args": len(sys.argv) - 1}
    (base / (program + ".json")).write_text(json.dumps(snapshot))
