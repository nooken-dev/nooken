extends RefCounted
## Local authoring uses bounded profile folders and the same plugin installer
## and Builder placement path as the player.
const SharedObjects := preload("res://features/objects/shared_objects.gd")
const Package := preload("res://plugins/host/package.gd")
const Release := preload("res://runtime/release_version.gd")
const INVALID := {"error": "Invalid authoring tool arguments."}
const FIELDS := {
    "nooken_authoring": [],
    "nooken_import_collection": ["collection", "ticket"],
    "nooken_shared_objects": ["collection", "refresh"],
    "nooken_plugins": ["id", "offset"],
    "nooken_install_plugin": ["filename", "digest", "replaces", "enable"],
    "nooken_run_plugin_command": ["id", "command"],
}


static func _valid(tool: String, args: Dictionary) -> bool:
    for key in args:
        if key not in FIELDS[tool]: return false
        var value: Variant = args[key]
        match key:
            "collection":
                if not SharedObjects.slug(value): return false
            "ticket":
                if not value is String or not Package._matches(value, "^\\.mcp-[a-z0-9_]{8}$"): return false
            "refresh", "enable":
                if not value is bool: return false
            "id":
                if (not value is String or value.length() > 80
                        or not Package._matches(value, "^[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+$")): return false
            "command":
                if not value is String or not Package._matches(value, "^[a-z][a-z0-9_-]{0,39}$"): return false
            "filename":
                if not value is String or not Package._matches(value, "^[A-Za-z0-9][A-Za-z0-9_.-]{0,94}\\.zip$"):
                    return false
            "digest", "replaces":
                if not value is String or value.length() != 64 or not value.is_valid_hex_number(false): return false
            "offset":
                if (not (value is int or value is float) or not is_finite(value) or value != floorf(value)
                        or value < 0 or value > 1000000): return false
    return true


static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    if not FIELDS.has(tool): return {}
    if not ("plugins" in game and game.plugins.has_method("agent_packages") and "shared_objects" in game.db):
        return {"error": "Open the full game to author collections and plugins."}
    if not _valid(tool, args): return INVALID
    var shared = game.db.shared_objects
    var plugins = game.plugins
    match tool:
        "nooken_authoring":
            var shared_dir: String = shared.directory
            var incoming_dir: String = plugins.plugin_uploads_directory()
            # A Windows presenter uses UNC paths on disk. The MCP client runs in Linux.
            if SharedObjects.Platform.hosted():
                shared_dir = game.db.native._linux(shared_dir)
                incoming_dir = game.db.native._linux(incoming_dir)
            return {"shared_objects": {"directory": shared_dir, "manifest_name": SharedObjects.MANIFEST,
                    "example": {"api": 1, "id": "seaside", "name": "Seaside",
                        "objects": [{"id": "bench", "name": "Seaside bench", "asset": "bench.glb"}]},
                    "format": "Call nooken_import_collection with local GLB paths, object IDs and names. "
                        + "Use static self-contained GLB 2.0 in metres, Y up. "
                        + "Optional type character is a static figure. Optional icon_path points to a PNG."},
                "plugins": {"directory": incoming_dir, "manifest_name": "plugin.json",
                    "api": Package.API, "permissions": Package.PERMISSIONS, "events": Package.EVENTS,
                    "format": "Put plugin.json at the ZIP root. For behavior use an import-free Wasm guest "
                        + "and the documented host events and permissions.",
                    "required_fields": ["id", "name", "version", "api", "min_game_version"]},
                "game_version": Release.current(),
                "revision": OS.get_environment("NOOKEN_BUILD_REVISION")}
        "nooken_import_collection":
            if not args.has_all(["collection", "ticket"]): return INVALID
            return game.publish_shared_objects(args.collection, args.ticket)
        "nooken_shared_objects":
            if args.get("refresh", false):
                if not args.has("collection"): return {"error": "Choose a collection ID to reload."}
                game.refresh_shared_objects(args.collection)
            if args.has("collection"): return shared.status(args.collection)
            var rows := []
            for id: String in shared.collections:
                var record: Dictionary = shared.collections[id]
                rows.append({"id": id, "name": record.name, "section": SharedObjects.PREFIX + id,
                    "count": record.kinds.size(), "error": record.error})
            return {"collections": rows}
        "nooken_plugins":
            var entries: Array[Dictionary] = plugins.agent_packages()
            if args.has("id"):
                for entry: Dictionary in entries:
                    if entry.id == args.id: return entry
                return {"error": "This plugin is not installed."}
            var start := int(args.get("offset", 0))
            var result := {"plugins": entries.slice(start, start + 20), "total": entries.size()}
            if start + 20 < entries.size(): result.next_offset = start + 20
            return result
        "nooken_install_plugin":
            if not args.has("filename"): return INVALID
            return plugins.agent_install_package(args.filename, args.get("digest", ""),
                args.get("replaces", ""), args.get("enable", false))
        "nooken_run_plugin_command":
            if not args.has_all(["id", "command"]): return INVALID
            var problem: String = plugins.run_command(args.id, args.command)
            return {"error": problem} if problem else {"queued": true}
    return INVALID
