extends "res://ui/settings/controls.gd"
## Keep the shared system controller's device polling, write queue and error
## handling. Only its visual treatment changes in the sandbox status menu.
const Enamel := preload("res://sandbox/hud/skin.gd")


func draw_level(parent: VBoxContainer, key: String, current: Dictionary) -> HSlider:
    var bar := super(parent, key, current)
    bar.add_theme_stylebox_override("focus", Enamel.Box.new(Enamel.Face.FOCUS))
    return bar


func _render() -> void:
    super()
    for text: Label in _body.find_children("*", "Label", true, false):
        Enamel.typeface(text)
        U.font_color(text, &"sandbox.readout")
    if _quick_level == "brightness":
        for sun: TextureRect in _body.find_children("*", "TextureRect", true, false):
            U.glyph_icon(sun, "sun", &"sandbox.windows")
    else:
        Enamel.button(_audio.quick_mute)
    var bar: HSlider = _levels[_quick_level].bar
    bar.add_theme_stylebox_override("slider", U.plate(&"sandbox.track", U.R_TRACK, U.XS, U.XS))
    bar.add_theme_stylebox_override("grabber_area", U.plate(&"sandbox.windows", U.R_TRACK, U.XS, U.XS))
    bar.add_theme_stylebox_override("grabber_area_highlight", U.plate(&"sandbox.hover", U.R_TRACK, U.XS, U.XS))
    for state: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
        U.bind_appearance(bar, NodePath("theme_override_icons/" + state), _handle.bind(state))


func _sync() -> void:
    super()
    # The host refreshes both the symbol and its tint when a hardware key is
    # used. Restore the light-on-dark colors even after a mute-state update.
    if _quick_level == "volume":
        for state: String in ["normal", "focus", "hover", "pressed", "hover_pressed", "disabled"]:
            U.font_color(_audio.quick_mute, &"sandbox.muted" if state == "disabled" else &"sandbox.windows",
                StringName("icon_" + state + "_color"))
    U.font_color(_status, &"sandbox.windows" if _problem else &"sandbox.muted")


static func _handle(state: String) -> Texture2D:
    var fill := &"sandbox.muted" if state == "grabber_disabled" else &"sandbox.keycap"
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10" fill="%s" stroke="%s" stroke-width="3"/></svg>'
    var icon := Image.new()
    icon.load_svg_from_string(svg % [U.svg_color(fill), U.svg_color(&"sandbox.edge")], U.px(U.ICON) / 24.)
    return ImageTexture.create_from_image(icon)
