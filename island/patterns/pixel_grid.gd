extends Control
## Pointer capture is local to the cloth. Interpolate across coalesced mouse
## events but never draw a shortcut when the cursor leaves and re-enters.
const U := preload("res://ui/paint.gd")
const Design := preload("res://patterns/design.gd")
const ShaderFile := preload("res://patterns/grid.gdshader")
const OUT := Vector2i(-1, -1)
signal ink_changed(image: Image)
signal committed
signal picked

var doc: Design
var dragging := false
var show_grid := true
var _last := OUT
var _anchor := OUT
var _hover := OUT
var _art: ImageTexture
var _ink: ShaderMaterial


func setup(document: Design) -> void:
    doc = document
    mouse_default_cursor_shape = CURSOR_CROSS
    focus_mode = FOCUS_CLICK
    texture_filter = TEXTURE_FILTER_NEAREST
    _ink = ShaderMaterial.new()
    _ink.shader = ShaderFile
    material = _ink
    mouse_exited.connect(_leave)
    focus_exited.connect(finish)
    _refresh_colors()
    U.watch_palette(self, _refresh_colors)
    update_brush()


func _refresh_colors() -> void:
    _ink.set_shader_parameter("tile_joint", U.color(&"patterns.grid_joint"))
    _ink.set_shader_parameter("tile_highlight", U.color(&"patterns.grid_highlight"))
    _ink.set_shader_parameter("mirror_axis", U.color(&"patterns.grid_mirror_axis"))
    _ink.set_shader_parameter("cursor_outline", U.color(&"patterns.grid_cursor_outline"))
    _ink.set_shader_parameter("cursor_highlight", U.color(&"patterns.grid_cursor_highlight"))


func update_brush() -> void:
    _ink.set_shader_parameter("grid", show_grid)
    _ink.set_shader_parameter("mirror", Vector2(float(doc.mirror_x), float(doc.mirror_y)))
    _ink.set_shader_parameter("cursor", Vector2(_hover))
    _ink.set_shader_parameter("dye", doc.palette[0 if doc.tool == Design.Tool.ERASE else doc.color])


func refresh(image: Image) -> void:
    if _art:
        _art.update(image)
    else:
        _art = ImageTexture.create_from_image(image)
    queue_redraw()


func _draw() -> void:
    if _art:
        draw_texture_rect(_art, Rect2(Vector2.ZERO, size), false)


func _leave() -> void:
    _last = OUT
    _hover = OUT
    update_brush()


func _cell(point: Vector2) -> Vector2i:
    if not Rect2(Vector2.ZERO, size).has_point(point):
        return OUT
    return Vector2i((point / size * Design.N).floor()).clamp(Vector2i.ZERO, Vector2i.ONE * (Design.N - 1))


func _show() -> void:
    var image := doc.image()
    refresh(image)
    ink_changed.emit(image)


func _paint(cell: Vector2i) -> void:
    if doc.line(cell if _last == OUT else _last, cell):
        _show()
    _last = cell
    _anchor = cell


func reset_anchor() -> void:
    _anchor = OUT


func finish() -> void:
    if not dragging:
        return
    dragging = false
    _last = OUT
    if doc.finish():
        committed.emit()


func _gui_input(event: InputEvent) -> void:
    if not event is InputEventMouseButton and not event is InputEventMouseMotion:
        return
    var cell := _cell(event.position)
    if cell != _hover:
        _hover = cell
        _ink.set_shader_parameter("cursor", Vector2(cell))
    if event is InputEventMouseMotion:
        if dragging and not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            finish()
        if cell == OUT:
            _last = OUT
        elif dragging and cell != _last:
            _paint(cell)
        return
    if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
        return
    accept_event()
    if not event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            if dragging and cell != OUT and cell != _last:
                _paint(cell)
            finish()
        return
    if cell == OUT:
        return
    finish()
    grab_focus()
    if event.button_index == MOUSE_BUTTON_RIGHT or doc.tool == Design.Tool.SAMPLE or event.alt_pressed:
        doc.sample(cell)
        picked.emit()
        return
    doc.begin()
    dragging = true
    if doc.tool == Design.Tool.FILL:
        if doc.flood(cell):
            _show()
        finish()
    else:
        _last = _anchor if event.shift_pressed else OUT
        _paint(cell)
