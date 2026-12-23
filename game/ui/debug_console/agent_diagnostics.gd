extends RefCounted
## Read live game diagnostics through the existing local MCP connection.
const Logs = preload("res://ui/debug_console/logs.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Workspace = preload("res://desktop/agent_workspace.gd")
const TOOLS := ["puffin_debug_logs", "puffin_debug_metrics", "puffin_debug_window"]
const LEVELS := ["info", "warning", "error"]
const INVALID := {"error": "Invalid diagnostics arguments."}


static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    match tool:
        "puffin_debug_logs": return _logs(game, args)
        "puffin_debug_metrics": return _metrics(game) if args.is_empty() else INVALID
        "puffin_debug_window": return _window(game, args)
    return INVALID


static func _integer(value: Variant, maximum: int, minimum := 0) -> bool:
    return (value is int or value is float) and is_finite(value) and minimum <= value and value <= maximum and int(value) == value


static func _text(value: Variant, length: int) -> bool:
    return value is String and value.length() <= length and value == value.strip_escapes()


static func _logs(game, args: Dictionary) -> Dictionary:
    for key in args:
        if key not in ["after", "limit", "query", "min_level", "source"]: return INVALID
    var query = args.get("query", "")
    var limit = args.get("limit", 24)
    var source = args.get("source", "all")
    var minimum := LEVELS.find(args.get("min_level", "info"))
    if not _integer(limit, 40, 1) or not _text(query, 160) or source not in ["all", "game", "engine", "terminal"] or minimum < 0:
        return INVALID
    var sharing: bool = game.modules.has("agent_access") and game.modules.agent_access.engine_logs
    if source in ["engine", "terminal"] and not sharing:
        return {"error": L10n.text("The player can share engine and terminal logs in Settings > Integrations > Agent access.")}
    var logs := Logs.start() as Logs
    var update := logs.snapshot(-1)
    var entries: Array[Dictionary] = update.entries
    var oldest: int = entries[0].sequence if entries else update.version + 1
    var newest: int = update.version
    var after := newest
    var reset := false
    if args.has("after"):
        if not _text(args.after, 40): return INVALID
        var cursor: PackedStringArray = args.after.split(":")
        if cursor.size() != 2 or cursor[0].length() != 16 or not cursor[0].is_valid_hex_number(false) \
                or not cursor[1].is_valid_int() or int(cursor[1]) < 0:
            return INVALID
        reset = cursor[0] != logs.session or int(cursor[1]) > newest
        if not reset: after = int(cursor[1])
    var fell_behind := after < oldest - 1
    var following := args.has("after") and not reset
    var results: Array[Dictionary] = []
    # Tail the newest matches initially. Later calls resume in ascending order
    # and advance across filtered messages, even when there are no matches.
    var index := maxi(0, after - oldest + 1) if following else entries.size() - 1
    var through := newest
    while index >= 0 and index < entries.size():
        var entry := entries[index]
        var shared: bool = entry.source == "game" or sharing
        if shared and (source == "all" or entry.source == source) and entry.level >= minimum \
                and (not query or entry.message.findn(query) >= 0):
            results.append({"sequence": entry.sequence, "time": entry.time, "source": entry.source,
                "level": LEVELS[entry.level], "message": entry.message})
            if results.size() >= int(limit):
                if following: through = entry.sequence
                break
        index += 1 if following else -1
    if not following: results.reverse()
    return {"entries": results, "cursor": "%s:%d" % [logs.session, through],
        "more": through < newest, "history_gap": fell_behind, "cursor_reset": reset,
        "retained": entries.size(), "engine_logs_shared": sharing}


static func _metrics(game) -> Dictionary:
    var result := {"uptime_ms": Time.get_ticks_msec(), "fps": Engine.get_frames_per_second(),
        "game_frames": Engine.get_frames_drawn(),
        "process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000,
        "physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000,
        "draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
        "video_memory_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
        "nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
        "game_busy": game.busy, "panel": game.mode if game.mode else "island",
        "save_revision": game.db.revision, "display_driver": DisplayServer.get_name(),
        "rendering_method": RenderingServer.get_current_rendering_method(),
        "render_loop": RenderingServer.render_loop_enabled,
        "window_px": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]}
    if game.modules.has("app_library"):
        var feeds = game.feeds
        result.desktop = {"running": feeds.running, "bound_screens": feeds.clients.size(),
            "focused_screen": feeds.active + 1 if feeds.active >= 0 else null,
            "direct_screen": feeds.direct.slot + 1 if feeds.direct.slot >= 0 else null}
        if feeds.stats.enabled and feeds.stats.latest:
            result.desktop.last_interval = feeds.stats.latest
    return result


static func _window(game, args: Dictionary) -> Dictionary:
    for key in args:
        if key not in ["window", "app", "width", "height", "focused", "after_frame"]: return INVALID
    if args.has("window") == args.has("app") or args.has("width") != args.has("height"): return INVALID
    if args.has("window") and (not _text(args.window, 24) or args.window.length() != 24 or not args.window.is_valid_hex_number(false)):
        return INVALID
    if args.has("app") and (not _text(args.app, 160) or not args.app.strip_edges()): return INVALID
    if args.has("width") and (not _integer(args.width, 8192, 1) or not _integer(args.height, 4320, 1)): return INVALID
    if args.has("after_frame") and not _integer(args.after_frame, 9007199254740991): return INVALID
    if args.has("focused") and not args.focused is bool: return INVALID
    if not game.modules.has("app_library"): return {"error": L10n.text("Hosted window diagnostics require the Linux app desktop.")}
    var space = game.monitors.workspace
    var feeds = game.feeds
    var windows := []
    for info: Dictionary in space.all_windows():
        var id := str(info.token).sha256_text().left(24)
        var app_name := Apps.display_name(info.kind)
        if id == args.get("window") or (args.has("app") and args.app.to_lower() in [info.kind.to_lower(), app_name.to_lower()]):
            windows.append(info)
    if windows.size() > 1:
        return {"error": L10n.text("Several windows match. Use a window ID from puffin_workspace.")}
    if not windows:
        return {"found": false, "reason": "No matching hosted window. Check puffin_workspace or puffin_list_apps."}

    var info: Dictionary = windows[0]
    var result := Workspace._item(game, space, info)
    var slot: int = space.slot_for(info.token)
    var frames := int(info.get("frames", 0))
    var width := int(info.get("width", 0))
    var height := int(info.get("height", 0))
    var direct: bool = slot >= 0 and feeds.direct.slot == slot
    var texture: Texture2D = feeds.images.get(slot)
    result.found = true
    result.name = Apps.display_name(info.kind).left(120)
    result.protocol = info.get("protocol", "unknown")
    result.mapped = info.get("mapped")
    result.minimized = info.get("minimized", false)
    result.capture = {"transport": info.get("path", ""), "buffer_px": [width, height],
        "frames": frames, "received": int(info.get("received", 0)), "dropped": int(info.get("dropped", 0)),
        "texture_px": [int(texture.get_width()), int(texture.get_height())] if texture else null,
        "direct": direct}
    var view = space.views.get(slot)
    result.resize_pending = view.resizing() if view else false
    var checks := {}
    if args.has("width"):
        checks.buffer_size = frames > 0 and width == int(args.width) and height == int(args.height)
    if args.has("focused"): checks.focus = result.focused == args.focused
    if args.has("after_frame"): checks.new_frame = frames > int(args.after_frame)
    if checks:
        result.checks = checks
        result.passed = checks.values().all(func(passed): return passed)
    return result
