extends CanvasLayer
## A single outer pointer follows the private Wayland seat under the mouse.
## Its revisions are independent of both app paints and keyboard focus.
# wp_cursor_shape_device_v1 values. Several specialized browser shapes
# share the closest cursor available through the engine.
const SHAPES := [
    DisplayServer.CURSOR_ARROW, # 0 is a client-provided image
    DisplayServer.CURSOR_ARROW, DisplayServer.CURSOR_ARROW, DisplayServer.CURSOR_HELP, DisplayServer.CURSOR_POINTING_HAND,
    DisplayServer.CURSOR_BUSY, DisplayServer.CURSOR_WAIT, DisplayServer.CURSOR_CROSS, DisplayServer.CURSOR_CROSS,
    DisplayServer.CURSOR_IBEAM, DisplayServer.CURSOR_IBEAM, DisplayServer.CURSOR_DRAG, DisplayServer.CURSOR_CAN_DROP,
    DisplayServer.CURSOR_MOVE, DisplayServer.CURSOR_FORBIDDEN, DisplayServer.CURSOR_FORBIDDEN,
    DisplayServer.CURSOR_DRAG, DisplayServer.CURSOR_CAN_DROP,
    DisplayServer.CURSOR_HSIZE, DisplayServer.CURSOR_VSIZE, DisplayServer.CURSOR_BDIAGSIZE, DisplayServer.CURSOR_FDIAGSIZE,
    DisplayServer.CURSOR_VSIZE, DisplayServer.CURSOR_FDIAGSIZE, DisplayServer.CURSOR_BDIAGSIZE, DisplayServer.CURSOR_HSIZE,
    DisplayServer.CURSOR_HSIZE, DisplayServer.CURSOR_VSIZE, DisplayServer.CURSOR_BDIAGSIZE, DisplayServer.CURSOR_FDIAGSIZE,
    DisplayServer.CURSOR_HSPLIT, DisplayServer.CURSOR_VSPLIT, DisplayServer.CURSOR_MOVE, DisplayServer.CURSOR_CROSS, DisplayServer.CURSOR_CROSS
]
# The help slot is temporary. Never replace the game's normal arrow.
const CUSTOM := DisplayServer.CURSOR_HELP

var slot := -1
var revision := 0
var shape := 1
var hotspot := Vector2i.ZERO
var enabled := false
var claimed := false
var _native
var _hardware := false
var _image: Image
var _sprite: Sprite2D
var _drag: Sprite2D
var _drag_position := Vector2.ZERO
var _drag_hotspot := Vector2i.ZERO
var _drag_revision := 0
var _dragging := false
var _can_drag := false
var can_drop_on_island := false
var _copy_hint: PanelContainer
var _hidden := false
var _prior_mode := Input.MOUSE_MODE_VISIBLE

# Focus mode can change while a client is hiding the system pointer.
# Keep its save/restore state separate from the client's temporary override.
var base_mouse_mode: Input.MouseMode:
    get: return _prior_mode if _hidden else Input.mouse_mode
    set(value):
        if _hidden: _prior_mode = value
        else: Input.mouse_mode = value


func setup(native) -> void:
    set_process(false)
    layer = 120
    if not native or not native.has_method("desktop_cursor") or DisplayServer.get_name() != "Wayland": return
    _native = native
    _can_drag = native.has_method("desktop_drag_image") and native.has_method("desktop_drag_to")
    can_drop_on_island = _can_drag and native.has_method("desktop_drag_over_island") and native.has_method("desktop_drop_on_island")
    enabled = true
    _hardware = OS.get_environment("NOOKEN_CURSOR_FD_FIXED") == "1"
    get_window().mouse_exited.connect(leave)
    get_window().focus_exited.connect(leave)


func track(id: int) -> void:
    if not enabled: return
    claimed = true
    if slot == id: return
    leave()
    slot = id
    set_process(true)
    DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)

func use_viewport(window: Window = null) -> void:
    # Godot 4.8 rejects a null CanvasLayer target. Move the canvas home
    # before a companion can leave the tree and invalidate its viewport.
    if window == null: window = get_window()
    if custom_viewport == window or (not custom_viewport and window == get_window()): return
    leave()
    custom_viewport = window


func hover(id: int, pixel: Vector2i) -> void:
    if enabled and _native.desktop_hover(id,pixel):
        track(id)


func leave() -> void:
    end_drag()
    if slot == -1: return
    _native.desktop_hover(slot,Vector2i(-1,-1))
    slot = -1
    set_process(false)
    revision = 0
    shape = 1
    _restore()
    DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW)


func _restore() -> void:
    if _image:
        DisplayServer.cursor_set_custom_image(null,CUSTOM)
        _image = null
    if _sprite:
        _sprite.hide()
        _sprite.texture = null
    if _hidden:
        if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN: Input.mouse_mode = _prior_mode
        _hidden = false
    hotspot = Vector2i.ZERO


func needs_canvas() -> bool:
    return (_sprite != null and _sprite.visible) or (_drag != null and _drag.visible) or (_copy_hint != null and _copy_hint.visible)


func drag_motion(point: Vector2, copying := false) -> void:
    if not _can_drag: return
    _drag_position = point
    _dragging = true
    if copying and not _copy_hint:
        const U := preload("res://ui/paint.gd")
        _copy_hint = U.sheet(self,U.PINE,U.R_CONTROL,U.MD,U.SNUG)
        _copy_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
        U.txt(_copy_hint,L10n.text("+  Copy here"),U.SMALL,U.WHITE).mouse_filter = Control.MOUSE_FILTER_IGNORE
        _copy_hint.reset_size()
    if _copy_hint:
        _copy_hint.visible = copying
        if copying:
            var limit := get_viewport().get_visible_rect().size - _copy_hint.size - Vector2(6,6)
            _copy_hint.position = (point + Vector2(16,-48)).clamp(Vector2(6,6),limit)


func end_drag() -> void:
    _dragging = false
    _drag_revision = 0
    if _copy_hint: _copy_hint.hide()
    if _drag:
        _drag.hide()
        _drag.texture = null


func _preview() -> void:
    var packet: Variant = _native.desktop_drag_image(slot,_drag_revision)
    if packet is Array:
        _drag_revision = packet[0]
        if packet.size() < 5:
            if _drag: _drag.hide()
            return
        if not _drag:
            _drag = Sprite2D.new()
            _drag.centered = false
            _drag.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
            add_child(_drag)
            move_child(_drag,0)
        _drag_hotspot = packet[3]
        var size_px: Vector2i = packet[2]
        var image := Image.create_from_data(size_px.x,size_px.y,false,Image.FORMAT_RGBA8,packet[4])
        if _drag.texture and Vector2i(_drag.texture.get_size()) == size_px:
            (_drag.texture as ImageTexture).update(image)
        else: _drag.texture = ImageTexture.create_from_image(image)
        _drag.show()
    elif packet != null:
        _drag_revision = 0
        if _drag: _drag.hide()
    if _drag and _drag.visible:
        var unit := get_viewport().get_visible_rect().size / Vector2(get_window().size).max(Vector2.ONE)
        _drag.scale = unit
        _drag.position = _drag_position - Vector2(_drag_hotspot) * unit


func _apply(packet: Array) -> void:
    revision = packet[0]
    shape = packet[1]
    if shape > 0:
        _restore()
        DisplayServer.cursor_set_shape(SHAPES[shape])
        return
    if shape == -1:
        _restore()
    elif _hardware:
        if _hidden: _restore()
        # A CPU Image goes straight to the outer cursor surface, including
        # in direct fullscreen where the viewport is not being redrawn.
        hotspot = packet[3]
        var size_px: Vector2i = packet[2]
        _image = Image.create_from_data(size_px.x,size_px.y,false,Image.FORMAT_RGBA8,packet[4])
        DisplayServer.cursor_set_custom_image(_image,CUSTOM,hotspot)
        DisplayServer.cursor_set_shape(CUSTOM)
        return
    else:
        # Stock Godot 4.8 leaks a descriptor per Wayland cursor image.
        # Use a pointer-sized sprite there, with a physical-pixel hotspot.
        hotspot = packet[3]
        var size_px: Vector2i = packet[2]
        var image := Image.create_from_data(size_px.x,size_px.y,false,Image.FORMAT_RGBA8,packet[4])
        if not _sprite:
            _sprite = Sprite2D.new()
            _sprite.centered = false
            _sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
            add_child(_sprite)
        if _sprite.texture and Vector2i(_sprite.texture.get_size()) == size_px:
            (_sprite.texture as ImageTexture).update(image)
        else:
            _sprite.texture = ImageTexture.create_from_image(image)
        _sprite.show()
    if not _hidden:
        _prior_mode = Input.mouse_mode
        Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
        _hidden = true


func _process(_dt: float) -> void:
    if slot == -1: return
    var packet: Variant = _native.desktop_cursor(slot,revision)
    if packet is Array:
        _apply(packet)
    elif packet != null:
        leave()
        return
    if _dragging: _preview()
    if _sprite != null and _sprite.visible:
        var window := custom_viewport as Window
        if not is_instance_valid(window): window = get_window()
        var unit := window.get_visible_rect().size / Vector2(window.size).max(Vector2.ONE)
        _sprite.scale = unit
        _sprite.position = window.get_mouse_position() - Vector2(hotspot) * unit
