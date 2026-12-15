#!/usr/bin/env python3
"""Local-only Puffin Bay MCP stdio server. No game data on stdout except RPC replies."""

import json
import os
from pathlib import Path
import secrets
import stat
import sys
import time


MODERN = "2026-07-28"
LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
INFO = {"name": "puffin-bay", "version": "1.1.0"}
CAPABILITIES = {"tools": {}}
X = {"type": "number", "minimum": -19, "maximum": 19}
Z = {"type": "number", "minimum": -15, "maximum": 15}
ANGLE = {"type": "number", "minimum": -180, "maximum": 180}
DECOR = ["flowers", "tulips", "bush", "rock", "lamp", "rug", "chair", "table"]


def tool(name, description, fields, required, read_only=False):
    return {
        "name": name, "description": description,
        "inputSchema": {"type": "object", "properties": fields, "required": required,
                        "additionalProperties": False},
        "annotations": {"readOnlyHint": read_only, "destructiveHint": False,
                        "idempotentHint": read_only, "openWorldHint": False},
    }


TOOLS = [
    tool("puffin_scene", "Read the current area bounds, player location, visible screen poses "
         "and up to 128 floor decorations. Coordinates are world metres, Y points up. "
         "Angles are degrees. No filenames, window titles or pixels.", {}, [], True),
    tool("puffin_activity", "Show what your live agent is doing on the island. Use one status "
         "per meaningful change. Report needs_input to approach the player, ready on completion, "
         "idle to leave. Omit screen from a game-launched agent. Otherwise choose the game screen "
         "hosting T3 Code, Codex or OpenCode. Never include paths, commands or message text.",
         {"status": {"type": "string", "enum": ["think", "plan", "search", "read", "carry", "edit",
                      "command", "web", "tool", "reply", "needs_input", "ready", "failed", "idle"]},
          "screen": {"type": "integer", "minimum": 1, "maximum": 10}}, ["status"]),
    tool("puffin_notify", "Show a short in-game status when an agent task finishes or needs input. "
         "This does not focus an app. Optionally identify an existing screen.",
         {"status": {"type": "string", "enum": ["ready", "needs_input", "failed"]},
          "screen": {"type": "integer", "minimum": 1, "maximum": 10}}, ["status"]),
    tool("puffin_move_screen", "Move one visible, unfocused monitor in this session. Read puffin_scene "
         "first. Keep its center in view. Omitted angles and scale are preserved.",
         {"screen": {"type": "integer", "minimum": 1, "maximum": 10},
          "x": X, "z": Z, "y": {"type": "number", "minimum": 0, "maximum": 15},
          "yaw": ANGLE, "pitch": {"type": "number", "minimum": -90, "maximum": 90},
          "roll": ANGLE, "scale": {"type": "number", "minimum": .18, "maximum": 4}},
         ["screen", "x", "y", "z"]),
    tool("puffin_place_decor", "Add one saved decoration in the current area. Requires "
         "a free spot. Use Ctrl+Z in the world to undo.",
         {"kind": {"type": "string", "enum": DECOR}, "x": X, "z": Z}, ["kind", "x", "z"]),
]


def valid(schema, args):
    if not isinstance(args, dict) or not set(schema["required"]) <= args.keys():
        return False
    for k, value in args.items():
        rule = schema["properties"].get(k)
        if not rule:
            return False
        if "enum" in rule:
            if value not in rule["enum"]:
                return False
        elif type(value) not in (int, float) or not rule["minimum"] <= value <= rule["maximum"]:
            return False
        elif rule["type"] == "integer" and value != int(value):
            return False
    return True


def private(path):
    info = path.lstat()
    return stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o700


def active_session():
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", ""))
    if not runtime.is_absolute() or not private(runtime):
        return None
    active = []
    for folder in runtime.glob("puffin-mcp-*-*"):
        parts = folder.name.split("-")
        if len(parts) != 4 or not parts[2].isdecimal() or len(parts[3]) != 32:
            continue
        try:
            if private(folder) and 0 < int(parts[2]) <= 2**31-1:
                os.kill(int(parts[2]), 0)
                active.append(folder)
        except OSError:
            continue
    if len(active) != 1:
        return None
    return active[0]


def submit(name, args):
    folder = active_session()
    if not folder:
        return {"error": "Open one Linux Puffin Bay session with PUFFIN_MCP=1."}
    key = secrets.token_hex(16)
    temp, request, result = [folder / (key + ext) for ext in [".tmp", ".req", ".res"]]
    try:
        with temp.open("x", encoding="utf-8") as f:
            json.dump({"name": name, "arguments": args, "expiry": time.time() + 3}, f)
        temp.replace(request)
        deadline = time.monotonic() + 3.5
        while time.monotonic() < deadline:
            if result.is_file() and not result.is_symlink():
                with result.open("rb") as f:
                    return json.loads(f.read(65536))
            time.sleep(.025)
        return {"error": "Island did not reply. Inspect the scene before retrying."}
    finally:
        for path in [temp, request, result]:
            path.unlink(missing_ok=True)


def handle(req):
    if not isinstance(req, dict) or req.get("jsonrpc") != "2.0" or not isinstance(req.get("method"), str):
        return {"error": {"code": -32600, "message": "Invalid request"}}
    if "id" not in req:
        return None
    method = req["method"]
    params = req.get("params", {})
    if not isinstance(params, dict) or not isinstance(params.get("_meta", {}), dict):
        return {"error": {"code": -32602, "message": "Invalid params"}}
    version = params.get("_meta", {}).get("io.modelcontextprotocol/protocolVersion")
    if version is not None and version not in [MODERN, *LEGACY]:
        return {"error": {"code": -32022, "message": "Unsupported protocol version",
                          "data": {"supported": [MODERN, *LEGACY], "requested": version}}}
    if method == "initialize":
        preferred = params.get("protocolVersion")
        result = {"protocolVersion": preferred if preferred in LEGACY else LEGACY[0],
                  "serverInfo": INFO, "capabilities": CAPABILITIES}
    elif method == "server/discover":
        result = {"resultType": "complete", "supportedVersions": [MODERN, *LEGACY],
                  "_meta": {"io.modelcontextprotocol/serverInfo": INFO}, "capabilities": CAPABILITIES}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        name, args = params.get("name"), params.get("arguments", {})
        spec = next((t for t in TOOLS if t["name"] == name), None)
        if not spec:
            return {"error": {"code": -32602, "message": "Unknown tool"}}
        payload = {"error": "Invalid arguments."}
        if valid(spec["inputSchema"], args):
            try:
                if name in ("puffin_activity", "puffin_notify"):
                    # Local routing metadata, deliberately outside the tool schema.
                    token = os.environ.get("PUFFIN_CLIENT_TOKEN", "")
                    if token:
                        args = dict(args, _client=token)
                payload = submit(name, args)
            except (ValueError, OSError):
                payload = {"error": "Island communication failed. Inspect the scene before retrying."}
        result = {"isError": "error" in payload, "content": [{"type": "text", "text": json.dumps(payload)}]}
    else:
        return {"error": {"code": -32601, "message": "Unknown method"}}
    if version == MODERN:
        result["resultType"] = "complete"
    if method == "server/discover" or (version == MODERN and method == "tools/list"):
        # Discovery is static. Never cache the scene or the result of a placement.
        result.update(ttlMs=60000, cacheScope="private")
    return {"result": result}


def reject_constant(value):
    raise ValueError("Non-finite number in JSON")


if __name__ == "__main__":
    os.umask(0o077)
    for raw in sys.stdin.buffer:
        token = None
        try:
            msg = json.loads(raw, parse_constant=reject_constant)
            if isinstance(msg, dict):
                token = msg.get("id")
            reply = handle(msg)
        except (ValueError, RecursionError):
            reply = {"error": {"code": -32700, "message": "Invalid JSON"}}
        if reply is not None:
            print(json.dumps({"jsonrpc": "2.0", "id": token, **reply}), flush=True)
