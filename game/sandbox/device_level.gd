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
    U.separation(_body, U.XXS)
    for text: Label in _body.find_children("*", "Label", true, false):
        Enamel.label(text)
        U.font_color(text, &"sandbox.readout")
    U.min_width(_levels[_quick_level].label, U.TOOL)
    if _quick_level == "brightness":
        for sun: TextureRect in _body.find_children("*", "TextureRect", true, false):
            U.glyph_icon(sun, "sun", &"sandbox.windows")
            # Reserve the same column as the mute target so the rails line up.
            U.min_width(sun, U.SANDBOX_SYMBOL)
            U.min_height(sun, U.ICON_SM)
    else:
        Enamel.symbol(_audio.quick_mute)
    style_level(_levels[_quick_level].bar)


static func style_level(bar: HSlider) -> void:
    U.min_height(bar, U.SANDBOX_SYMBOL)
    bar.add_theme_stylebox_override("slider", U.plate(&"sandbox.track", U.R_TRACK, U.XXS, U.XXS))
    bar.add_theme_stylebox_override("grabber_area", U.plate(&"sandbox.level", U.R_TRACK, U.XXS, U.XXS))
    bar.add_theme_stylebox_override("grabber_area_highlight", U.plate(&"sandbox.level_hover", U.R_TRACK, U.XXS, U.XXS))
    for state: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
        U.bind_appearance(bar, NodePath("theme_override_icons/" + state), _handle.bind(state))


func _sync() -> void:
    super()
    # The host refreshes both the symbol and its tint when a hardware key is
    # used. Restore the desktop colors after a mute-state update.
    if _quick_level == "volume":
        for state: String in ["normal", "focus", "hover", "pressed", "hover_pressed", "disabled"]:
            U.font_color(_audio.quick_mute, &"sandbox.muted" if state == "disabled" else &"sandbox.windows",
                StringName("icon_" + state + "_color"))
    U.font_color(_status, &"sandbox.windows" if _problem else &"sandbox.muted")


static func _handle(state: String) -> Texture2D:
    var fill := &"sandbox.muted" if state == "grabber_disabled" else &"sandbox.keycap"
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10" fill="%s" stroke="%s" stroke-width="3"/></svg>'
    var icon := Image.new()
    icon.load_svg_from_string(svg % [U.svg_color(fill), U.svg_color(&"sandbox.edge")], U.px(U.ICON_SM) / 24.)
    return ImageTexture.create_from_image(icon)
