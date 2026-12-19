#!/usr/bin/env python3
"""Local-only Puffin Bay MCP stdio server. No game data on stdout except RPC replies."""

import base64
import importlib.util
import json
import os
from pathlib import Path
import secrets
import stat
import sys
import time


MODERN = "2026-07-28"
LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
INFO = {"name": "puffin-bay", "version": "1.6.0"}
CAPABILITIES = {"tools": {}, "prompts": {}}
X = {"type": "number", "minimum": -19, "maximum": 19}
Z = {"type": "number", "minimum": -15, "maximum": 15}
ANGLE = {"type": "number", "minimum": -180, "maximum": 180}
DECOR = ["flowers", "tulips", "bush", "rock", "lamp", "rug", "chair", "table"]


def tool(name, description, fields, required, read_only=False, *, destructive=False):
    return {
        "name": name, "description": description,
        "inputSchema": {"type": "object", "properties": fields, "required": required,
                        "additionalProperties": False},
        "annotations": {"readOnlyHint": read_only, "destructiveHint": destructive,
                        "idempotentHint": read_only, "openWorldHint": False},
    }


TOOLS = [
    tool("puffin_scene", "Read island weather, lighting, area bounds, player location, visible screen poses "
         "and up to 128 floor decorations. Coordinates are world metres, Y points up. "
         "Angles are degrees. No filenames, window titles or pixels.", {}, [], True),
    tool("puffin_activity", "Show what your live agent is doing on the island. Use one status "
         "per meaningful change. Report needs_input to approach the player, ready on completion, "
         "idle to leave. Omit screen from a game-launched agent. Otherwise choose the game screen "
         "hosting T3 Code, Codex or OpenCode. With web, pass browser to project your own live "
         "same-desk browser window ID from puffin_workspace. Omit browser for text searches. "
         "The managed T3 preview follows agent control automatically. With read or search, source can "
         "identify a puffin_meeting_sources file. Never include paths, commands or message text.",
         {"status": {"type": "string", "enum": ["think", "plan", "search", "read", "carry", "edit",
                      "command", "web", "tool", "reply", "needs_input", "ready", "failed", "idle"]},
          "screen": {"type": "integer", "minimum": 1},
          "browser": {"type": "string", "minLength": 24, "maxLength": 24},
          "source": {"type": "string", "minLength": 24, "maxLength": 24}}, ["status"]),
    tool("puffin_confirm", "Ask the player one ordinary yes/no question with an in-world button. "
         "Send prompt once. Poll every few seconds with the returned request ID instead of prompt. "
         "Use the same agent screen or omit it in a managed app. Only accepted means yes. "
         "Pending expires after 90 seconds. A declined, expired or missing request is not consent. "
         "Never use this for credentials, permissions or sandbox approval.",
         {"screen": {"type": "integer", "minimum": 1},
          "prompt": {"type": "string", "minLength": 1, "maxLength": 140},
          "request": {"type": "string", "minLength": 32, "maxLength": 32}}, []),
    tool("puffin_notify", "Show a short in-game status when an agent task finishes or needs input. "
         "This does not focus an app. Optionally identify an existing screen.",
         {"status": {"type": "string", "enum": ["ready", "needs_input", "failed"]},
          "screen": {"type": "integer", "minimum": 1}}, ["status"]),
    tool("puffin_move_screen", "Move one visible, unfocused monitor in this session. Read puffin_scene "
         "first. Keep its center in view and face the camera. Tilt up or down by at most 20 degrees. "
         "Positive pitch faces down. Omitted angles and scale are preserved.",
         {"screen": {"type": "integer", "minimum": 1},
          "x": X, "z": Z, "y": {"type": "number", "minimum": 0, "maximum": 15},
          "yaw": ANGLE, "pitch": {"type": "number", "minimum": -20, "maximum": 20},
          "roll": {"type": "number", "minimum": 0, "maximum": 0}, "scale": {"type": "number", "minimum": .18, "maximum": 4}},
         ["screen", "x", "y", "z"]),
    tool("puffin_place_decor", "Add one saved decoration in the current area. Requires "
         "a free spot. Use Ctrl+Z in the world to undo.",
         {"kind": {"type": "string", "enum": DECOR}, "x": X, "z": Z}, ["kind", "x", "z"]),
]


# Load only the fixed modules installed beside this adapter. A working directory
# supplied by a client must never select a plugin or shadow these names.
sys.dont_write_bytecode = True
for group in ("game_tools", "world_tools", "workspace_tools", "meeting_tools", "source_tools"):
    path = Path(__file__).resolve().with_name(group + ".py")
    spec = importlib.util.spec_from_file_location(group, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    TOOLS.extend(module.tools(tool))
    if group == "meeting_tools":
        meetings = module


def valid(schema, args):
    if not isinstance(args, dict) or not set(schema["required"]) <= args.keys():
        return False
    fields = schema["properties"]
    return all(k in fields and valid_value(fields[k], v) for k, v in args.items())


def valid_value(rule, value):
    kind = rule["type"]
    if "enum" in rule and value not in rule["enum"]:
        return False
    if kind == "object":
        return valid(rule, value)
    if kind == "array":
        if not isinstance(value, list) or len(value) < rule["minItems"]:
            return False
        if "maxItems" in rule and len(value) > rule["maxItems"]:
            return False
        if not all(valid_value(rule["items"], v) for v in value):
            return False
        return not rule.get("uniqueItems") or len(set(value)) == len(value)
    if kind == "boolean":
        return type(value) is bool
    if kind == "string":
        if not isinstance(value, str) or not rule.get("minLength", 0) <= len(value) <= rule.get("maxLength", 256):
            return False
        whitespace = "\n\r\t" if rule.get("contentMediaType") == "text/plain" else ""
        return all(ch.isprintable() or ch in whitespace for ch in value)
    if kind in ("integer", "number"):
        return (type(value) in (int, float) and rule["minimum"] <= value <= rule.get("maximum", value)
                and (kind != "integer" or type(value) is int or value.is_integer()))
    return False


def private(path):
    info = path.lstat()
    return stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o700


def active_session():
    # Codex can start a stdio adapter with a restricted environment. The
    # standard same-user runtime is safe only after the same checks as XDG.
    # Never replace an explicitly configured (including invalid) directory.
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    try:
        if not runtime.is_absolute() or not private(runtime):
            return None
    except OSError:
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
        return {"error": "Open one Linux Puffin Bay session with agent tools enabled (game.session.agent_tools_enabled in game.toml)."}
    key = secrets.token_hex(16)
    temp, request, result = [folder / (key + ext) for ext in [".tmp", ".req", ".res"]]
    try:
        data = json.dumps({"name": name, "arguments": args, "expiry": time.time() + 3},
                          ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
        large = ("puffin_prepare_meeting", "puffin_meeting_material", "puffin_furnish", "puffin_upload_artwork")
        limit = 131072 if name in large else 2048
        if len(data) > limit:
            return {"error": "Request is too large for the island inbox."}
        with temp.open("xb") as f:
            f.write(data)
        temp.replace(request)
        deadline = time.monotonic() + 3.5
        while time.monotonic() < deadline:
            if result.is_file() and not result.is_symlink():
                with result.open("rb") as f:
                    return json.loads(f.read(1048576))
            time.sleep(.025)
        return {"error": "Island did not reply. Inspect the scene before retrying."}
    finally:
        for path in [temp, request, result]:
            path.unlink(missing_ok=True)


def upload_artwork(args):
    # Keep the island inbox bounded even for large designs. The game only
    # publishes an image handle once the background decoder has succeeded.
    if set(args) not in ({"svg"}, {"data"}):
        return {"error": "Supply either svg or data."}
    svg = "svg" in args
    if svg and len(args["svg"].encode()) > 524288:
        return {"error": "Use an SVG of at most 512 KiB."}
    name = "puffin_upload_artwork"
    if len(json.dumps(args, ensure_ascii=False).encode()) < 120000:
        reply = submit(name, args)
    else:
        encoded = base64.b64encode(args["svg"].encode()).decode("ascii") if svg else args["data"]
        if not encoded.isascii():
            return {"error": "Use plain base64 image data."}
        part = 114688
        ref = {}
        for start in range(0, len(encoded), part):
            reply = submit(name, {**ref, "chunk": encoded[start:start + part], "svg_text": svg,
                                  "last": start + part >= len(encoded)})
            if "upload" not in reply:
                break
            ref = {"upload": reply["upload"]}
    deadline = time.monotonic() + 12
    while reply.get("pending") and time.monotonic() < deadline:
        time.sleep(.1)
        reply = submit(name, {"request": reply["request"]})
    if reply.get("pending"):
        return {"error": "The island is still processing that image. Try a simpler design."}
    return reply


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
                  "serverInfo": INFO, "capabilities": CAPABILITIES,
                  "instructions": (meetings.INSTRUCTIONS + " For object removal use puffin_despawn with an "
                                   "ID from puffin_objects. To clear an island or room, use puffin_clear_area "
                                   "with the current area ID from puffin_area. Preview first, check the scope "
                                   "and report skipped pieces. One puffin_history undo restores a batch.")}
    elif method == "server/discover":
        result = {"resultType": "complete", "supportedVersions": [MODERN, *LEGACY],
                  "_meta": {"io.modelcontextprotocol/serverInfo": INFO}, "capabilities": CAPABILITIES}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "prompts/list":
        result = {"prompts": [meetings.PROMPT]}
    elif method == "prompts/get":
        result = meetings.prompt(params.get("name"), params.get("arguments"))
        if not result:
            return {"error": {"code": -32602, "message": "Choose prepare_meeting and supply a brief."}}
    elif method == "tools/call":
        name, args = params.get("name"), params.get("arguments", {})
        spec = next((t for t in TOOLS if t["name"] == name), None)
        if not spec:
            return {"error": {"code": -32602, "message": "Unknown tool"}}
        payload = {"error": "Invalid arguments."}
        if valid(spec["inputSchema"], args):
            try:
                token = os.environ.get("PUFFIN_CLIENT_TOKEN", "")
                if name in ("puffin_activity", "puffin_notify", "puffin_confirm"):
                    # Local routing metadata, deliberately outside the tool schema.
                    if token:
                        args = dict(args, _client=token)
                payload = upload_artwork(args) if name == "puffin_upload_artwork" else submit(name, args)
                if token and "error" not in payload:
                    report = None
                    if (name == "puffin_open_app" and args.get("new_window")
                            and payload.get("app") in ("chrome", "firefox") and payload.get("id")):
                        report = {"status": "web", "browser": payload["id"]}
                    if name == "puffin_read_source":
                        report = {"status": "read", "source": args["source"]}
                    if report:
                        # Never turn a successful launch/read into a retryable error.
                        try:
                            submit("puffin_activity", dict(report, _client=token))
                        except (ValueError, OSError):
                            pass
                if name == "puffin_read_source":
                    deadline = time.monotonic() + 5
                    while payload.get("pending") and time.monotonic() < deadline:
                        time.sleep(.15)
                        payload = submit(name, args)
            except (ValueError, OSError):
                payload = {"error": "Island communication failed. Inspect the scene before retrying."}
        image = payload.pop("image", None) if name == "puffin_read_source" else None
        result = {"isError": "error" in payload, "content": [{"type": "text", "text": json.dumps(payload)}]}
        if image:
            result["content"].append(image)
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
