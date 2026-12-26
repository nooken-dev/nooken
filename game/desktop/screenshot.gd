extends CanvasLayer
## Mac-style screenshots. The shortcut freezes the screen. Drag an area, or
## click once for the whole screen; Escape or a right click cancels. The PNG is
## saved, then a preview waits in the corner. Drag the preview onto an app to
## paste it there, or onto the island to place it as an object.

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const CORNERS := preload("res://desktop/window_corners.gdshader")
const SHADOW := preload("res://desktop/window_shadow.gdshader")
const SECTION := "desktop.screenshots"
const TERMINALS := ["terminal", "codex", "opencode", "claude"]
# Pointer travel, in physical pixels, that turns a click into a drag.
const DRAG_THRESHOLD_PX := 4.
# Frames to wait for keyboard focus to reach an app before pasting into it.
const FOCUS_FRAMES := 30

var game
var _frozen: Image
var _freeze: TextureRect
var _shade: Control
var _picking := false
var _capture_on_draw := false
var _from := Vector2.INF
var _to := Vector2.ZERO

var _preview: Control
var _shadow: Control
var _image: TextureRect
var _corners := ShaderMaterial.new()
var _shadow_style := ShaderMaterial.new()
var _path := ""
var _home := Vector2.ZERO
var _hide_at := 0.
var _pressed := false
var _dragging := false
var _grab := Vector2.ZERO
var _press_at := Vector2.ZERO
var _motion: Tween


func setup(island) -> void:
    game = island
    layer = 120
    _freeze = TextureRect.new()
    _freeze.stretch_mode = TextureRect.STRETCH_SCALE
    _freeze.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _freeze.set_anchors_preset(Control.PRESET_FULL_RECT)
    _freeze.visible = false
    add_child(_freeze)
    _shade = Control.new()
    _shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _shade.set_anchors_preset(Control.PRESET_FULL_RECT)
    _shade.visible = false
    _shade.draw.connect(_draw_shade)
    add_child(_shade)
    _build_preview()
    U.watch_palette(self, _repaint)
    set_process(false)


## Seconds the preview stays before it slides away, while the pointer is elsewhere.
static func preview_seconds() -> float:
    return Config.number(SECTION, "preview_seconds", 5., 1., 30.)


## The folder screenshots are saved in. "~" is the home folder.
static func folder() -> String:
    var chosen := Config.text(SECTION, "folder", "~/Downloads").strip_edges()
    if chosen.begins_with("~"):
        chosen = OS.get_environment("HOME").path_join(chosen.substr(1).trim_prefix("/"))
    return chosen


func busy() -> bool:
    return _picking or _dragging


func start() -> void:
    if _picking: return
    _picking = true
    _from = Vector2.INF
    # Leave the previous preview out of the new picture.
    _preview.visible = false
    await RenderingServer.frame_post_draw
    # Escape can end this pick before the renderer finishes the frame.
    if not _picking or _frozen: return
    _frozen = get_viewport().get_texture().get_image()
    if _capture_on_draw:
        _capture(_selection())
        return
    _freeze.texture = ImageTexture.create_from_image(_frozen)
    _freeze.visible = true
    _shade.visible = true
    _shade.mouse_default_cursor_shape = Control.CURSOR_CROSS
    Input.set_default_cursor_shape(Input.CURSOR_CROSS)
    _shade.queue_redraw()


## Called first by the island's input routing. True when the event is ours.
func routes(event: InputEvent) -> bool:
    if _picking: return _pick_input(event)
    if not _preview.visible or not event is InputEventMouse: return false
    var inside := _preview.get_global_rect().has_point(event.position)
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed and inside:
            _pressed = true
            _press_at = event.position
            _grab = event.position - _preview.position
            return true
        if not event.pressed and _pressed:
            _pressed = false
            if _dragging: _drop(event.position)
            else: _open()
            return true
    if event is InputEventMouseMotion and _pressed:
        if not _dragging and event.position.distance_to(_press_at) >= DRAG_THRESHOLD_PX:
            _dragging = true
            if _motion: _motion.kill()
            _preview.scale = Vector2.ONE
        if _dragging:
            _preview.position = event.position - _grab
        return true
    return inside and event is InputEventMouseButton


func _pick_input(event: InputEvent) -> bool:
    if event is InputEventKey:
        # A key held before the picker opened still belongs to the desktop or app.
        if not event.pressed: return false
        if event.keycode == KEY_ESCAPE: _end_pick()
        return true
    if not event is InputEventMouse: return false
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
            _end_pick()
        elif event.button_index == MOUSE_BUTTON_LEFT and not _capture_on_draw:
            if event.pressed:
                _from = event.position
                _to = event.position
            elif _from.is_finite():
                _to = event.position
                if _frozen: _capture(_selection())
                else: _capture_on_draw = true
    elif event is InputEventMouseMotion and _from.is_finite() and not _capture_on_draw:
        _to = event.position
        _shade.queue_redraw()
    return true


func _selection() -> Rect2:
    if not _from.is_finite() or _from.distance_to(_to) < DRAG_THRESHOLD_PX:
        return Rect2(Vector2.ZERO, _shade.size)
    return Rect2(_from, Vector2.ZERO).expand(_to).intersection(Rect2(Vector2.ZERO, _shade.size))


func _draw_shade() -> void:
    var scrim := U.color(&"desktop.screenshot_scrim")
    var full := Rect2(Vector2.ZERO, _shade.size)
    if not _from.is_finite() or _from.distance_to(_to) < DRAG_THRESHOLD_PX:
        _shade.draw_rect(full, scrim)
        return
    var area := _selection()
    # Dim around the selection, never over it.
    _shade.draw_rect(Rect2(0., 0., full.size.x, area.position.y), scrim)
    _shade.draw_rect(Rect2(0., area.end.y, full.size.x, full.size.y - area.end.y), scrim)
    _shade.draw_rect(Rect2(0., area.position.y, area.position.x, area.size.y), scrim)
    _shade.draw_rect(Rect2(area.end.x, area.position.y, full.size.x - area.end.x, area.size.y), scrim)
    _shade.draw_rect(area, U.color(&"desktop.screenshot_selection"), false, U.px(U.HAIR))
    var label := "%d × %d" % [roundi(area.size.x), roundi(area.size.y)]
    var font := U.font(U.STRONG)
    var size := U.px(U.SMALL)
    var at := area.end + Vector2(-font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, U.px(U.MD))
    _shade.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, U.color(&"desktop.screenshot_selection"))


func _end_pick() -> void:
    _picking = false
    _capture_on_draw = false
    _frozen = null
    _from = Vector2.INF
    _freeze.visible = false
    _shade.visible = false
    _freeze.texture = null
    Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _capture(area: Rect2) -> void:
    var image := _frozen
    _end_pick()
    # The frozen frame can be larger than the canvas on scaled displays.
    var ratio := Vector2(image.get_size()) / _shade.size
    var pixels := Rect2i(Vector2i((area.position * ratio).round()), Vector2i((area.size * ratio).round()))
    pixels = pixels.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
    if pixels.size.x < 1 or pixels.size.y < 1: return
    var shot := image.get_region(pixels)
    var target := folder()
    DirAccess.make_dir_recursive_absolute(target)
    var path := target.path_join("Screenshot %s.png" % Time.get_datetime_string_from_system(false, true).replace(" ", " at ").replace(":", "."))
    if shot.save_png(path) != OK:
        game.toast(L10n.text("Couldn’t save the screenshot in %s.") % target, "warning")
        return
    game.sound.cue("notification")
    _show_preview(path, shot)


func _build_preview() -> void:
    _preview = Control.new()
    _preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _preview.visible = false
    add_child(_preview)
    _shadow = Control.new()
    _shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _shadow.material = _shadow_style
    _shadow_style.shader = SHADOW
    _shadow.draw.connect(_draw_shadow)
    _preview.add_child(_shadow)
    _image = TextureRect.new()
    _image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _image.stretch_mode = TextureRect.STRETCH_SCALE
    _image.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _image.material = _corners
    _corners.shader = CORNERS
    _preview.add_child(_image)


func _show_preview(path: String, shot: Image) -> void:
    _path = path
    var width := Config.number(SECTION, "preview_width_px", 220., 120., 480.)
    var size := Vector2(width, width * shot.get_height() / maxf(1., shot.get_width()))
    var tallest := get_viewport().get_visible_rect().size.y * .4
    if size.y > tallest: size *= tallest / size.y
    _image.texture = ImageTexture.create_from_image(shot)
    for node: Control in [_preview, _shadow, _image]: node.size = size
    _repaint()
    var screen := get_viewport().get_visible_rect().size
    var margin := float(U.px(U.XL))
    _home = screen - size - Vector2(margin, margin)
    _preview.pivot_offset = size * .5
    _preview.visible = true
    _hide_at = Time.get_ticks_msec() + preview_seconds() * 1000.
    set_process(true)
    _slide(Vector2(screen.x + margin, _home.y), _home, .22)


func _repaint() -> void:
    if not _image: return
    var size := _image.size
    var radius := float(U.px(U.R_CARD))
    _corners.set_shader_parameter("half_size", size * .5)
    _corners.set_shader_parameter("radius", radius)
    _corners.set_shader_parameter("border_width", float(U.px(U.HAIR)))
    _corners.set_shader_parameter("border_color", U.color(&"desktop.screenshot_preview_edge"))
    _shadow_style.set_shader_parameter("half_size", size * .5)
    _shadow_style.set_shader_parameter("radius", radius)
    _shadow_style.set_shader_parameter("spread", float(U.px(U.XL)))
    _shadow_style.set_shader_parameter("quality", 2)
    _shadow.queue_redraw()


func _draw_shadow() -> void:
    var spread := float(U.px(U.XL))
    _shadow.draw_rect(Rect2(-Vector2.ONE * spread, _shadow.size + Vector2.ONE * 2. * spread), U.color(&"desktop.window_shadow"))


func _slide(from: Vector2, to: Vector2, duration: float, done := Callable()) -> void:
    if _motion: _motion.kill()
    _motion = U.motion(_preview, func(at: Vector2): _preview.position = at, from, to, duration)
    if not _motion:
        if done.is_valid(): done.call()
        return
    if done.is_valid(): _motion.finished.connect(done)


func _process(_delta: float) -> void:
    if not _preview.visible:
        set_process(false)
        return
    if _dragging or _pressed: return
    if _preview.get_global_rect().has_point(get_viewport().get_mouse_position()):
        _hide_at = Time.get_ticks_msec() + preview_seconds() * 1000.
    elif Time.get_ticks_msec() >= _hide_at:
        _dismiss()


func _dismiss() -> void:
    set_process(false)
    var away := Vector2(get_viewport().get_visible_rect().size.x + U.px(U.XL), _preview.position.y)
    _slide(_preview.position, away, .18, func(): _preview.visible = false)


## A click opens the picture in the desktop's own image viewer.
func _open() -> void:
    var desk = game.monitors
    if desk and desk.workspace and not desk.workspace.open_path(_path):
        game.toast(L10n.text("Couldn’t open the screenshot. It’s saved in %s.") % folder(), "warning")
    _dismiss()


func _drop(point: Vector2) -> void:
    _dragging = false
    var desk = game.monitors
    var hit: Dictionary = desk.ray_at(point) if desk else {}
    if hit.has("id"):
        _preview.visible = false
        _paste_into(int(hit.id))
        return
    if game.blocks_pointer() or game.mode:
        _slide(_preview.position, _home, .18)
        return
    _preview.visible = false
    game.receive_files(PackedStringArray([_path]))


func _paste_into(id: int) -> void:
    var desk = game.monitors
    var feeds = desk.feeds
    if feeds.active != id:
        if desk.selected != id: desk.focus_screen(id, desk.close_up)
        for frame in FOCUS_FRAMES:
            desk._keyboard = feeds.focus(id)
            if desk._keyboard: break
            await get_tree().process_frame
    if feeds.active != id or not feeds.paste_image(id, _path):
        game.toast(L10n.text("This app can’t take a screenshot. It’s saved in %s.") % folder(), "warning")
        return
    var terminal: bool = feeds.info(id).get("kind", "") in TERMINALS
    var keys := [KEY_CTRL, KEY_SHIFT, KEY_V] if terminal else [KEY_CTRL, KEY_V]
    var event := InputEventKey.new()
    for down in [true, false]:
        if not down: keys.reverse()
        for key: Key in keys:
            event.pressed = down
            event.keycode = key
            event.physical_keycode = key
            feeds.key(id, event)
