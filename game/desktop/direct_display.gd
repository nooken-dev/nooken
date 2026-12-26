extends RefCounted
## Exclusive path for one opaque, 1:1 fullscreen app. The same game window
## owns input throughout. Any ambiguity about size, UI or ownership returns
## to normal texture composition. Never forward native handles through RPC.

var _feeds
var _display
var _available: bool:
    get: return _display != null
    set(value):
        if value and not _display:
            _display = ClassDB.instantiate(&"LandsideDirectDisplay")
        elif not value and _display:
            stop()
            _display = null

var slot: int:
    get: return _display.slot() if _display else -1
var submitted: int:
    get: return _display.submitted() if _display else 0
var _retry: int:
    get: return _display.retry() if _display else 0
var _saved_limit: int:
    get: return _display.saved_limit() if _display else 0
var _active_limit: int:
    get: return _display.active_limit() if _display else 0
var _typing_until: int:
    get: return _display.typing_until() if _display else 0
var _restore_sync: bool:
    get: return _display != null and _display.restore_sync()


func setup(feeds) -> void:
    _feeds = feeds
    _available = OS.get_name()=="Linux" and DisplayServer.get_name()=="Wayland" \
        and OS.get_environment("PUFFIN_DOZEN")=="1" and OS.get_environment("PUFFIN_WSLG")=="1" \
        and RenderingServer.get_current_rendering_driver_name().to_lower()=="vulkan" \
        and OS.get_environment("PUFFIN_DIRECT_WAYLAND")=="1" \
        and OS.get_environment("PUFFIN_SERVE")!="1" and _feeds.native.has_method("desktop_present") \
        and not "--render-thread" in OS.get_cmdline_args() \
        and int(ProjectSettings.get_setting("rendering/driver/threads/thread_model",1))!=2


func _eligible(id: int) -> bool:
    if not _display: return false
    var app = _feeds.app
    if not app.initialized: return false
    var space = app.monitors.workspace
    if not space: return false
    var root: Window = app.get_window()
    var visible: bool = root.visible and space.showing
    var overlay: bool = space.palette.visible or space.dock.visible or not space.native_windows.pictures.is_empty()
    if not _display.fullscreen(id, space.fullscreen_id, root.mode == Window.MODE_FULLSCREEN, visible, overlay):
        return false
    var view = space.views.get(id)
    var info = _feeds.clients.get(id)
    if not view or not info: return false
    var drawing: bool = view.in_transition() or view.resizing() or not view.is_visible_in_tree() \
        or view._status.visible or view.edge_actions_visible() or _needs_canvas(app)
    var pixels := Vector2i(info.get("width", 0), info.get("height", 0))
    return _display.eligible(root.size, view.source, view.display_rect, pixels,
        info.get("state") == "live", info.get("suspended", false), drawing)


func _needs_canvas(app) -> bool:
    return _feeds.stats.visible or _feeds.cursor.needs_canvas() or app.mode or app.busy or app.checking_quit \
        or app.ui.play.is_visible_in_tree() or app.ui.instruction.is_visible_in_tree() or app.modules.media.pip_visible \
        or is_instance_valid(app.file_picker) or is_instance_valid(app.share_picker) \
        or (is_instance_valid(app.ui.toast_node) and app.ui.toast_node.is_visible_in_tree())


func _refresh_rate() -> float:
    return DisplayServer.screen_get_refresh_rate(_feeds.get_window().current_screen)


# Changing pace on the same surface must leave the last busy Wayland buffer alive.
func focus_changed(quiet: bool) -> void:
    if slot < 0: return
    var limit: int = _display.focus_changed(Engine.max_fps, _refresh_rate(), quiet)
    if limit >= 0: Engine.max_fps = limit


func typing_burst(until: int) -> void:
    if not _display: return
    var limit: int = _display.typing_burst(Engine.max_fps, until)
    if limit >= 0: Engine.max_fps = limit


func _acquire(id: int) -> bool:
    var synchronized := DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED
    if not _display.acquire(id, RenderingServer.render_loop_enabled, synchronized,
            Engine.max_fps, _refresh_rate(), _feeds.app.work_focus.active):
        return false
    # Legacy Wayland hosts may wait for a GPU frame that a static software client never submits.
    if _restore_sync: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)
    Engine.max_fps = _active_limit
    RenderingServer.render_loop_enabled = false
    return true


func stop() -> void:
    if slot < 0: return
    var release: Dictionary = _display.release(Engine.max_fps)
    RenderingServer.render_loop_enabled = true
    if release.has("limit"): Engine.max_fps = release.limit
    _feeds.native.desktop_present(release.slot, Vector2i.ZERO)
    if release.sync and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_MAILBOX:
        DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)


func update(covered: Dictionary) -> int:
    if not _display: return -1
    var id: int = _feeds.active
    var step: int = _display.poll(id, covered.has(id), Time.get_ticks_usec())
    if step == _display.IDLE: return -1
    if step == _display.REPLACE: stop()
    if step == _display.RELEASE or not _eligible(id):
        stop()
        return -1
    if step == _display.ACQUIRE or step == _display.REPLACE:
        if not _acquire(id): return -1
    elif step == _display.REFRESH:
        focus_changed(_feeds.app.work_focus.active)

    var begin := Time.get_ticks_usec()
    var size: Vector2i = _feeds.get_window().size
    var serial: int = _feeds.native.desktop_present(id, size)
    if serial == 0: return id
    if not _display.complete(serial, Time.get_ticks_msec()):
        stop()
        return -1
    _feeds.clients[id].frames = serial
    if _feeds.stats.enabled:
        _feeds.stats.received(id, size, -2000000, begin, Time.get_ticks_usec() - begin)
    return id
