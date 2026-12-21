extends RefCounted
## Register native cursors once per preference change. The compositor keeps
## its own slot for client bitmaps, so text, tools and hidden pointers win.
const U := preload("res://ui/paint.gd")
const TIP := Vector2(13, 2)
const AIM := Vector2(5, 3)
const PALM := Vector2(20, 19)
const HAND := """
<path fill="{cloth}" d="M14 32 C12.7 29.1 8 26.2 4 22.6 C.6 19.5 3.8 14.3 8 16.8 L10 18.3 L9.5 5.9 C9.3 .8 16.5 .5 16.7 5.6 L16.9 11.5 C18.5 9.2 22.2 9.8 23 12.4 C25.1 10.8 28.1 11.7 28.8 14.5 C31.1 12.8 34.5 14.5 34.3 18.3 C34.1 24.7 31.4 27.7 30.2 32.1Z"/>
<path fill="{fold_shadow}" stroke="none" d="M32.2 15.5 Q34 23.1 25.7 26.9 Q18.9 29.8 8.2 24.8 Q14 29.5 14.2 31.8 L29.1 31 Q29.5 29.4 31.3 26 Q34.7 19.2 32.2 15.5"/>
<path fill="{finger_highlight}" stroke="none" d="M10.7 6 C10.7 2.3 14.5 2.6 14.8 4.4 Q12.7 4.1 12.6 7.9 L12.2 16.8 Q11.5 18.6 11 16.9Z"/>
<path fill="none" stroke-width="1.85" d="M16.9 11.5 L17.1 16 M23 12.4 L23.2 16.6 M28.8 14.5 L28.8 18 M10 18.3 L11 20.3"/>
<path fill="none" stroke="{stitch}" stroke-width="1.6" d="M17 21 L18.4 24 M22.4 20.3 L22.7 23.6 M27.5 21 L26.8 23.7"/>
"""
const GRIP := """
<path fill="{cloth}" d="M14 32 C12 28 5.8 27.5 5.6 20.6 Q5.2 16.3 8.4 14.7 L8.4 11.5 C8.6 6.3 13 5.9 15.1 8.4 C16.1 4.2 21.6 4.3 22.5 8 C25.1 5.3 29.2 7.5 29.2 10.3 C33.8 8.5 35.3 12.1 34.6 17.6 C34.7 23.4 31.7 28.3 30.1 32Z"/>
<path fill="{fold_shadow}" stroke="none" d="M33.2 18.4 Q32.5 26.2 25.5 27.5 Q17.5 29.2 11.7 27.7 L14.2 31.6 L29.1 31.5 Q32.5 24.7 33.2 18.4"/>
<path fill="none" stroke-width="1.9" d="M15.1 8.4 L15.1 13.7 M22.5 8 L22.3 15.1 C22 20.3 28.4 20.3 28.9 15.6 L29.2 10.3 M28.9 15.5 Q29.9 20.5 34.4 17.6"/>
<path fill="{cloth}" stroke-width="1.9" d="M8.4 14.7 Q12.4 12.4 18.9 13.8 C23.8 14.9 22.3 20.6 17.9 20.3 L14.5 20.2 Q17.6 21.1 17.7 24.9"/>
"""
const CUFF := """
<path fill="{cuff}" d="M14.3 30 Q21.5 31.4 29.8 29.8 Q33 29.3 33 32.6 L32.6 34.9 Q32.4 37.4 29.2 37.7 Q22 38.7 14.5 37.6 Q11.4 37.1 11.5 34.8 L11.3 32.7 Q11.2 29.5 14.3 30Z"/>
<path fill="none" stroke="{cuff_highlight}" stroke-width="1.65" d="M14 32.3 Q18.8 33.2 23 32.9"/>
<circle fill="{cuff_button}" stroke-width="1.35" cx="28.4" cy="33.9" r="2.1"/>
"""

var enabled := false
var _images := {}
var _preview: ImageTexture


func _draw(pose: String, transform: String) -> Image:
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><g transform="%s" stroke="{outline}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">%s%s</g></svg>' % [transform,pose,CUFF]
    svg = svg.format({
        "cloth": U.svg_color(&"glove_cursor.cloth"),
        "fold_shadow": U.svg_color(&"glove_cursor.fold_shadow"),
        "finger_highlight": U.svg_color(&"glove_cursor.finger_highlight"),
        "stitch": U.svg_color(&"glove_cursor.stitch"),
        "cuff": U.svg_color(&"glove_cursor.cuff"),
        "cuff_highlight": U.svg_color(&"glove_cursor.cuff_highlight"),
        "cuff_button": U.svg_color(&"glove_cursor.cuff_button"),
        "outline": U.svg_color(&"glove_cursor.outline"),
    })
    var image := Image.new()
    image.load_svg_from_string(svg, 3.)
    image.resize(40,40,Image.INTERPOLATE_LANCZOS)
    return image


func preview() -> ImageTexture:
    if not _preview:
        var arrow := _draw(HAND,"translate(5 3) rotate(-27) translate(-13 -2)")
        _images[DisplayServer.CURSOR_ARROW] = [arrow,AIM]
        _preview = ImageTexture.create_from_image(arrow)
    return _preview


func refresh_palette() -> void:
    if not _preview: return
    var arrow := _draw(HAND,"translate(5 3) rotate(-27) translate(-13 -2)")
    _preview.update(arrow)
    _images.clear()
    _images[DisplayServer.CURSOR_ARROW] = [arrow,AIM]
    if enabled and DisplayServer.get_name() != "headless": _register()


func set_enabled(value: bool) -> void:
    if value == enabled: return
    enabled = value
    if DisplayServer.get_name() != "headless": _register()


func _register() -> void:
    if enabled and not _images.has(DisplayServer.CURSOR_POINTING_HAND):
        preview()
        _images[DisplayServer.CURSOR_POINTING_HAND] = [_draw(HAND,"translate(0 0)"),TIP]
        var grip := _draw(GRIP,"translate(-1 0)")
        _images[DisplayServer.CURSOR_DRAG] = [grip,PALM]
        _images[DisplayServer.CURSOR_MOVE] = [grip,PALM]
    var active := DisplayServer.cursor_get_shape()
    for key in _images:
        var pose: Array = _images[key]
        DisplayServer.cursor_set_custom_image(pose[0] if enabled else null,key,pose[1])
    # Wayland shows the last registered image even when the cached shape
    # hasn't changed. Force the active shape back under a stationary mouse.
    if enabled and DisplayServer.get_name() == "Wayland":
        DisplayServer.cursor_set_shape(DisplayServer.CURSOR_ARROW if active != DisplayServer.CURSOR_ARROW else DisplayServer.CURSOR_POINTING_HAND)
    DisplayServer.cursor_set_shape(active)
