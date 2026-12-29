"""Chromium transport and capture helpers for isolated QA runs."""
import base64
import contextlib
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import tempfile
import time

def find_browser():
    candidates = ["google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "chrome", "msedge"]
    if os.name == "nt":
        for env in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA"):
            if env in os.environ:
                candidates.extend(str(Path(os.environ[env]) / exe) for exe in
                                  ("Google/Chrome/Application/chrome.exe", "Microsoft/Edge/Application/msedge.exe"))
    candidates.append("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    return next((shutil.which(exe) for exe in candidates if shutil.which(exe)), None)


class DevTools:
    """Serialized CDP commands over Chromium's disposable loopback WebSocket."""

    def __init__(self, stream, reader, path):
        self.stream, self.reader, self.message_id = stream, reader, 0
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        stream.sendall((
            f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{stream.getpeername()[1]}\r\n"
            "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
            f"Sec-WebSocket-Key: {key}\r\n\r\n"
        ).encode("ascii"))
        status = reader.readline().split()
        headers = {}
        while line := reader.readline().strip():
            name, _, value = line.partition(b":")
            headers[name.lower()] = value.strip()
        accept = hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        if status[1:2] != [b"101"] or headers.get(b"sec-websocket-accept") != base64.b64encode(accept):
            raise RuntimeError("Chromium refused the DevTools WebSocket handshake")

    def _send(self, opcode, payload):
        length = len(payload)
        if length < 126:
            header = bytes((0x80 | opcode, 0x80 | length))
        elif length <= 65535:
            header = struct.pack("!BBH", 0x80 | opcode, 0xFE, length)
        else:
            header = struct.pack("!BBQ", 0x80 | opcode, 0xFF, length)
        mask = os.urandom(4)
        self.stream.sendall(header + mask + bytes(value ^ mask[i % 4] for i, value in enumerate(payload)))

    def _read(self, length):
        data = self.reader.read(length)
        if len(data) != length:
            raise EOFError("Chromium closed the DevTools connection")
        return data

    def _receive(self):
        chunks = []
        while True:
            first, second = self._read(2)
            opcode, length = first & 0x0F, second & 0x7F
            if second & 0x80:
                raise RuntimeError("Unexpected masked frame from Chromium")
            if length in (126, 127):
                length = int.from_bytes(self._read(2 if length == 126 else 8), "big")
            payload = self._read(length)
            if opcode == 8:
                raise EOFError("Chromium closed the DevTools connection")
            if opcode == 9:
                self._send(10, payload)
                continue
            if opcode == 10:
                continue
            if opcode not in (0, 1):
                raise RuntimeError(f"Unexpected DevTools WebSocket opcode {opcode}")
            chunks.append(payload)
            if first & 0x80:
                return json.loads(b"".join(chunks))

    def call(self, method, session=None, **params):
        self.message_id += 1
        command = {"id": self.message_id, "method": method, "params": params}
        if session:
            command["sessionId"] = session
        self._send(1, json.dumps(command).encode("utf8"))
        while (reply := self._receive()).get("id") != self.message_id:
            pass  # A serialized request can only be preceded by unsolicited events.
        if "error" in reply:
            raise RuntimeError(f"{method}: {reply['error']['message']}")
        return reply.get("result", {})


@contextlib.contextmanager
def chromium(executable, viewport, response_timeout=30, env=None, browser_args=(), loopback_http=False):
    resolver = "MAP * ~NOTFOUND, EXCLUDE 127.0.0.1" if loopback_http else "MAP * ~NOTFOUND"
    bypass = "127.0.0.1" if loopback_http else "<-loopback>"
    with tempfile.TemporaryDirectory(prefix="nooken-ui-pixels-") as directory:
        profile = Path(directory) / "profile"
        port_file = profile / "DevToolsActivePort"
        with tempfile.TemporaryFile() as log:
            process = subprocess.Popen([
                executable, "--headless=new", "--no-first-run", "--no-default-browser-check",
                "--disable-background-networking", "--disable-component-update", "--disable-extensions",
                "--disable-sync", f"--host-resolver-rules={resolver}", "--force-color-profile=srgb",
                "--proxy-server=http://127.0.0.1:9", f"--proxy-bypass-list={bypass}",
                "--mute-audio", "--remote-debugging-address=127.0.0.1", "--remote-debugging-port=0", *browser_args,
                f"--user-data-dir={profile}", f"--window-size={viewport[0]},{viewport[1]}", "about:blank",
            ], stdout=log, stderr=log, env=env, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            try:
                deadline = time.monotonic() + 20
                while process.poll() is None and time.monotonic() < deadline:
                    if port_file.is_file():
                        endpoint = port_file.read_text(encoding="ascii").splitlines()
                        if len(endpoint) == 2:
                            break
                    time.sleep(.05)
                else:
                    log.seek(0)
                    raise RuntimeError("Chromium did not start DevTools. " + log.read()[-1400:].decode("utf8", "replace"))
                with socket.create_connection(("127.0.0.1", int(endpoint[0])), timeout=30) as stream:
                    stream.settimeout(response_timeout)
                    with stream.makefile("rb") as reader:
                        cdp = DevTools(stream, reader, endpoint[1])
                        try:
                            yield cdp, Path(directory)
                        finally:
                            with contextlib.suppress(EOFError, OSError, RuntimeError):
                                cdp.call("Browser.close")
            finally:
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


class Page:
    def __init__(self, cdp, session):
        self.cdp, self.session = cdp, session

    def call(self, method, **params):
        return self.cdp.call(method, self.session, **params)

    def evaluate(self, expression):
        result = self.call("Runtime.evaluate", expression=expression, awaitPromise=True, returnByValue=True)
        if "exceptionDetails" in result:
            error = result["exceptionDetails"]
            raise RuntimeError(error.get("exception", {}).get("description", error["text"]))
        return result["result"].get("value")

    def run(self, function, *arguments):
        return self.evaluate(f"({function})(...{json.dumps(arguments)})")

    def capture(self, viewport):
        result = self.call("Page.captureScreenshot", format="png", fromSurface=True, captureBeyondViewport=False)
        png = base64.b64decode(result["data"])
        size = struct.unpack_from("!II", png, 16)
        if size != viewport:
            raise RuntimeError(f"PNG dimensions {size} differ from viewport {viewport}")
        return png
