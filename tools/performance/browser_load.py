#!/usr/bin/env python3
"""Run a disposable Chromium workload beside Puffin Bay on Linux."""

import argparse
import contextlib
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from urllib.parse import parse_qs, quote, urlsplit
from urllib.request import Request, urlopen


PAGE = Path(__file__).with_name("browser_load.html")
SOFTWARE = ("swiftshader", "llvmpipe", "lavapipe", "softpipe", "software", "basic render")
DOCS = """<!doctype html><meta charset=utf-8><title>Research tab {id}</title>
<style>body{{max-width:70rem;margin:3rem auto;font:16px/1.45 sans-serif}}
main{{display:grid;grid-template-columns:1fr 1fr;gap:1rem}}
section{{padding:1rem;border:1px solid #b8c9ca}}</style>
<h1>Research tab {id}</h1><main>{cards}</main><script>
fetch('/sample', {{method:'POST', body:JSON.stringify({{kind:'tab', id:{id}}})}});
</script>"""


def write_json(path, item):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(item, indent=2) + "\n")
    temporary.replace(path)


class Workload:
    def __init__(self, output, clip, youtube):
        self.clip = clip
        self.youtube = youtube
        self.tabs = set()
        self.samples = []
        self.start = time.monotonic()
        self.lock = threading.Lock()
        self.log = output / "media.jsonl"

    def record(self, item):
        item["wall_time"] = datetime.now(timezone.utc).isoformat()
        item["elapsed_s"] = round(time.monotonic() - self.start, 3)
        with self.lock:
            if item.get("kind") == "tab":
                self.tabs.add(item.get("id"))
            elif item.get("kind") == "media":
                self.samples.append(item)
            with self.log.open("a") as stream:
                stream.write(json.dumps(item) + "\n")

    def snapshot(self):
        with self.lock:
            return len(self.tabs), self.samples[:]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if self.path != "/sample" or not 0 < length <= 8192:
                self.send_error(400)
                return
            item = json.loads(self.rfile.read(length))
            if not isinstance(item, dict):
                self.send_error(400)
                return
        except (ValueError, TypeError):
            self.send_error(400)
            return
        self.server.workload.record(item)
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        path = urlsplit(self.path)
        try:
            if path.path == "/clip.mp4":
                self.send_clip()
            elif path.path == "/dashboard":
                self.send_content("text/html", PAGE.read_bytes())
            elif path.path == "/config.json":
                self.send_content("application/json", json.dumps({"youtube": self.server.workload.youtube}).encode())
            elif path.path == "/docs":
                index = parse_qs(path.query).get("id", [""])[0]
                if not re.fullmatch(r"[0-9]{1,3}", index):
                    self.send_error(400)
                    return
                cards = "".join(f"<section><h2>Chapter {part + 1}</h2><p>" +
                                "The field notebook records weather, paths and specimen observations. " * 12 +
                                "</p></section>" for part in range(36))
                self.send_content("text/html", DOCS.format(id=int(index), cards=cards).encode())
            else:
                self.send_error(404)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def send_content(self, content_type, body):
        self.send_response(200)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_clip(self):
        clip = self.server.workload.clip
        size = clip.stat().st_size
        first, last = 0, size - 1
        header = self.headers.get("Range")
        if header:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", header)
            if not match:
                self.send_error(416)
                return
            first = int(match[1])
            last = min(last, int(match[2])) if match[2] else last
            if first > last:
                self.send_error(416)
                return
        self.send_response(206 if header else 200)
        remaining = last - first + 1
        self.send_header("Content-Type", "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(remaining))
        if header:
            self.send_header("Content-Range", f"bytes {first}-{last}/{size}")
        self.end_headers()
        with clip.open("rb") as source:
            source.seek(first)
            while remaining:
                chunk = source.read(min(remaining, 256 * 1024))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)


def browser_executable(explicit):
    for binary in [explicit] if explicit else ["chromium", "google-chrome-stable", "google-chrome"]:
        executable = shutil.which(binary)
        if executable:
            return executable
    raise RuntimeError("Install Chromium or Chrome, or supply --chrome with its executable path.")


def make_clip(directory):
    if not shutil.which("ffmpeg"):
        raise RuntimeError("Install ffmpeg or pass a local H.264 MP4 with --clip.")
    clip = directory / "clip.mp4"
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
                    "testsrc2=s=1920x1080:r=60", "-t", "12", "-c:v", "libx264", "-threads", "4",
                    "-preset", "veryfast", "-b:v", "8M", "-pix_fmt", "yuv420p",
                    "-movflags", "+faststart", str(clip)], check=True)
    return clip


def activate_dashboard(profile, url, documents):
    try:
        port = int((profile / "DevToolsActivePort").read_text().splitlines()[0])
        endpoint = f"http://127.0.0.1:{port}/json/"
        with urlopen(endpoint + "list", timeout=.7) as reply:
            tabs = json.load(reply)
        opened = {tab.get("url") for tab in tabs}
        for document in documents:
            if document not in opened:
                with urlopen(Request(endpoint + "new?" + quote(document, safe=""), method="PUT"), timeout=.7):
                    pass
        for tab in tabs:
            if tab.get("url") == url:
                with urlopen(endpoint + "activate/" + tab["id"], timeout=.7):
                    return True
    except (OSError, ValueError, IndexError):
        return False
    return False


def process_usage(session):
    cpu_ticks = {}
    rss_pages = 0
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            stat = (proc / "stat").read_text().rsplit(")", 1)[1].split()
            if int(stat[3]) != session:
                continue
            cpu_ticks[proc.name] = int(stat[11]) + int(stat[12])
            rss_pages += int(stat[21])
        except (OSError, IndexError, ValueError):
            continue
    return cpu_ticks, {
        "processes": len(cpu_ticks),
        "cpu_seconds": sum(cpu_ticks.values()) / os.sysconf("SC_CLK_TCK"),
        "rss_sum_mib": round(rss_pages * os.sysconf("SC_PAGE_SIZE") / 1048576, 2),
    }


def sample_valid(first, latest, allow_software, youtube):
    if not all(len(sample["videos"]) == len(sample["games"]) == 2 for sample in (first, latest)):
        return False
    for old, new in zip(first["videos"], latest["videos"], strict=True):
        if not new["playing"] or new["frames"] - old["frames"] < 12:
            return False
    for old, new in zip(first["games"], latest["games"], strict=True):
        if not new["renderer"] or new["frames"] - old["frames"] < 12:
            return False
        if not allow_software and (not new["unmasked"] or any(name in new["renderer"].lower() for name in SOFTWARE)):
            return False
    if youtube:
        return len(first["youtube"]) == len(latest["youtube"]) == len(youtube) and all(
            new["state"] == 1 and new["time"] - old["time"] > .35
            for old, new in zip(first["youtube"], latest["youtube"], strict=True))
    return True


def shutdown(process):
    with contextlib.suppress(ProcessLookupError):
        os.killpg(process.pid, signal.SIGTERM)
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        process.wait()


def run(args, stop):
    browser, version = None, None
    if not args.serve_only:
        browser = browser_executable(args.chrome)
        version = subprocess.check_output([browser, "--version"], text=True).strip()
    args.output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="puffin-browser-") as folder:
        temporary = Path(folder)
        clip = args.clip.resolve() if args.clip else make_clip(temporary)
        if not clip.is_file() or clip.stat().st_size == 0:
            raise RuntimeError(f"Expected a nonempty H.264 MP4: {clip}")
        profile = temporary / "chrome"
        load = Workload(args.output, clip, args.youtube_id)
        with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
            server.workload = load
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            origin = "http://127.0.0.1:" + str(server.server_port)
            url = origin + "/dashboard"
            tabs = [f"{origin}/docs?id={index}" for index in range(args.tabs)]
            if args.serve_only:
                print(f"BROWSER_LOAD_URL {url}", flush=True)
                try:
                    return measure(args, load, None, profile, url, tabs, version, None, stop)
                finally:
                    server.shutdown()
                    thread.join()
            display = "--headless=new" if args.headless else "--ozone-platform=wayland"
            command = [browser, display, "--new-window", "--remote-debugging-port=0",
                       f"--user-data-dir={profile}", f"--window-size={args.width},{args.height}",
                       "--class=puffin-browser-load", "--enable-gpu", "--autoplay-policy=no-user-gesture-required",
                       "--no-first-run", "--no-default-browser-check", "--disable-sync", "--disable-extensions",
                       "--disable-background-networking", "--disable-component-update", "--password-store=basic"]
            if args.background_load:
                command += ["--disable-background-timer-throttling", "--disable-renderer-backgrounding",
                            "--disable-backgrounding-occluded-windows"]
            if not args.youtube_id:
                command.append("--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1")
                if args.allow_software:
                    command.append("--enable-unsafe-swiftshader")
            environment = dict(os.environ)
            for name in ("CONFIG", "CACHE", "DATA", "STATE"):
                path = temporary / name.lower()
                path.mkdir()
                environment[f"XDG_{name}_HOME"] = str(path)
            with (args.output / "chrome.log").open("w") as log, (args.output / "process.jsonl").open("w") as usage:
                process = subprocess.Popen(command + [url], env=environment,
                                           stdout=log, stderr=log, start_new_session=True)
                try:
                    return measure(args, load, process, profile, url, tabs, version, usage, stop)
                finally:
                    shutdown(process)
                    server.shutdown()
                    thread.join()


def measure(args, load, process, profile, url, documents, version, usage, stop):
    activated = process is None
    ready = None
    first = None
    previous_tick = None
    previous_usage = {}
    launch = time.monotonic()
    deadline = launch + args.startup_timeout
    while not stop.wait(1):
        now = time.monotonic()
        if process:
            if process.poll() is not None:
                raise RuntimeError(f"Chromium exited with status {process.returncode}. See {args.output / 'chrome.log'}.")
            cpu_ticks, row = process_usage(process.pid)
            row["elapsed_s"] = round(now - load.start, 3)
            row["wall_time"] = datetime.now(timezone.utc).isoformat()
            if previous_tick is not None:
                used = sum(max(0, ticks - previous_usage.get(pid, 0)) for pid, ticks in cpu_ticks.items())
                row["cpu_percent_of_one_core"] = round(100 * used / (os.sysconf("SC_CLK_TCK") * (now - previous_tick)), 2)
            previous_tick = now
            previous_usage = cpu_ticks
            usage.write(json.dumps(row) + "\n")
            usage.flush()
        if not activated:
            activated = activate_dashboard(profile, url, documents)
        docs, samples = load.snapshot()
        if ready is None and activated and docs == args.tabs and len(samples) > 1:
            # The iframe API can finish loading after the local videos start.
            start_sample = next((sample for sample in samples
                                 if len(sample["youtube"]) == len(args.youtube_id)), None)
            if start_sample and sample_valid(start_sample, samples[-1], args.allow_software, args.youtube_id):
                ready = now
                first = samples[-1]
                write_json(args.output / "ready.json", {
                    "browser": version, "pid": process.pid if process else None, "tabs": docs + 1, "dashboard": url,
                    "background_load": args.background_load, "headless": args.headless,
                    "sample": first,
                })
                print(f"BROWSER_LOAD_READY {args.output / 'ready.json'}", flush=True)
                deadline = now + args.duration
        if now >= deadline:
            break
    docs, samples = load.snapshot()
    last = samples[-1] if samples else None
    valid = first is not None and last is not None and sample_valid(first, last, args.allow_software, args.youtube_id)
    write_json(args.output / "summary.json", {
        "browser": version, "pid": process.pid if process else None, "tabs_requested": args.tabs + 1,
        "ordinary_tabs_loaded": docs, "ready": first is not None, "active_at_end": valid,
        "media_first": first, "media_last": last, "sample_count": len(samples),
        "wall_time": datetime.now(timezone.utc).isoformat(),
    })
    if not valid:
        print(f"BROWSER_LOAD_INCOMPLETE {args.output / 'summary.json'}", flush=True)
        return 1
    print(f"BROWSER_LOAD_DONE {args.output / 'summary.json'}", flush=True)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="new directory for measured workload records")
    parser.add_argument("--chrome", help="Chrome or Chromium executable")
    parser.add_argument("--duration", type=float, default=90, help="seconds to sustain the load after startup")
    parser.add_argument("--startup-timeout", type=float, default=45, help="seconds to wait for the first live sample")
    parser.add_argument("--tabs", type=int, help="ordinary tabs in addition to the dashboard (24, or 0 with --serve-only)")
    parser.add_argument("--width", type=int, default=1100)
    parser.add_argument("--height", type=int, default=780)
    parser.add_argument("--clip", type=Path, help="local loopable H.264 MP4, defaults to generated 1080p60")
    parser.add_argument("--background-load", action="store_true", help="keep browser timers running when another app has focus")
    parser.add_argument("--allow-software", action="store_true", help="accept a software WebGL renderer in a diagnostic run")
    parser.add_argument("--youtube-id", action="append", default=[], help="also play a public YouTube embed, for a separate network-dependent run")
    parser.add_argument("--headless", action="store_true", help="headless fixture check")
    parser.add_argument("--serve-only", action="store_true", help="serve a dashboard for an independently launched browser")
    args = parser.parse_args()
    if args.tabs is None:
        args.tabs = 0 if args.serve_only else 24
    if not 0 <= args.tabs <= 100 or not 3 <= args.duration or not 3 <= args.startup_timeout:
        parser.error("Use 0 to 100 ordinary tabs and at least three seconds for both durations.")
    if not 640 <= args.width <= 3840 or not 480 <= args.height <= 2160:
        parser.error("Use a window from 640×480 through 3840×2160.")
    if len(args.youtube_id) > 2 or any(not re.fullmatch(r"[A-Za-z0-9_-]{11}", key) for key in args.youtube_id):
        parser.error("Use up to two 11-character YouTube video IDs.")
    stop = threading.Event()
    for item in (signal.SIGINT, signal.SIGTERM):
        signal.signal(item, lambda *_: stop.set())
    try:
        return run(args, stop)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    raise SystemExit(main())
