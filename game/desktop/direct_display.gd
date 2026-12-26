extends RefCounted
## Exclusive path for one opaque, 1:1 fullscreen app. The same game window
## owns input throughout. Any ambiguity about size, UI or ownership returns
## to normal texture composition. Never forward native handles through RPC.

var slot := -1
var submitted := 0
var _available := false
var _retry := 0
var _feeds
var _enabled := true
var _saved_limit := 0
var _active_limit := 0
var _typing_until := 0
var _restore_sync := false

func setup(feeds) -> void:
    _feeds = feeds
    _available = OS.get_name()=="Linux" and DisplayServer.get_name()=="Wayland" \
        and OS.get_environment("NOOKEN_DOZEN")=="1" and OS.get_environment("NOOKEN_WSLG")=="1" \
        and RenderingServer.get_current_rendering_driver_name().to_lower()=="vulkan" \
        and OS.get_environment("NOOKEN_DIRECT_WAYLAND")=="1" \
        and OS.get_environment("NOOKEN_SERVE")!="1" and _feeds.native.has_method("desktop_present") \
        and not "--render-thread" in OS.get_cmdline_args() \
        and int(ProjectSettings.get_setting("rendering/driver/threads/thread_model",1))!=2

func _eligible(id: int) -> bool:
    if not _available or id<0 or _feeds.stats.visible or _feeds.cursor.needs_canvas(): return false
    var app = _feeds.app
    var root: Window = app.get_window()
    if root.mode!=Window.MODE_FULLSCREEN or not root.visible or not app.initialized: return false
    if app.ui.play.is_visible_in_tree() or app.ui.instruction.is_visible_in_tree() or app.modules.media.pip_visible: return false
    if app.mode or app.busy or app.checking_quit or is_instance_valid(app.file_picker) or is_instance_valid(app.share_picker): return false
    if is_instance_valid(app.ui.toast_node) and app.ui.toast_node.is_visible_in_tree(): return false
    var space = app.monitors.workspace
    if not space or not space.showing or space.fullscreen_id!=id or space.palette.visible or space.dock.visible: return false
    if not space.native_windows.pictures.is_empty(): return false
    if not space.views.has(id): return false
    var view = space.views[id]
    var frame := Rect2i(Vector2i.ZERO,root.size)
    if not view.is_visible_in_tree() or view.resizing() or view._status.visible or view.edge_actions_visible() or view._settle_progress < 1.: return false
    if view.source!=frame or view.display_rect!=Rect2(frame): return false
    var info: Dictionary = _feeds.info(id)
    return info.get("state")=="live" and not info.get("suspended",false) \
        and Vector2i(info.width,info.height)==root.size

# Focus only changes the clock. Releasing and reacquiring the same surface
# would force a Vulkan redraw while its final Wayland buffer is still busy.
func focus_changed(quiet: bool) -> void:
    _typing_until = 0
    if slot<0: return
    if Engine.max_fps!=_active_limit: _saved_limit = Engine.max_fps
    var hz := DisplayServer.screen_get_refresh_rate(_feeds.get_window().current_screen)
    var cap := roundi(hz) if is_finite(hz) and hz>=30. else 60
    _active_limit = mini(_saved_limit,cap) if _saved_limit>0 else cap
    # Quiet mode already paces the loop on its own refresh clock.
    if quiet: _active_limit = _saved_limit
    Engine.max_fps = _active_limit

# While Direct owns the surface there is no GPU render loop. Sample the
# seat sooner between letters, respecting any user-specified frame limit.
func typing_burst(until: int) -> void:
    if slot<0 or Engine.max_fps!=_active_limit or _saved_limit>0: return
    _typing_until = until
    _active_limit = 660
    Engine.max_fps = _active_limit


func stop() -> void:
    _typing_until = 0
    if slot<0: return
    var last := slot
    slot = -1
    RenderingServer.render_loop_enabled = _enabled
    if Engine.max_fps == _active_limit: Engine.max_fps = _saved_limit
    _feeds.native.desktop_present(last,Vector2i.ZERO)
    if _restore_sync and DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_MAILBOX:
        DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
    _restore_sync = false

func update(covered: Dictionary) -> int:
    if not _available: return -1
    if _typing_until and Time.get_ticks_usec() >= _typing_until:
        focus_changed(_feeds.app.work_focus.active)
    var id: int = _feeds.active
    if slot>=0 and slot!=id: stop()
    if Time.get_ticks_msec()<_retry or not _eligible(id) or covered.has(id):
        stop()
        return -1
    if slot<0:
        _enabled = RenderingServer.render_loop_enabled
        if not _enabled: return -1
        # Supersede VSync only while there is no swapchain present. Keep
        # the original game simulation and audio running outside Focus.
        # Godot emulates VSync on legacy Wayland hosts by waiting for the
        # previous GPU frame. A static SHM client has no GPU frame to wait for.
        _restore_sync = DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_ENABLED
        if _restore_sync: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)
        _saved_limit = Engine.max_fps
        _active_limit = _saved_limit
        slot = id
        focus_changed(_feeds.app.work_focus.active)
        RenderingServer.render_loop_enabled = false
    var begin := Time.get_ticks_usec()
    var size: Vector2i = _feeds.get_window().size
    var serial: int = _feeds.native.desktop_present(id,size)
    if serial<0:
        stop()
        _retry = Time.get_ticks_msec()+1500
        return -1
    if serial>0:
        _feeds.clients[id].frames = serial
        submitted += 1
        if _feeds.stats.enabled:
            _feeds.stats.received(id,size,-2000000,begin,Time.get_ticks_usec()-begin)
    return id
