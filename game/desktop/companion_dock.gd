extends Window
## One game viewport per output for the island, app windows, dock and menus.

const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const WindowDock := preload("res://desktop/window_dock.gd")
const Windows := preload("res://desktop/companion_windows.gd")
const Camera := preload("res://desktop/companion_camera.gd")
const Config := preload("res://config/game_config.gd")

static var _wallpaper: Texture2D

var menu_canvas := CanvasLayer.new()
var apps := Windows.new()
var camera: Camera
var windows := {}
var workspaces: Array = []
var active_workspace := -1
var active_window := -1
var dock: WindowDock
var connector := ""
var _displays
var _space
var _app
var _panel := {}
var _modal := false
var _layered := false
var _fallback_rect := {}
var _paint_until := 0
var _frame_requested := false
var _backdrop := ColorRect.new()
var _picture := TextureRect.new()
var _background := {"mode": ""}


func setup(displays, output: String, workspace, rect: Dictionary) -> void:
    _displays = displays
    _space = workspace
    _app = workspace.desk.app
    connector = output
    hide()
    force_native = true
    borderless = true
    unfocusable = true
    disable_3d = true
    world_3d = _app.get_viewport().find_world_3d()
    physics_object_picking = false
    theme = U.theme()
    # Sway uses this title to map the borderless workspace to its output.
    title = "Nooken workspace · " + output
    size = Vector2i(rect.width, rect.height)
    # Player updates can reuse a Godot binary built before the metadata rename.
    # Supply both sets before show() so either engine can create a layer surface.
    set_meta("_nooken_layer_output", output)
    set_meta("_nooken_layer_overlay", true)
    set_meta("_puffin_layer_output", output)
    set_meta("_puffin_layer_overlay", true)
    _displays.add_child(self)
    add_child(_backdrop)
    _backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _backdrop.color = Color.BLACK
    U.fill(_backdrop)
    _backdrop.add_child(_picture)
    _picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    U.fill(_picture)
    add_child(apps)
    apps.setup(self, workspace)
    dock = WindowDock.new()
    add_child(dock)
    dock.setup(_space, self)
    add_child(menu_canvas)
    menu_canvas.layer = _app.ui.LAUNCHER_LAYER
    size_changed.connect(_repaint)
    window_input.connect(_input_event)
    mouse_exited.connect(_repaint)
    mouse_exited.connect(_leave_pointer)
    close_requested.connect(_displays.drop_dock.bind(connector).call_deferred)


func present(panel: Dictionary, edge: String, modal: bool) -> void:
    var should_show: bool = panel.get("visible", false)
    if not should_show:
        if visible: hide()
        disable_3d = true
        return
    if not visible:
        _fallback_rect = {}
        unfocusable = true
        set_meta("_nooken_layer_ready", false)
        set_meta("_puffin_layer_ready", false)
        show()
        _layered = get_meta("_nooken_layer_ready", false) or get_meta("_puffin_layer_ready", false)
        if not _layered:
            DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED, get_window_id())
        sync_camera_coverage()
        _repaint()
    if not _layered and _fallback_rect != panel.rect:
        _place_fallback(panel.rect)
    if panel != _panel or edge != dock.edge or dock.source_revision != Apps.revision or dock.source_config != _space.dock.config_revision:
        _panel = panel
        refresh_tasks()
    refresh_input(modal)


func set_background(background: Dictionary, start: Variant = null) -> void:
    if background == _background and not start is Transform3D: return
    _background = background
    var mode: String = background.get("mode", "camera")
    if mode == "camera":
        if not is_instance_valid(camera):
            camera = Camera.new()
            add_child(camera)
            camera.setup(_app.stage.camera, _displays._parked(connector), start)
            camera.viewpoint_changed.connect(_displays._remember_pose.bind(connector))
            scaling_3d_scale = Config.number("display.companion", "camera_scale", 1., .4, 1.)
            if RenderingServer.get_current_rendering_method() != "gl_compatibility":
                screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
            RenderingServer.viewport_set_positional_shadow_atlas_size(get_viewport_rid(), 0, false)
        elif start is Transform3D:
            camera.global_transform = start
        if start is Transform3D: camera.park()
    elif is_instance_valid(camera):
        camera.clear_current(false)
        camera.queue_free()
        camera = null
    _backdrop.visible = mode != "camera"
    _backdrop.color = Color.from_string(background.get("color", "#000000"), Color.BLACK)
    _picture.visible = mode == "wallpaper"
    if _picture.visible:
        if not _wallpaper:
            var image := Image.new()
            if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes("res://assets/art/samples/Pier.bin")) == OK:
                _wallpaper = ImageTexture.create_from_image(image)
        _picture.texture = _wallpaper
    sync_camera_coverage()
    _repaint()


func sync_camera_coverage() -> void:
    var app_covers_camera := apps.covers_camera()
    if is_instance_valid(camera): camera.covered = app_covers_camera
    disable_3d = not is_instance_valid(camera) or app_covers_camera

func refresh_tasks() -> void:
    windows = apps.task_list()
    workspaces = apps.workspace_list()
    active_workspace = workspaces.find_custom(func(item): return item.index == apps.page)
    active_window = _displays.focused_app()
    dock.refresh()
    _repaint()


func _place_fallback(rect: Dictionary) -> void:
    _fallback_rect = rect
    var result: Dictionary = await _app.displays.place_window(connector, title)
    if not result.get("placed", false): _fallback_rect = {}


func info(id: int) -> Dictionary:
    return _app.feeds.info(id)


func task_action(id: int, action: String) -> void:
    match action:
        "focus": apps.focus_slot(id)
        "maximize": apps.zoom(id)
        "minimize": apps.minimize(id)
        "close": apps.close_app(id)


func choose_workspace(index: int) -> void:
    if index not in range(workspaces.size()): return
    apps.choose_page(workspaces[index].index)


func open_page(page: String, args := {}) -> void:
    _displays.open_page(connector, page, args)


func move_here() -> void:
    _displays.move_here(connector)


func play_here() -> void:
    _displays.play_here(connector)


func refresh_input(modal: bool) -> void:
    if _modal != modal:
        _modal = modal
        _repaint()
    if visible: _update_input()


func _process(_delta: float) -> void:
    if not visible: return
    var now := Time.get_ticks_msec()
    var app_ui_live := _modal or owns_dialog() or is_instance_valid(dock.menu) or now < _paint_until
    if app_ui_live: _update_input()
    var live_camera := is_instance_valid(camera) and not camera.covered
    var should_draw := camera.frame_due() if live_camera else app_ui_live or _frame_requested
    if should_draw:
        _frame_requested = false
        RenderingServer.viewport_set_update_mode(get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func _update_input() -> void:
    var menu_input := is_instance_valid(dock.menu) or _modal or owns_dialog()
    var keyboard: bool = menu_input or _displays.app_display(active_window) == connector
    if unfocusable == keyboard: unfocusable = not keyboard


func _repaint() -> void:
    _paint_until = Time.get_ticks_msec() + 500


func request_frame() -> void:
    _frame_requested = true


func owns_dialog() -> bool:
    return is_instance_valid(_app.file_picker) and is_ancestor_of(_app.file_picker)


func _leave_pointer() -> void:
    if not apps._grab and _app.feeds.cursor.custom_viewport == self: _app.feeds.cursor.leave()


func _input_event(event: InputEvent) -> void:
    _repaint()
    if event is InputEventMouse and not _modal:
        dock.accepts(event)
    if not event is InputEventKey or not event.pressed: return
    if event.keycode == KEY_ESCAPE:
        if _modal:
            _app.back(true)
        elif is_instance_valid(dock.menu):
            dock.close_focused_menu()
        else:
            return
        set_input_as_handled()
    elif _modal and _app.mode == "quick_find" and _app.modules.quick_find.shortcut(event):
        set_input_as_handled()
    elif _modal and _app.mode == "app_library" and _app.modules.app_library.shortcut(event):
        set_input_as_handled()
