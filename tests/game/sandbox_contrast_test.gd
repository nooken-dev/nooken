extends SceneTree
## Exercise bundled Paint roles without opening a desktop, island or profile.
const Palette := preload("res://ui/palette.gd")
const U := preload("res://ui/paint.gd")
const Box := preload("res://sandbox/hud/enamel_box.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DeviceLevel := preload("res://sandbox/device_level.gd")
const SystemSample := preload("res://qa/ui_pixel_system_fixture.gd")
const TEXT := 4.5
const GRAPHIC := 3.

var checks := 0
var failures := 0
var minimum := {TEXT: 21., GRAPHIC: 21.}
var context := ""


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    for mode: String in ["light", "dark"]:
        for accent: String in Palette.ACCENTS:
            Palette.apply(mode, accent)
            context = "%s/%s controls" % [mode, accent]
            _buttons()
            _sliders()
            for face: int in Box.FINISHES:
                context = "%s/%s %s" % [mode, accent, Box.Face.keys()[face]]
                _face(face)
            context = "%s/%s shortcuts" % [mode, accent]
            for role: String in ["sandbox.keycap", "sandbox.disabled_keycap", "sandbox.selected",
                    "sandbox.windows", "sandbox.hover", "sandbox.pressed"]:
                var fill := _color(role)
                _contrast("sandbox.ink", fill, false, TEXT)
                _contrast("sandbox.key_ink", fill, false, TEXT)
                _contrast("sandbox.focus", fill, false, GRAPHIC)
                if role in ["sandbox.keycap", "sandbox.disabled_keycap"]:
                    # Keep disabled legends readable even though WCAG exempts inactive controls.
                    _contrast("sandbox.disabled", fill, false, TEXT)
            _contrast("sandbox.focus", _color("sandbox.readout"), false, GRAPHIC)
    print("Sandbox minimum contrast %.3f text, %.3f graphics" % [minimum[TEXT], minimum[GRAPHIC]])
    print("QA checks %d issues %d" % [checks, failures])
    quit(1 if failures else 0)


func _buttons() -> void:
    # Paint supplies its own font and icon colors for keyboard focus. Check
    # the final overrides as well as the palette, especially on dark buttons.
    var group := Control.new()
    root.add_child(group)
    Enamel.button(U.secondary(group, "Navigation", Callable(), "location"))
    Enamel.button(U.primary(group, "Walk to start", Callable(), "home"), true)
    for on in [false, true]:
        Enamel.toggle(U.toggle(group, "Reduce motion", on, Callable()), on)
    for button: Button in group.get_children():
        for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
            var box := button.get_theme_stylebox("normal" if state == "focus" else state) as Box
            if not box:
                _fail("%s has no enamel style for %s" % [button.text, state])
                continue
            var dark := box._face != Box.Face.GOLD
            var fill := _bound(box._face, dark)
            var label := "%s %s" % [button.text, state]
            var key := "font_color" if state == "normal" else "font_%s_color" % state
            _check(label, button.get_theme_color(key), fill, dark, TEXT)
            if button.icon:
                _check(label + " icon", button.get_theme_color("icon_%s_color" % state), fill, dark, GRAPHIC)
    group.free()


func _sliders() -> void:
    var group := VBoxContainer.new()
    root.add_child(group)
    var sample := SystemSample.new()
    var host := preload("res://ui/settings/system_panel.gd").new()
    host.transport = func(job: String, args: Dictionary, reply: Callable):
        reply.call(sample.respond(job, args))
    for key: String in ["volume", "brightness"]:
        var control := DeviceLevel.new()
        control.setup(null, host)
        var bar := control.draw_level(group, key, SystemSample.CONTROL_DEFAULTS)
        var track: Color = bar.get_theme_stylebox("slider").bg_color
        _check(key + " track", track, _color("sandbox.panel"), true, GRAPHIC)
        for state: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
            var style := "grabber_area_highlight" if state == "grabber_highlight" else "grabber_area"
            var fill: Color = bar.get_theme_stylebox(style).bg_color
            var label := key + " " + state
            _check(label + " fill", fill, track, true, GRAPHIC)
            # Read the rendered SVG's solid outline and center. The handle
            # straddles the filled and unfilled parts throughout its travel.
            var image := bar.get_theme_icon(state).get_image()
            var center := image.get_size() / 2
            var x := 0
            while x < center.x and image.get_pixel(x, center.y).a < .99: x += 1
            var edge := image.get_pixel(x, center.y)
            _check(label + " edge on fill", edge, fill, false, GRAPHIC)
            _check(label + " edge on track", edge, track, false, GRAPHIC)
            _check(label + " center", image.get_pixelv(center), edge, true, GRAPHIC)
        control.leave()
    group.free()


func _bound(face: int, dark: bool) -> Color:
    var roles: Array = Box.FINISHES[face]
    var fill := _color(roles[0])
    var end := _color(roles[1])
    # Relative luminance increases with each RGB channel. Bound every point
    # of the gradient, including blends between differently hued endpoints.
    for channel in 3:
        fill[channel] = maxf(fill[channel], end[channel]) if dark else minf(fill[channel], end[channel])
    return fill


func _face(face: int) -> void:
    var dark := face not in [Box.Face.GOLD, Box.Face.TAB]
    var fill := _bound(face, dark)
    if dark:
        for role: String in ["sandbox.readout", "sandbox.bar_dim", "sandbox.muted", "sandbox.windows",
                "sandbox.keycap", "sandbox.hover"]:
            _contrast(role, fill, true, TEXT)
        for role: String in ["sandbox.readout", "sandbox.bar_dim", "sandbox.windows", "sandbox.selected",
                "sandbox.hover", "sandbox.rim"]:
            _contrast(role, fill, true, GRAPHIC)
    else:
        _contrast("sandbox.ink", fill, false, TEXT)
        _contrast("sandbox.ink", fill, false, GRAPHIC)
        _contrast("sandbox.focus", fill, false, GRAPHIC)
    # The bar shadow and gold highlight are purely decorative.
    if face not in [Box.Face.BAR, Box.Face.GOLD]:
        _contrast(Box.FINISHES[face][2], fill, dark, GRAPHIC)


func _color(role: String, usage := "surface") -> Color:
    var color := Palette.resolve(role, usage)
    if color.a != 1.:
        _fail("%s %s must be defined and opaque" % [role, usage])
    return color


func _contrast(role: String, fill: Color, dark: bool, required: float) -> void:
    var ink := _color(role, "text" if required == TEXT else "surface")
    _check(role, ink, fill, dark, required)


func _check(role: String, ink: Color, fill: Color, dark: bool, required: float) -> void:
    var a := fill.blend(ink).srgb_to_linear().get_luminance() + .05
    var b := fill.srgb_to_linear().get_luminance() + .05
    var ratio := maxf(a, b) / minf(a, b)
    checks += 1
    minimum[required] = minf(minimum[required], ratio)
    # Compare at full precision (WCAG 2.2, 1.4.3 and 1.4.11).
    if ratio < required:
        _fail("%s #%s on #%s has %.4f:1, need %.1f:1" % [
            role, ink.to_html(false), fill.to_html(false), ratio, required])
    elif (a > b) != dark:
        _fail("%s has reversed contrast against #%s" % [role, fill.to_html(false)])


func _fail(reason: String) -> void:
    failures += 1
    if failures <= 10: printerr("FAIL ", context, " ", reason)
