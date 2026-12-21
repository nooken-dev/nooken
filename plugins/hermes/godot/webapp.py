"""Start the official Hermes gateway and hand its Webapp to the island browser."""

import fcntl
import html
import json
import os
from pathlib import Path
import re
import signal
import stat
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit


def hermes(executable, *args, timeout=25):
    with subprocess.Popen([executable, *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, start_new_session=True,
                          env={**os.environ, "NO_COLOR": "1"}) as child:
        try:
            output, _ = child.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(child.pid, signal.SIGKILL)
            child.communicate()
            return 1, ""
    return child.returncode, output.decode(errors="replace")


def serving(executable):
    code, output = hermes(executable, "webapp", "--status")
    return code == 0 and any(line.startswith("Serving at ") for line in output.splitlines())


def provider_setup(executable):
    code, output = hermes(executable, "status")
    if code == 0:
        for line in re.sub(r"\x1b\[[0-9;]*m", "", output).splitlines():
            name, _, value = line.strip().partition(":")
            if name == "Providers" and value.strip() not in ("", "unknown"):
                return "needed" if value.strip() == "none connected" else "ready"
    return "unknown"


def private_directory():
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    if not runtime.is_absolute():
        raise ValueError("Expected an absolute runtime directory")
    folder = runtime / "puffin-browser"
    for path in (runtime, folder):
        if path == folder:
            path.mkdir(mode=0o700, exist_ok=True)
        info = path.lstat()
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
            raise ValueError("Expected a private runtime directory")
    return folder


def clean_pages(folder):
    for page in folder.glob("open-*.html"):
        try:
            if time.time() - page.lstat().st_mtime > 60:
                page.unlink()
        except FileNotFoundError:
            pass


def handoff(folder, output):
    for raw in reversed(output.splitlines()):
        prefix = "Open the Webapp and sign in with your dashboard account: "
        line = raw.strip().removeprefix(prefix)
        if not line.startswith(("http://", "https://")) or any(c.isspace() or c == "\\" for c in line):
            continue
        link = urlsplit(line)
        local = link.hostname in ("127.0.0.1", "::1", "localhost")
        if not link.hostname or link.username is not None or not (local or link.scheme == "https"):
            continue
        if raw.strip().startswith(prefix) and not link.fragment:
            return {"url": line}
        if not local or link.path != "/webapp/launch" or not link.fragment.startswith("ticket="):
            continue
        # WSL's printed link is a bearer credential until first use. Give the
        # browser a private redirect file. No ticket travels in argv or logs.
        escaped = html.escape(line, quote=True)
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=folder,
                                         prefix="open-", suffix=".html", delete=False) as page:
            page.write('<!doctype html><meta charset="utf-8"><meta name="referrer" content="no-referrer">'
                       '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'">'
                       f'<meta http-equiv="refresh" content="0;url={escaped}"><title>Opening Hermes</title>')
        return {"page": page.name}
    return {}


def run(executable, action):
    folder = private_directory()
    clean_pages(folder)
    if action == "probe":
        return {"running": True, "setup": provider_setup(executable)} if serving(executable) else {"running": False}
    if action not in ("start", "open"):
        return {}
    with (folder / "hermes.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if action == "start" and serving(executable):
            return {"running": True}
        code, output = hermes(executable, "webapp", "--no-open", timeout=240)
        if code != 0:
            return {"running": False}
        return {"running": True, **(handoff(folder, output) if action == "open" else {})}


if __name__ == "__main__":
    try:
        reply = run(*sys.argv[1:])
    except (KeyError, OSError, ValueError):
        reply = {}
    try:
        print(json.dumps(reply), flush=True)
    except BrokenPipeError:
        if page := reply.get("page"):
            Path(page).unlink(missing_ok=True)
        os._exit(1)
