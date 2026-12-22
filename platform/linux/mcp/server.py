#!/usr/bin/env python3
"""Local-only Puffin Bay MCP stdio server. No game data on stdout except RPC replies."""

import importlib.util
import json
import os
from pathlib import Path
import secrets
import stat
import sys
import time


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
MODERN = "2026-07-28"
LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
INFO = {"name": "puffin-bay", "version": "1.6.0"}
player_revision = ROOT / ".revision"
if player_revision.is_file():
    INFO["version"] = player_revision.read_text().strip()[:7] + "/dev"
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
         "identify a file shared through an enabled plugin. Never include paths, commands or message text.",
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


# Only the bundled source tree supplies executable MCP contributions.
sys.dont_write_bytecode = True


def load_module(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


authoring = load_module(HERE / "authoring_tools.py")
TOOLS.extend(authoring.tools(tool))
for group in ("game_tools", "world_tools", "workspace_tools"):
    TOOLS.extend(load_module(HERE / (group + ".py")).tools(tool))

PLUGINS = {}
PLUGIN_TOOLS = {}
bundled = ROOT / "game/plugins/bundled"
if not bundled.is_dir() and player_revision.is_file():
    # The prebuilt Linux archive ships the prepared game inside the release.
    bundled = ROOT / "build/island/plugins/bundled"
for adapter in sorted(bundled.glob("*/mcp.py")):
    module = load_module(adapter)
    PLUGINS[module.ID] = module
    for entry in module.tools(tool):
        PLUGIN_TOOLS[entry["name"]] = (module, entry)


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


def enabled_plugins():
    folder = active_session()
    if not folder:
        return {}
    path = folder / "plugins.json"
    try:
        if path.is_symlink():
            return {}
        with path.open("rb") as snapshot:
            ids = json.loads(snapshot.read(4096))
        if isinstance(ids, list):
            return {id_: PLUGINS[id_] for id_ in ids if isinstance(id_, str) and id_ in PLUGINS}
    except (ValueError, OSError):
        pass
    return {}


def list_tools(enabled):
    panels = [panel for module in enabled.values() for panel in module.PANELS]
    tools = TOOLS.copy()
    if panels:
        index = next(i for i, entry in enumerate(tools) if entry["name"] == "puffin_open_panel")
        entry = tools[index]
        schema = entry["inputSchema"]
        rule = schema["properties"]["panel"]
        tools[index] = {**entry, "inputSchema": {**schema, "properties": {
            **schema["properties"], "panel": {**rule, "enum": rule["enum"] + panels}}}}
    return tools + [entry for module, entry in PLUGIN_TOOLS.values() if module.ID in enabled]


def submit(name, args, limit=2048, *, wait_seconds=3.5):
    folder = active_session()
    if not folder:
        return {"error": "Open one Linux Puffin Bay session with agent tools enabled (game.session.agent_tools_enabled in game.toml)."}
    key = secrets.token_hex(16)
    temp, request, result = [folder / (key + ext) for ext in [".tmp", ".req", ".res"]]
    try:
        data = json.dumps({"name": name, "arguments": args, "expiry": time.time() + 3},
                          ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
        if len(data) > limit:
            return {"error": "Request is too large for the island inbox."}
        with temp.open("xb") as f:
            f.write(data)
        temp.replace(request)
        deadline = time.monotonic() + wait_seconds
        while time.monotonic() < deadline:
            if result.is_file() and not result.is_symlink():
                with result.open("rb") as f:
                    return json.loads(f.read(1048576))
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
                  "serverInfo": INFO, "capabilities": CAPABILITIES,
                  "instructions": " ".join([
                      authoring.INSTRUCTIONS,
                      *(module.INSTRUCTIONS for module in enabled_plugins().values()),
                      "For object removal use puffin_despawn with an ID from puffin_objects. "
                      "To clear an island or room, use puffin_clear_area with the current area ID "
                      "from puffin_area. Preview first, check the scope and report skipped pieces. "
                      "One puffin_history undo restores a batch."])}
    elif method == "server/discover":
        result = {"resultType": "complete", "supportedVersions": [MODERN, *LEGACY],
                  "_meta": {"io.modelcontextprotocol/serverInfo": INFO}, "capabilities": CAPABILITIES}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": list_tools(enabled_plugins())}
    elif method == "prompts/list":
        result = {"prompts": [module.PROMPT for module in enabled_plugins().values()]}
    elif method == "prompts/get":
        result = None
        for module in enabled_plugins().values():
            result = module.prompt(params.get("name"), params.get("arguments"))
            if result:
                break
        if not result:
            return {"error": {"code": -32602, "message": "Choose an available prompt and supply its arguments."}}
    elif method == "tools/call":
        name, args = params.get("name"), params.get("arguments", {})
        if not isinstance(name, str):
            return {"error": {"code": -32602, "message": "Unknown tool"}}
        plugin = PLUGIN_TOOLS.get(name)
        enabled = enabled_plugins() if plugin or name == "puffin_open_panel" else {}
        spec = plugin[1] if plugin else next((t for t in list_tools(enabled) if t["name"] == name), None)
        if not spec:
            return {"error": {"code": -32602, "message": "Unknown tool"}}
        content = []
        payload = {"error": "Invalid arguments."}
        if plugin and plugin[0].ID not in enabled:
            payload = {"error": f"Enable {plugin[0].NAME} in Settings → Integrations → Plugins in the running island."}
        elif valid(spec["inputSchema"], args):
            try:
                token = os.environ.get("PUFFIN_CLIENT_TOKEN", "")

                def report(activity):
                    if token:
                        # A successful operation can outlive its animation.
                        try:
                            submit("puffin_activity", dict(activity, _client=token))
                        except (ValueError, OSError):
                            pass

                if plugin:
                    payload, content = plugin[0].call(name, args, submit, report)
                elif name == "puffin_import_collection":
                    payload = authoring.import_collection(args, submit)
                else:
                    if token and name in ("puffin_activity", "puffin_notify", "puffin_confirm"):
                        args = dict(args, _client=token)
                    payload = submit(name, args)
                    if name == "puffin_authoring" and "error" not in payload:
                        payload["guide"] = str(HERE / "README.md")
                        payload["playable_character_guide"] = str(
                            HERE / "skills/puffin-bay/references/playable-character-clips.md")
                    if (name == "puffin_open_app" and args.get("new_window")
                            and payload.get("app") in ("chrome", "firefox") and payload.get("id")):
                        report({"status": "web", "browser": payload["id"]})
            except (ValueError, OSError):
                payload = {"error": "Island communication failed. Inspect the scene before retrying."}
        result = {"isError": "error" in payload,
                  "content": [{"type": "text", "text": json.dumps(payload)}, *content]}
    else:
        return {"error": {"code": -32601, "message": "Unknown method"}}
    if version == MODERN:
        result["resultType"] = "complete"
    if method == "server/discover" or (version == MODERN and method == "tools/list"):
        result.update(ttlMs=1000 if method == "tools/list" else 60000, cacheScope="private")
    return {"result": result}


def reject_constant(value):
    raise ValueError("Non-finite number in JSON")


def tutorial_command(argv):
    if len(argv) == 2 and argv[0] == "--tutorial-connect":
        tool, args = "puffin_confirm_tutorial_agent", {"code": argv[1]}
    elif len(argv) == 2 and argv[0] == "--tutorial-build" and argv[1] in ("preview", "place"):
        tool, args = "puffin_build_starter_village", {"preview": argv[1] == "preview"}
    else:
        print("Use --install-plugin FILE.zip, --tutorial-connect CODE, or --tutorial-build preview|place.", file=sys.stderr)
        return 2
    try:
        result = submit(tool, args)
    except (ValueError, OSError):
        result = {"error": "Couldn’t reach the island. Return to the lesson and try again."}
    print(json.dumps(result), flush=True)
    return int("error" in result)


def install_command(path):
    try:
        result = authoring.install_plugin(path, submit)
    except ValueError as error:
        result = {"error": str(error)}
    except OSError:
        result = {"error": "Couldn’t stage the plugin ZIP or communicate with the island."}
    print(json.dumps(result, ensure_ascii=False), flush=True)
    return int("error" in result)


if __name__ == "__main__":
    os.umask(0o077)
    if len(sys.argv) == 3 and sys.argv[1] == "--install-plugin":
        sys.exit(install_command(sys.argv[2]))
    if len(sys.argv) > 1:
        sys.exit(tutorial_command(sys.argv[1:]))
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
