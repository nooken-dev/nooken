extends SceneTree
## Exercise bundled Paint roles without opening a desktop, island or profile.
const Palette := preload("res://ui/palette.gd")
const U := preload("res://ui/paint.gd")
const Box := preload("res://sandbox/hud/enamel_box.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DeviceLevel := preload("res://sandbox/device_level.gd")
const WindowTitle := preload("res://sandbox/desktop/window_title.gd")
const WindowAppearance := preload("res://desktop/window_appearance.gd")
const SystemSample := preload("res://qa/ui_pixel_system_fixture.gd")
const TEXT := 4.5
const GRAPHIC := 3.

var checks := 0
var failures := 0
var minimum := {TEXT: 21., GRAPHIC: 21.}
var context := ""
var field := Color.WHITE


func _initialize() -> void:
    _exercise.call_deferred()


func _exercise() -> void:
    _live_appearance()
    _desktop_sizes()
    for mode: String in ["light", "dark"]:
        for accent: String in Palette.ACCENTS:
            Palette.apply(mode, accent)
            # Exercise both extremes of the live field under the translucent glass.
            for backdrop: Color in [Color.WHITE, Color.BLACK]:
                field = backdrop
                context = "%s/%s on #%s" % [mode, accent, field.to_html(false)]
                _buttons()
                _title_actions()
                _native_title_actions()
                _search()
                _sliders()
                _scrollbar()
                for face: int in Box.FINISHES: _face(face)
                for role: String in ["sandbox.keycap", "sandbox.selected", "sandbox.hover", "sandbox.pressed"]:
                    var fill := _color(role)
                    _contrast("sandbox.ink", fill, false, TEXT)
                    _contrast("sandbox.focus", fill, false, GRAPHIC)
                for role: String in ["sandbox.chrome", "sandbox.bar_active", "sandbox.bar_hover", "sandbox.bar"]:
                    var fill := field.blend(_color(role))
                    for label: String in ["sandbox.chrome_text", "sandbox.bar_dim", "sandbox.selected"]:
                        _contrast(label, fill, true, TEXT)
                    _contrast("sandbox.selected", fill, true, GRAPHIC)
    print("Sandbox minimum contrast %.3f text, %.3f graphics" % [minimum[TEXT], minimum[GRAPHIC]])
    print("QA checks %d issues %d" % [checks, failures])
    quit(1 if failures else 0)


func _desktop_sizes() -> void:
    var group := Control.new()
    root.add_child(group)
    var hud := preload("res://sandbox/hud/sandbox_hud.gd").new()
    group.add_child(hud)
    for viewport: Vector2 in [Vector2(1000, 654), Vector2(1920, 1080)]:
        context = "Desktop at " + str(viewport)
        group.size = viewport
        var compact := Enamel.compact(viewport)
        var slot := U.px(U.SANDBOX_DOCK_COMPACT if compact else U.SANDBOX_DOCK)
        var height := U.px(U.SANDBOX_STATUS_COMPACT if compact else U.SANDBOX_STATUS)
        if hud.top_inset() != height: _fail("Status strip grew beyond its desktop height")
        for index in hud.ACTIONS.size():
            var button := hud.target(hud.ACTIONS[index])
            if button.size != Vector2.ONE * slot: _fail("Dock slots must be square")
            if not button.tooltip_text.contains(str(index + 1)) or not button.accessibility_name:
                _fail("A dock control lost its name or shortcut hint")
    group.free()


func _panel() -> Color:
    return field.blend(_color("sandbox.panel"))


func _live_appearance() -> void:
    # Keep existing controls alive across a change of appearance, as the game does.
    var group := Control.new()
    root.add_child(group)
    U.apply_theme("light")
    var button := Enamel.button(U.secondary(group, "Navigation", Callable(), "location"))
    var frame := Box.new(Box.Face.ACTIVE)
    var title := frame._plate.bg_color
    var normal := button.get_theme_stylebox("normal") as Box
    for mode: String in ["light", "dark", "light"]:
        context = mode + " live update"
        U.apply_theme(mode)
        _check("live caption", button.get_theme_color("font_color"), _panel().blend(normal._plate.bg_color), Palette.dark, TEXT)
        _check("live icon", button.get_theme_color("icon_normal_color"), _panel().blend(normal._plate.bg_color), Palette.dark, GRAPHIC)
        if frame._plate.bg_color != title: _fail("Window chrome changed with the paper")
    group.free()


func _buttons() -> void:
    # Paint supplies its own font and icon colors for keyboard focus. Check
    # the final overrides as well as the palette, especially on dark buttons.
    var group := Control.new()
    root.add_child(group)
    Enamel.button(U.secondary(group, "Navigation", Callable(), "location"))
    Enamel.button(U.primary(group, "Open apps", Callable(), "grid"), true)
    Enamel.menu_row(U.secondary(group, "Controls", Callable(), "keyboard"))
    Enamel.symbol(U.secondary(group, "", Callable(), "pin"))
    var picker := U.dropdown(group, "Camera projection")
    picker.add_item("Perspective")
    Enamel.button(picker)
    var menu := picker.get_popup()
    var panel := field.blend(menu.get_theme_stylebox("panel").bg_color)
    var hover := panel.blend(menu.get_theme_stylebox("hover").bg_color)
    _check("picker text", menu.get_theme_color("font_color"), panel, Palette.dark, TEXT)
    _check("picker disabled", menu.get_theme_color("font_disabled_color"), panel, Palette.dark, TEXT)
    _check("picker hover", menu.get_theme_color("font_hover_color"), hover, Palette.dark, TEXT)
    if menu.get_theme_icon("radio_checked").get_height() > U.px(U.ICON):
        _fail("The menu check mark expands the picker rows")
    for button: Button in group.get_children():
        var height := button.get_combined_minimum_size().y
        if height < U.px(U.ICON) or height > U.px(U.DENSE):
            _fail("%s is outside the desktop target range (%s px)" % [button.text, height])
        for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
            var box := button.get_theme_stylebox("normal" if state == "focus" else state) as Box
            if not box:
                _fail("%s has no enamel style for %s" % [button.text, state])
                continue
            var dark := Palette.dark and box._face != Box.Face.GOLD
            var fill := _panel().blend(box._plate.bg_color)
            var label := "%s %s" % [button.text, state]
            var key := "font_color" if state == "normal" else "font_%s_color" % state
            _check(label, button.get_theme_color(key), fill, dark, TEXT)
            if button.icon:
                _check(label + " icon", button.get_theme_color("icon_%s_color" % state), fill, dark, GRAPHIC)
        var focus := button.get_theme_stylebox("focus") as Box
        if not focus or focus._face != Box.Face.FOCUS:
            _fail("%s has no keyboard focus ring" % button.text)
        else:
            _check("focus ring", focus._highlight.border_color, focus._plate.border_color, true, GRAPHIC)
    var toggle := U.toggle(group, "Reduce motion", false, Callable())
    for on in [false, true, false]:
        Enamel.toggle(toggle, on)
        if not toggle.accessibility_name.contains(toggle.text) or not toggle.text:
            _fail("Switch must expose its state to screen readers")
        var knob: Color = toggle.get_node("Thumb").get_theme_stylebox("panel").bg_color
        for state in ["normal", "hover", "pressed", "disabled"]:
            var track: Color = toggle.get_theme_stylebox(state).bg_color
            _check("switch " + state, knob, track, not on and not Palette.dark, GRAPHIC)
    group.free()


func _scrollbar() -> void:
    var page := Enamel.scroll(null)
    var bar := page.get_v_scroll_bar()
    var target := bar.get_theme_stylebox("scroll").get_minimum_size().x
    for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
        var thumb := bar.get_theme_stylebox(state) as StyleBoxFlat
        var width := target + thumb.expand_margin_left + thumb.expand_margin_right
        if width != U.px(U.XS) or target < U.px(U.GAP):
            _fail("Keep a slim thumb inside a wider drag target")
        _check(state, thumb.bg_color, _panel(), Palette.dark, GRAPHIC)
    page.free()


func _title_actions() -> void:
    var group := Control.new()
    root.add_child(group)
    var action := Enamel.window_button(U.button(group, "", Callable(), U.CLEAR, &"sandbox.chrome_text",
        "window_maximize", U.COMPACT))
    for state: String in ["normal", "focus", "hover", "pressed", "hover_pressed"]:
        var fill := field.blend(_color("sandbox.chrome"))
        if state not in ["normal", "focus"]: fill = action.get_theme_stylebox(state).bg_color
        _check("title " + state, action.get_theme_color("icon_%s_color" % state), fill, true, GRAPHIC)
    group.free()


func _native_title_actions() -> void:
    var title := WindowTitle.new()
    root.add_child(title)
    var ignore := func(_id: String): pass
    title.setup({"id":"sample", "kind":"navigation", "slot":-1, "desk":{
        "minimize":ignore, "maximize":ignore, "close_window":ignore,
    }})
    var appearance := WindowAppearance.settings()
    title.size = Vector2(360., appearance.title_height_px)
    title.refresh(appearance, false)
    title.arrange(appearance)
    var chrome := field.blend(_color("sandbox.chrome"))
    _check("native title caption", title.caption.get_theme_color("font_color"), chrome, true, TEXT)
    for id: String in ["Minimize", "Maximize", "Close"]:
        var button := title.get_node(id) as Button
        for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
            var face := button.get_theme_stylebox(state) as StyleBoxFlat
            var fill := chrome if state == "focus" else chrome.blend(face.bg_color)
            var label := "native %s %s" % [id, state]
            _check(label, button.get_theme_color("icon_%s_color" % state), fill, true, GRAPHIC)
            if state == "focus": _check(label + " ring", face.border_color, chrome, true, GRAPHIC)
    title.free()


func _search() -> void:
    var group := Control.new()
    root.add_child(group)
    var search := U.input(group, "Search apps", "", U.ACTION)
    Enamel.search(search)
    var normal := search.get_theme_stylebox("normal") as Box
    for role: String in ["font_color", "font_placeholder_color", "caret_color", "clear_button_color"]:
        _check(role, search.get_theme_color(role), _panel().blend(normal._plate.bg_color), Palette.dark, TEXT)
    _check("selection", search.get_theme_color("font_selected_color"), search.get_theme_color("selection_color"),
        false, TEXT)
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
        _check(key + " track", track, _panel(), Palette.dark, GRAPHIC)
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


func _face(face: int) -> void:
    var box := Box.new(face)
    var plate := box._plate
    var fill := _panel().blend(plate.bg_color)
    if face in [Box.Face.WINDOW, Box.Face.ACTIVE, Box.Face.SHEET]:
        var rim := box._highlight
        var edge := box._frame if box._frame else plate
        if not rim or rim.corner_radius_top_left < U.px(U.R_SMALL) or edge.corner_detail < 6:
            _fail("Framed panes require smoothly rounded corners and a light rim")
        else:
            _check("outer rim", rim.border_color, edge.border_color, true, GRAPHIC)
        var paper := box._paper if box._paper else plate
        if paper.bg_color.a < .8 or paper.bg_color.a > .95:
            _fail("Keep the field visible through desktop surfaces")
        _contrast("sandbox.readout", field.blend(paper.bg_color), Palette.dark, TEXT)
    if face in [Box.Face.BAR, Box.Face.TAB, Box.Face.WINDOW, Box.Face.ACTIVE]:
        fill = field.blend(plate.bg_color)
        _contrast("sandbox.chrome_text", fill, true, TEXT)
        _contrast("sandbox.selected", fill, true, GRAPHIC)
    elif face == Box.Face.GOLD:
        _contrast("sandbox.ink", fill, false, TEXT)
        _contrast("sandbox.ink", fill, false, GRAPHIC)
    else:
        for role: String in ["sandbox.readout", "sandbox.muted", "sandbox.windows"]:
            _contrast(role, fill, Palette.dark, TEXT)
        _contrast("sandbox.rim", fill, Palette.dark, GRAPHIC)


func _color(role: String, usage := "surface") -> Color:
    var color := Palette.resolve(role, usage)
    if color.a <= 0.: _fail("%s %s is missing" % [role, usage])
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
