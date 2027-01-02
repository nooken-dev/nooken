extends Node2D
## The shared desktop fitter works in physical pixels. Keep the paper, shadow
## and corner masks in that space and return logical bounds to the sandbox.
const U := preload("res://ui/paint.gd")
const Appearance := preload("res://desktop/window_appearance.gd")
const CORNERS := preload("res://desktop/window_corners.gdshader")
const SHADOW := preload("res://desktop/window_shadow.gdshader")

var settings := {}
var density := Vector2.ONE
var header := 0.
var border := 0.
var radius := 0.
var spread := 0.
var extent := Vector2.ZERO
var _frame = ClassDB.instantiate(&"NookenWindowInteraction") if ClassDB.class_exists(&"NookenWindowInteraction") else null
var _letterbox := false
var _corners := ShaderMaterial.new()
var _client_mask := ShaderMaterial.new()
var _shadow := Node2D.new()
var _shade := ShaderMaterial.new()


func _init() -> void:
    # The sandbox can resize its frame even around a fixed-size client.
    # Surface owns the actual buffer and never sends a resize for those apps.
    if _frame: _frame.set_buffer(Vector2i.ZERO, Rect2i(), true)
    _corners.shader = CORNERS
    _client_mask.shader = CORNERS
    _shade.shader = SHADOW
    _shade.set_shader_parameter("hollow", true)
    _shadow.material = _shade
    _shadow.show_behind_parent = true
    _shadow.draw.connect(_draw_shadow)
    add_child(_shadow)


func refresh(focused: bool) -> void:
    settings = Appearance.settings()
    highlight(focused)


func highlight(focused: bool) -> void:
    var color: Color = settings.border_color
    _corners.set_shader_parameter("border_color", color if focused else Appearance.inactive_border(color))


func title_margin(inset: float) -> float:
    if _frame: return _frame.title_margin(inset, settings.button_inset_px)
    return maxf(radius, border + settings.button_inset_px)


func title_hover(at: Vector2) -> bool:
    return _frame and _frame.title_hover(at, U.px(U.FOCUS))


func cut_corner(at: Vector2, inset := 0.) -> bool:
    return _frame and radius > inset and _frame.cut_corner(at * density, inset)


func edge_at(at: Vector2) -> Vector2:
    var point := at * density
    if cut_corner(at, border): return (point - extent * .5).sign()
    if _frame: return _frame.edge_at(point, true, false)
    return Vector2(-1 if point.x < border else int(point.x >= extent.x - border),
        -1 if point.y < border else int(point.y >= extent.y - border))


func _content(fullscreen: bool, title: bool) -> Rect2:
    var area := Rect2(Vector2.ZERO, extent)
    var width := float(settings.border_width_px) if settings.show_border else 0.
    if _frame:
        _frame.set_style(settings.resize_grip_px, Vector2(settings.title_height_px, settings.max_title_height_px),
            title, width, settings.corner_radius_px, settings.corner_radius_fraction)
        _frame.set_output(area, density, true, fullscreen, 1., false)
        var layout: Dictionary = _frame.fit_frame(area, Vector2.INF, false, false, false)
        border = layout.border
        header = layout.header
        radius = layout.radius
        return _frame.content_area(area)
    # The editor can run sandbox tools without the native desktop extension.
    header = float(settings.title_height_px) if title and not fullscreen else 0.
    border = roundf(width) if not fullscreen else 0.
    radius = minf(settings.corner_radius_px, minf(extent.x, extent.y) * .5) if not fullscreen else 0.
    return area.grow(-border).grow_side(SIDE_TOP, -header)


func fit(size: Vector2, pixels: Vector2, fullscreen: bool, pin_title: bool, surface: Control) -> Rect2:
    _letterbox = fullscreen and surface != null
    density = pixels
    scale = Vector2.ONE / density
    extent = size * pixels
    var content := _content(fullscreen, pin_title or settings.show_title_bar)
    material = _corners if radius > 0. or border > 0. else null
    if material:
        _corners.set_shader_parameter("half_size", extent * .5)
        _corners.set_shader_parameter("radius", radius)
        _corners.set_shader_parameter("border_width", border)
    # The feed is a child of the inset client. Clip its texture directly,
    # without an intermediate viewport, extra copy or mask on the device.
    if surface:
        surface.material = _client_mask if radius > border else null
        if surface.material:
            _client_mask.set_shader_parameter("half_size", extent * .5 - Vector2.ONE * border)
            _client_mask.set_shader_parameter("radius", radius - border)
            _client_mask.set_shader_parameter("frame_origin", Vector2(0., header))
            _client_mask.set_shader_parameter("pixel_scale", density)
    spread = roundf(settings.shadow_size_px) if settings.show_shadow and not fullscreen else 0.
    _shadow.visible = spread > 0. and settings.shadow_opacity > 0.
    if _shadow.visible:
        _shade.set_shader_parameter("half_size", extent * .5)
        _shade.set_shader_parameter("radius", radius)
        _shade.set_shader_parameter("spread", spread)
        _shade.set_shader_parameter("quality", Appearance.SHADOW_QUALITIES.find(settings.shadow_quality))
        _shadow.queue_redraw()
    queue_redraw()
    if not surface and not fullscreen:
        # Godot clips tool controls to rectangles. Keep their corners within
        # the inner cubic curve without flattening the translucent paper.
        var inset := ceilf(maxf(0., radius - border) * (1. - pow(.5, 1. / 3.)))
        content = content.grow_individual(-inset, 0., -inset, -inset)
    return Rect2(content.position / density, content.size / density)


func _draw() -> void:
    if not extent.x or not extent.y: return
    var top := header + border if header else 0.
    var title := U.color(&"sandbox.chrome")
    var paper := U.color(&"desktop.window_letterbox" if _letterbox else &"sandbox.panel")
    if border > 0.:
        _corners.set_shader_parameter("fill_opacity", Vector2(title.a, paper.a))
        _corners.set_shader_parameter("title_end", top)
        title.a = 1.
        paper.a = 1.
    if top > 0.: draw_rect(Rect2(0., 0., extent.x, top), title)
    draw_rect(Rect2(0., top, extent.x, extent.y - top), paper)


func _draw_shadow() -> void:
    # Restrict the expensive falloff to the gutter and four clipped corners.
    var color := U.color(&"desktop.window_shadow")
    color.a *= settings.shadow_opacity
    var cap := minf(ceilf(radius), floorf(extent.y * .5))
    _shadow.draw_rect(Rect2(-spread, -spread, extent.x + 2. * spread, spread), color)
    _shadow.draw_rect(Rect2(-spread, extent.y, extent.x + 2. * spread, spread), color)
    _shadow.draw_rect(Rect2(-spread, 0., spread, extent.y), color)
    _shadow.draw_rect(Rect2(extent.x, 0., spread, extent.y), color)
    if cap <= 0.: return
    for x: float in [0., extent.x - cap]:
        for y: float in [0., extent.y - cap]:
            _shadow.draw_rect(Rect2(x, y, cap, cap), color)
