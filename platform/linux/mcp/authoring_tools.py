"""Local transfers for live Builder collections and ZIP add-ons."""

import json
import os
from pathlib import Path
import re
import stat
import tempfile


INSTRUCTIONS = (
    "When asked to create a new 3D asset such as furniture or a character figure, "
    "make the static GLBs and call puffin_import_collection with their local paths and names. "
    "It creates a Builder collection or adds and updates selected models in it. "
    "Verify with puffin_shared_objects and puffin_build_catalog, "
    "then preview and place with puffin_build if requested. No game restart is needed. "
    "For a playable character, follow the playable_character_guide from puffin_authoring "
    "and package the animated GLB under playable_characters. "
    "For new behavior, use the documented plugin API. Build a ZIP, stage it in the "
    "directory from puffin_authoring, inspect and install it with puffin_install_plugin, "
    "then check puffin_plugins. Plugin permissions still use the game's review."
)


def tools(tool):
    def string(maximum, description, minimum=1):
        return {"type": "string", "minLength": minimum, "maxLength": maximum, "description": description}

    collection = string(20, "Collection ID, the folder name from collection.json.")
    plugin = string(80, "Dotted package ID from plugin.json or puffin_plugins.")
    digest = string(64, "Digest from inspection of this ZIP.", 64)
    replaces = string(64, "Installed digest returned by inspection when updating an existing plugin.", 64)
    local_path = string(4096, "Absolute path to a local file on the Linux host running Puffin Bay MCP.")
    model = {"type": "object", "additionalProperties": False, "required": ["id", "name", "glb_path"],
             "properties": {"id": string(20, "Stable object ID within this collection."),
                            "name": string(60, "Name shown in Builder."),
                            "glb_path": local_path, "icon_path": local_path,
                            "type": {"type": "string", "enum": ["model", "character"]}}}
    return [
        tool("puffin_authoring", "Discover where to publish new assets or install plugins for this game. "
             "Returns absolute directories in the game's environment, the collection manifest example, "
             "plugin API version, and local guides for authoring and playable character animation.", {}, [], True),
        tool("puffin_import_collection", "Import new GLB models into a named Builder collection now. "
             "Provide absolute local GLB paths and optional PNG icon paths. The game validates and saves "
             "the collection without restarting. Existing IDs get updated and omitted objects stay in "
             "the collection. Read puffin_build_catalog with the returned section to place the models.", {
                 "collection": collection, "name": string(48, "Display name of the collection in Builder."),
                 "objects": {"type": "array", "minItems": 1, "maxItems": 20, "items": model}},
             ["collection", "name", "objects"]),
        tool("puffin_shared_objects", "Check live Shared Objects collections. Pass collection for its "
             "load state, validation error, and Builder kinds. Files load automatically. Set refresh "
             "with a collection ID to import it immediately on request.", {
                 "collection": collection, "refresh": {"type": "boolean"}}, []),
        tool("puffin_plugins", "List game plugins, versions, permissions, available ZIP commands, "
             "and whether the host has activated them. Pass id for one plugin or follow next_offset.", {
                 "id": plugin, "offset": {"type": "integer", "minimum": 0, "maximum": 1000000}}, [], True),
        tool("puffin_install_plugin", "Inspect or install a ZIP from the Plugins/Incoming directory "
             "reported by puffin_authoring. Omit digest to validate and inspect without installing. "
             "To install, repeat with the returned digest. For an update, use a changed version and "
             "pass installed_digest as replaces. Choose enable=true to activate a package with no "
             "permissions immediately. Packages requesting permissions await review in Settings.", {
                 "filename": string(99, "ZIP filename in Plugins/Incoming, with no directories or URL."),
                 "digest": digest, "replaces": replaces, "enable": {"type": "boolean"}}, ["filename"],
             destructive=True),
        tool("puffin_run_plugin_command", "Run a command from an active ZIP plugin. Check "
             "puffin_plugins for command IDs and runtime errors after the queued call.", {
                 "id": plugin, "command": string(40, "Command ID listed by puffin_plugins.")}, ["id", "command"]),
    ]


def _read_asset(path, extension, limit):
    source = Path(path)
    if not source.is_absolute() or source.suffix.lower() != extension:
        raise ValueError(f"Supply an absolute path to a {extension} file.")
    try:
        with os.fdopen(os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as data:
            info = os.fstat(data.fileno())
            if stat.S_ISREG(info.st_mode) and 0 < info.st_size <= limit:
                contents = data.read(limit + 1)
                if 0 < len(contents) <= limit:
                    return contents
    except OSError:
        pass
    raise ValueError(f"Choose a regular, readable {extension} file of at most {limit // (1024 * 1024)} MiB.")


def install_plugin(path, submit):
    """Install a user-selected ZIP with the same review as the MCP tool."""
    package = _read_asset(Path(path).absolute(), ".zip", 16 * 1024 * 1024)
    profile = submit("puffin_authoring", {})
    if "error" in profile:
        return profile
    directory = Path(profile["plugins"]["directory"])
    if not directory.is_absolute() or not directory.is_dir():
        return {"error": "The game’s plugin staging directory is unavailable."}

    staged = None
    try:
        with tempfile.NamedTemporaryFile(prefix="puffin-install-", suffix=".zip", dir=directory, delete=False) as pending:
            staged = Path(pending.name)
            pending.write(package)
        arguments = {"filename": staged.name}
        preview = submit("puffin_install_plugin", arguments)
        if "error" in preview:
            return preview
        if preview["installed_digest"] and preview["installed_digest"] != preview["digest"]:
            return {"error": "A different version is installed. Open Settings → Integrations → Plugins to update it."}
        if preview["installed_digest"] == preview["digest"]:
            return dict(preview, message="This version is already installed.")
        result = submit("puffin_install_plugin", dict(arguments, digest=preview["digest"], enable=False))
        if "error" not in result:
            result["message"] = "Review and enable the plugin in Settings → Integrations → Plugins."
        return result
    finally:
        if staged:
            staged.unlink(missing_ok=True)


def import_collection(args, submit):
    def valid_id(value):
        return re.fullmatch(r"[a-z][a-z0-9_-]{0,19}", value)

    id_ = args["collection"]
    ids = [obj["id"] for obj in args["objects"]]
    if not valid_id(id_) or not all(map(valid_id, ids)) or len(ids) != len(set(ids)):
        return {"error": "Choose a collection ID and unique object IDs with up to 20 lowercase characters."}
    profile = submit("puffin_authoring", {})
    if "error" in profile:
        return profile
    directory = Path(profile["shared_objects"]["directory"])
    if not directory.is_absolute() or not directory.is_dir():
        return {"error": "The game’s Shared Objects directory is unavailable."}
    try:
        with tempfile.TemporaryDirectory(prefix=".mcp-", dir=directory) as temp:
            folder = Path(temp)
            prefix = folder.name.removeprefix(".")
            objects = []
            total = 0
            for index, obj in enumerate(args["objects"]):
                item = {"id": obj["id"], "name": obj["name"], "type": obj.get("type", "model")}
                for key, field, extension, limit in (
                        ("glb_path", "asset", ".glb", 8 * 1024 * 1024),
                        ("icon_path", "icon", ".png", 1024 * 1024)):
                    if key not in obj:
                        continue
                    contents = _read_asset(obj[key], extension, limit)
                    total += len(contents)
                    if total > 24 * 1024 * 1024:
                        return {"error": "A collection can reference at most 24 MiB of model and icon data."}
                    file = f"{prefix}-{index}{extension}"
                    (folder / file).write_bytes(contents)
                    item[field] = file
                objects.append(item)
            manifest = {"api": 1, "id": id_, "name": args["name"], "objects": objects}
            (folder / "collection.json").write_text(json.dumps(manifest, ensure_ascii=False), encoding="utf-8")
            return submit("puffin_import_collection", {"collection": id_, "ticket": folder.name}, wait_seconds=20.0)
    except ValueError as exc:
        return {"error": str(exc)}
    except OSError:
        return {"error": "Could not stage the model files in the game profile."}
