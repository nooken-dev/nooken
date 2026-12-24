extends Window
## Host the same interactive dock and game menus on another physical output.

const U := preload("res://ui/paint.gd")
const Apps := preload("res://desktop/linux_apps.gd")
const WindowDock := preload("res://desktop/window_dock.gd")

var menu_canvas := CanvasLayer.new()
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
var _pointer_region := Rect2i()
var _all_input := false
var _paint_until := 0
var _drag_image: TextureRect


func setup(displays, output: String, workspace, rect: Dictionary) -> void:
    _displays = displays
    _space = workspace
    _app = workspace.desk.app
    connector = output
    hide()
    force_native = true
    borderless = true
    transparent = true
    transparent_bg = true
    unfocusable = true
    mouse_passthrough = true
    disable_3d = true
    physics_object_picking = false
    theme = U.theme()
    title = "Puffin Bay workspace · " + output
    size = Vector2i(rect.width, rect.height)
    set_meta("_puffin_layer_output", output)
    set_meta("_puffin_layer_overlay", true)
    _displays.add_child(self)
    dock = WindowDock.new()
    add_child(dock)
    dock.setup(_space, self)
    add_child(menu_canvas)
    menu_canvas.layer = _app.ui.LAUNCHER_LAYER
    size_changed.connect(_repaint)
    window_input.connect(_input_event)
    mouse_exited.connect(_repaint)
    close_requested.connect(_displays.drop_dock.bind(connector).call_deferred)


func present(panel: Dictionary, edge: String, modal: bool) -> void:
    var should_show: bool = panel.get("visible", false)
    if not should_show:
        if visible: hide()
        return
    if not visible:
        _fallback_rect = {}
        mouse_passthrough = true
        unfocusable = true
        _pointer_region = Rect2i()
        _all_input = false
        set_meta("_puffin_layer_ready", false)
        show()
        _layered = get_meta("_puffin_layer_ready", false)
        if not _layered:
            DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED, get_window_id())
        _repaint()
    if not _layered and _fallback_rect != panel.rect:
        _place_fallback(panel.rect)
    if panel != _panel or edge != dock.edge or dock.source_revision != Apps.revision:
        _panel = panel
        windows.clear()
        workspaces = panel.get("workspaces", [])
        active_workspace = -1
        active_window = -1
        for index in workspaces.size():
            if workspaces[index].active: active_workspace = index
        for window: Dictionary in panel.get("windows", []):
            var id := int(window.id)
            windows[id] = window
            if window.get("active", false): active_window = id
        dock.refresh()
        _repaint()
    refresh_input(modal)


func _place_fallback(rect: Dictionary) -> void:
    _fallback_rect = rect
    var result: Dictionary = await _app.displays.place_window(connector, title)
    if not result.get("placed", false): _fallback_rect = {}


func info(id: int) -> Dictionary:
    var window: Dictionary = windows.get(id, {})
    var hosted: Dictionary = _displays.hosted_info(window.get("title", ""))
    if not hosted.is_empty(): return hosted
    var kind := Apps.kind_for_window(window.get("app_id", ""))
    return {"kind": kind, "title": window.get("title", ""), "token": str(id), "instance": 0}


func task_action(id: int, action: String) -> void:
    await _app.displays.desktop_window(connector, id, action)


func choose_workspace(index: int) -> void:
    if index not in range(workspaces.size()): return
    await _app.displays.desktop_workspace(connector, workspaces[index].name)


func open_page(page: String, args := {}) -> void:
    _displays.open_page(connector, page, args)


func move_here() -> void:
    _displays.move_here(connector)


func play_here() -> void:
    _displays.play_here(connector)


func preview_window(image: Texture2D, frame := Rect2()) -> void:
    if image:
        if not is_instance_valid(_drag_image):
            _drag_image = U.texture(self, image, 0)
            _drag_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _drag_image.texture = image
        _drag_image.position = frame.position
        _drag_image.size = frame.size
        _drag_image.show()
    elif is_instance_valid(_drag_image):
        _drag_image.hide()
        _drag_image.texture = null
    _repaint()


func refresh_input(modal: bool) -> void:
    if _modal != modal:
        _modal = modal
        _repaint()
    if visible: _update_input()


func _process(_delta: float) -> void:
    if not visible: return
    var now := Time.get_ticks_msec()
    if _modal or is_instance_valid(dock.menu) or now < _paint_until:
        _update_input()
        RenderingServer.viewport_set_update_mode(get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_ONCE)


func _update_input() -> void:
    var has_menu := is_instance_valid(dock.menu)
    var keyboard := has_menu or _modal
    if unfocusable == keyboard: unfocusable = not keyboard
    var bounds := dock.resting_rect()
    if has_menu: bounds = bounds.merge(dock.menu.get_global_rect())
    var box := Rect2i(bounds.grow(U.px(U.XS)))
    if _all_input == keyboard and _pointer_region == box and not mouse_passthrough: return
    _pointer_region = box
    _all_input = keyboard
    mouse_passthrough = false
    mouse_passthrough_polygon = PackedVector2Array() if keyboard else PackedVector2Array([
        box.position, Vector2i(box.end.x, box.position.y), box.end, Vector2i(box.position.x, box.end.y)])


func _repaint() -> void:
    _paint_until = Time.get_ticks_msec() + 500


func _input_event(event: InputEvent) -> void:
    _repaint()
    if event is InputEventMouse and not _modal:
        dock.accepts(event)
    if not event is InputEventKey or not event.pressed: return
    if event.keycode == KEY_ESCAPE:
        if _modal:
            _app.back(true)
        elif not dock.dismiss():
            return
        set_input_as_handled()
    elif _modal and _app.mode == "quick_find" and _app.modules.quick_find.shortcut(event):
        set_input_as_handled()
    elif _modal and _app.mode == "app_library" and _app.modules.app_library.shortcut(event):
        set_input_as_handled()
