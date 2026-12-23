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

if program == "cornerweb":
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
