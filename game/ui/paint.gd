extends "res://ui/metrics.gd"
const Ink=preload("res://ui/ink.gd")
const Art=preload("res://ui/art.gd")
const Badges=preload("res://ui/badge_paint.gd")
const BADGE_SAMPLING := preload("res://ui/badge_sampling.gdshader")
const Metrics := preload("res://ui/metrics.gd")
const Palette=preload("res://ui/palette.gd")
const Widgets=preload("res://ui/widget_paint.gd")
const BASE_FONT=preload("res://assets/art/fonts/Nunito.ttf")
const HEADING_FONT=preload("res://assets/art/fonts/LilitaOne-Regular.ttf")
const FACE := &"button_face"
const ACTIVE := &"active"
const ACTIVE_INK := &"active_ink"
const ACTIVE_OUTLINE := &"active_outline"
const ACTIVE_LIP := &"active_lip"
const CONTROL_OUTLINE := &"control_outline"
const BUTTON_LIP := &"button_lip"
const FRAME_RIM := &"frame_rim"
const FRAME_EDGE := &"frame_edge"
const FRAME_SHADOW := &"frame_shadow"
const KEYCAP := &"keycap"
const RIBBON := &"ribbon"
const RIBBON_EDGE := &"ribbon_edge"
const DIVIDER := &"divider"
const CARD_OUTLINE := &"card_outline"
const HEADING_INK := &"heading"
const CANCEL_FILL := &"cancel_fill"
const DANGER_FILL := &"danger_fill"
const ACTION_FILLS := [ACTIVE, CANCEL_FILL, DANGER_FILL]
const BUTTON_STATES := [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]
const QUINT := Vector4(.22, 1., .36, 1.)
const QUAD := Vector4(.25, .46, .45, .94)
const EXPO := Vector4(.16, 1., .3, 1.)
const QUART := Vector4(.76, 0., .24, 1.)
const PAPER=Palette.PAPER
const WHITE=Palette.WHITE
const INK=Palette.INK
const SOFT=Palette.SOFT
const PINE=Palette.PINE
const DARK=Palette.DARK
const TEAL=Palette.TEAL
const MINT=Palette.MINT
const SEA=Palette.SEA
const SUN=Palette.SUN
const GOLD=Palette.GOLD
const GOLD_INK=Palette.GOLD_INK
const TANGERINE=Palette.TANGERINE
const CORAL=Palette.CORAL
const FOG=Palette.FOG
const CLEAR=Palette.CLEAR
const NIGHT=Palette.NIGHT
const GHOST=Palette.GHOST
const H=Control.SIZE_EXPAND_FILL
const MID=Control.SIZE_SHRINK_CENTER
static var _fonts:Dictionary={}
static var _interface_fonts := {}
static var _theme: Theme
static var _display_font: FontVariation
static var _badge_sampling: ShaderMaterial
static var reduced_motion := false
static var audio: WeakRef

class AppearanceBinding:
    var target: WeakRef
    var properties: Dictionary[NodePath, Array] = {}

static var _appearance: Dictionary[int, AppearanceBinding] = {}
static var _registrations := 0

class AppearanceEvents extends RefCounted:
    signal refreshed

static var _events := AppearanceEvents.new()


static func watch_appearance(owner: Node) -> void:
    Config.watch(owner, [], _refresh_appearance)


static func theme_mode(settings: Dictionary) -> String:
    var mode: Variant = Config.preferred(settings,"preferences.display","app_theme","light",Palette.MODES)
    return mode if mode in Palette.MODES else "light"


static func accent_mode(settings: Dictionary) -> String:
    var accent: Variant = Config.preferred(settings,"preferences.display","accent_color",Palette.DEFAULT_ACCENT,Palette.ACCENTS)
    return accent if accent in Palette.ACCENTS else Palette.DEFAULT_ACCENT


static func apply_theme(mode: String, accent := "") -> void:
    if Palette.apply(mode,accent): _refresh_appearance()


static func set_plugin_appearance(id: String, defaults: Dictionary, overrides: Dictionary,
        host_theme := {}, interface_fonts := {}) -> void:
    Interface.set_package(id, host_theme.get("interface", {}), interface_fonts)
    Palette.set_plugin_colors(id, defaults, overrides, host_theme.get("colors", {}))
    Metrics.set_theme_metrics(id, host_theme.get("metrics", {}))
    _refresh_appearance()


static func _refresh_appearance() -> void:
    # The shared Theme forwards changes from its style boxes too. Each signal
    # queues a refresh of every inheriting control, including during measurement.
    # Only the caller that blocked the theme publishes the completed refresh.
    var shared := _theme
    var notify := shared != null and not shared.is_blocking_signals()
    if notify: shared.set_block_signals(true)
    _repaint_appearance()
    if notify:
        shared.set_block_signals(false)
        shared.emit_changed()


static func _repaint_appearance() -> void:
    var assets_changed := Interface.refresh()
    Palette.refresh_theme_packages()
    Metrics.refresh_theme_metrics()
    if assets_changed:
        _fonts.clear()
        _interface_fonts.clear()
        _display_font = null
        Ink.cache.clear()
    elif _display_font:
        if Interface.font("heading"):
            _display_font.variation_opentype = _font_weight(metric(HEAVY))
        var fallback := font(HEAVY)
        if _display_font.fallbacks[0] != fallback:
            _display_font.fallbacks = [fallback]
    _prune_appearance()
    Badges.refresh()
    for binding in _appearance.values():
        var object: Object = binding.target.get_ref()
        if not is_instance_valid(object): continue
        if object is Surface: object.finish_tint()
        for property in binding.properties.keys():
            var entry: Array = binding.properties[property]
            # A control can override a shared style for its own state or layout.
            if object.get_indexed(property) != entry[1]:
                binding.properties.erase(property)
                continue
            var value: Variant = entry[0].call()
            if value == entry[1]: continue
            object.set_indexed(property, value)
            entry[1] = value
    _events.refreshed.emit()


static func _prune_appearance() -> void:
    for id in _appearance.keys():
        if not _appearance[id].target.get_ref():
            _appearance.erase(id)
    _registrations = 0


static func bind_appearance(object: Object, property: NodePath, resolve: Callable) -> void:
    var value: Variant = resolve.call()
    object.set_indexed(property, value)
    var id := object.get_instance_id()
    if not _appearance.has(id):
        _registrations += 1
        if _registrations == 256: _prune_appearance()
        var binding := AppearanceBinding.new()
        binding.target = weakref(object)
        _appearance[id] = binding
    _appearance[id].properties[property] = [resolve, value]


static func watch_palette(owner: Node, callback: Callable) -> void:
    var repaint := func():
        if callback.is_valid(): callback.call()
    _events.refreshed.connect(repaint)
    owner.tree_exiting.connect(func():
        if _events.refreshed.is_connected(repaint): _events.refreshed.disconnect(repaint), CONNECT_ONE_SHOT)


static func watch_draw(owner: CanvasItem) -> void:
    watch_palette(owner, owner.queue_redraw)


static func color(paint: Variant) -> Color:
    return Palette.resolve(paint)


static func scoped(group: String, role: StringName) -> StringName:
    return StringName(group + String(role)) if group else role


static func svg_color(paint: Variant) -> String:
    return Badges.svg_color(color(paint))


static func badge_texture(path: String) -> Texture2D:
    return Badges.texture(path)


static func tint(paint: Variant) -> Color:
    return color(paint)


static func background(paint: Variant) -> Color:
    return color(paint)


static func foreground(paint: Variant) -> Color:
    return Palette.resolve(paint, "text")


static func _border(paint: Variant) -> Color:
    return Palette.resolve(paint, "border")


static func bind_color(object: Object, property: NodePath, paint: Variant, usage := "surface") -> void:
    bind_appearance(object, property, Palette.resolve.bind(paint, usage))


static func _component_color(part: String, state: String, key: String, paint: Variant,
        usage: String, stock_role: Variant = null) -> Color:
    var recipe: Variant = Interface.component(part, state, key)
    if recipe == null and key == "ink" and state in ["hover","pressed","hover_pressed","focus"]:
        recipe = Interface.component(part,"normal",key)
    if recipe:
        var local: Variant = Palette.local_paint(paint if stock_role == null else stock_role, usage)
        if local is Color: return local
        var resolved: Variant = Palette.named_color(recipe, usage)
        if resolved is Color: return resolved
    return Palette.resolve(paint, usage)


static func _component_ink(part: String, state: String, paint: Variant) -> Color:
    return _component_color(part,state,"ink",paint,"text")


static func alpha(paint: Variant, opacity: float) -> Callable:
    return func(usage: String) -> Color: return Color(Palette.resolve(paint, usage), opacity)


static func blend(from: Variant, to: Variant, amount: float) -> Callable:
    return func(usage: String) -> Color: return Palette.resolve(from, usage).lerp(Palette.resolve(to, usage), amount)


static func config_color(section: String, key: String, paint: Variant) -> Callable:
    return func(usage: String) -> Color:
        var configured: Variant = Config.color_value(section, key, false, Palette.variable_tables())
        return configured if configured is Color else Palette.resolve(paint, usage)


static func _font_size(value: Variant) -> int:
    return maxi(1, scaled(value, "font"))


static func _icon_width(value: Variant) -> int:
    return scaled(value, "icon")


static func _glyph_extent(value: Variant) -> Vector2:
    return Vector2.ONE * _icon_width(value)


static func control_size(value: Variant) -> float:
    return px(value) if value is StringName else float(value) * scale_for("control")


static func _separation(value: Variant) -> int:
    return scaled(value, "spacing")


static func type_size(c: Control, token: Variant, key := &"font_size") -> void:
    bind_appearance(c, NodePath("theme_override_font_sizes/" + key), _font_size.bind(token))


static func icon_width(c: Control, token: Variant) -> void:
    bind_appearance(c, ^"theme_override_constants/icon_max_width", _icon_width.bind(token))


static func separation(c: Control, token: Variant, key := &"separation") -> void:
    bind_appearance(c, NodePath("theme_override_constants/" + key), _separation.bind(token))


static func min_width(c: Control, token: StringName) -> void:
    bind_appearance(c, ^"custom_minimum_size:x", control_size.bind(token))


static func min_height(c: Control, token: Variant) -> void:
    bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(token))


static func _typeface(c: Control, token: Variant) -> void:
    bind_appearance(c, ^"theme_override_fonts/font", font.bind(token))


static func font_color(c: Control, color: Variant, key := &"font_color") -> void:
    bind_appearance(c,NodePath("theme_override_colors/"+key),foreground.bind(color))


static func seconds(base: float) -> float:
    var scale := Config.number("ui.motion", "duration_scale", 1., 0., 4.)
    if Config.local_value("ui.motion", "duration_scale") == null:
        scale *= Interface.control("motion_scale", 1.)
    return base * scale


# CSS timing functions specify X and Y control points. Invert X before reading Y.
static func ease(t: float, curve := QUINT) -> float:
    return _curve(t,curve)


static func _curve(t: float, curve: Vector4) -> float:
    if t <= 0. or t >= 1.: return clampf(t,0.,1.)
    var u := t
    for i in 6:
        var error := bezier_interpolate(0.,curve.x,curve.z,1.,u) - t
        if absf(error) < .00001: break
        u = clampf(u-error/bezier_derivative(0.,curve.x,curve.z,1.,u),0.,1.)
    return bezier_interpolate(0.,curve.y,curve.w,1.,u)


static func motion(control: Control, apply: Callable, start: Variant, finish: Variant,
        duration: float, curve := QUINT) -> Tween:
    var period := seconds(duration)
    if not apply.is_valid(): return null
    if reduced_motion or period <= 0. or not control.is_inside_tree():
        apply.call(finish)
        return null
    var tween := control.create_tween()
    # An app may replace one of a control's styleboxes without replacing the
    # control that owns this tween. Discard samples targeting the previous skin.
    tween.tween_method(func(t: float):
        if apply.is_valid(): apply.call(finish if t >= 1. else lerp(start,finish,_curve(t,curve))),0.,1.,period)
    return tween


static func heading_font() -> Font:
    if not _display_font:
        var custom := Interface.font("heading")
        _display_font = FontVariation.new()
        _display_font.base_font = custom if custom else HEADING_FONT
        if custom: _display_font.variation_opentype = _font_weight(metric(HEAVY))
        _display_font.fallbacks = [font(HEAVY)]
    return _display_font


static func _font_weight(weight: int) -> Dictionary:
    return {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}


static func font(face: Variant = STRONG) -> Font:
    var weight := metric(face) if face is StringName else int(face)
    if not _fonts.has(weight):
        var custom := Interface.font("body")
        var v=FontVariation.new()
        v.base_font=custom if custom else BASE_FONT
        v.variation_opentype=_font_weight(weight)
        var local=SystemFont.new()
        local.font_names=PackedStringArray(["Microsoft YaHei UI","Segoe UI","Yu Gothic UI"])
        # Web cannot resolve the system fonts used for these hints on desktop.
        var fallbacks: Array[Font] = [local]
        fallbacks.insert(fallbacks.size() - 1, L10n.cjk_font(weight))
        if custom: fallbacks.push_front(BASE_FONT)
        v.fallbacks = fallbacks
        _fonts[weight]=v
    return _fonts[weight]

# Use the reference's bundled interface face on every host. Tabular digits
# keep live readings still. The code editor keeps its dedicated font.
static func interface_text(c: Control) -> void:
    bind_appearance(c, ^"theme_override_fonts/font", _interface_font)


static func _interface_font() -> Font:
    var weight := metric(STRONG)
    if not _interface_fonts.has(weight):
        var face := font(STRONG).duplicate() as FontVariation
        face.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
        _interface_fonts[weight] = face
    return _interface_fonts[weight]


static func theme() -> Theme:
    if _theme: return _theme
    var t=Theme.new()
    _theme=t
    Widgets.install(t,bind_appearance)
    bind_appearance(t, ^"default_font", font.bind(STRONG))
    bind_appearance(t, ^"default_font_size", _font_size.bind(BODY))
    t.set_stylebox("panel","TooltipPanel",plate(FRAME_RIM,R_SMALL,MD,SM,0,CLEAR,0,true,"tooltip"))
    bind_appearance(t, ^"TooltipLabel/colors/font_color", _component_ink.bind("tooltip","normal",KEYCAP))
    bind_appearance(t, ^"TooltipLabel/fonts/font", font.bind(HEAVY))
    bind_appearance(t, ^"TooltipLabel/font_sizes/font_size", _font_size.bind(SMALL))
    _install_scrollbars(t)
    for type in ["HSlider","VSlider"]:
        var vertical: bool = type == "VSlider"
        var part := "slider.vertical" if vertical else "slider.horizontal"
        for state in ["slider","grabber_area","grabber_area_highlight"]:
            var rail := plate(&"slider_track" if state == "slider" else &"slider_fill",
                R_CHIP,SNUG if vertical else 0,0 if vertical else SNUG,0,CLEAR,0,true,part) as Surface
            if state != "slider":
                rail.square_end = SIDE_TOP if vertical else SIDE_RIGHT
                rail.measure()
            t.set_stylebox(state,type,rail)
        for state in ["grabber","grabber_highlight","grabber_disabled"]:
            bind_appearance(t,NodePath(type+"/icons/"+state),_thumb_texture.bind(state))
    t.set_stylebox("background","ProgressBar",plate(&"slider_track",R_CHIP))
    t.set_stylebox("fill","ProgressBar",plate(&"slider_fill",R_CHIP))
    bind_appearance(t,^"ProgressBar/colors/font_color",foreground.bind(KEYCAP))
    bind_appearance(t,^"ProgressBar/colors/font_outline_color",foreground.bind(FRAME_RIM))
    bind_appearance(t,^"ProgressBar/constants/outline_size",px.bind(FOCUS))
    _install_menu(t)
    return t


static func scroll_thickness() -> int:
    return px(SCROLL_THUMB) + px(XS) + px(XXS)


static func _install_scrollbars(t: Theme) -> void:
    for type: String in ["HScrollBar", "VScrollBar"]:
        var vertical := type == "VScrollBar"
        var track := StyleBoxFlat.new()
        bind_color(track, ^"bg_color", &"scroll_track")
        # Godot measures the clickable width from the track's content margins.
        bind_appearance(track, ^"content_margin_left" if vertical else ^"content_margin_top", scroll_thickness)
        for state in ["scroll", "scroll_focus"]:
            t.set_stylebox(state, type, track)
        var states := {"grabber":"normal", "grabber_highlight":"hover", "grabber_pressed":"pressed"}
        for style: String in states:
            var thumb := plate(&"scroll_thumb",R_TRACK,0 if vertical else SNUG,SNUG if vertical else 0,
                0,CLEAR,0,true,"scrollbar",states[style])
            bind_appearance(thumb,^"expand_margin_left" if vertical else ^"expand_margin_top",_inset.bind(XS,-1.))
            bind_appearance(thumb,^"expand_margin_right" if vertical else ^"expand_margin_bottom",_inset.bind(XXS,-1.))
            t.set_stylebox(style,type,thumb)


# Bind native controls too. OptionButton continues to handle focus, scrolling,
# keyboard selection, popup positioning and screen-reader announcements.
static func _install_menu(t: Theme) -> void:
    var outer := raised_plate(PAPER,R_CARD,SM,SM,XS,"popup")
    var highlight := plate(ACTIVE,R_SMALL,0,0,0,CLEAR,0,true,"popup","hover")
    # PopupMenu assigns the entire item height, including its spacing, to hover.
    bind_appearance(highlight,^"expand_margin_top",_inset.bind(XXS,-1.))
    bind_appearance(highlight,^"expand_margin_bottom",_inset.bind(XXS,-1.))
    t.set_stylebox("panel","PopupMenu",outer)
    t.set_stylebox("hover","PopupMenu",highlight)
    for key in ["font_color","font_hover_color","font_disabled_color","font_accelerator_color","font_separator_color"]:
        var role := INK if key == "font_color" else (ACTIVE_INK if key == "font_hover_color" else SOFT)
        var state := "hover" if key == "font_hover_color" else "disabled" if key == "font_disabled_color" else "normal"
        bind_appearance(t,NodePath("PopupMenu/colors/"+key),_component_ink.bind("popup",state,role))
    bind_appearance(t,^"PopupMenu/fonts/font",font.bind(HEAVY))
    bind_appearance(t,^"PopupMenu/font_sizes/font_size",_font_size.bind(SMALL))
    bind_appearance(t,^"PopupMenu/constants/v_separation",_separation.bind(XL))
    bind_appearance(t,^"PopupMenu/constants/h_separation",_separation.bind(SM))
    bind_appearance(t,^"PopupMenu/constants/item_start_padding",_separation.bind(SM))
    bind_appearance(t,^"PopupMenu/constants/item_end_padding",_separation.bind(SM))
    bind_appearance(t,^"PopupMenu/constants/icon_max_width",_icon_width.bind(ICON))
    bind_appearance(t,^"CheckBox/constants/h_separation",_separation.bind(SM))
    for target in ["CheckBox","PopupMenu"]:
        for kind in ["checked","unchecked","radio_checked","radio_unchecked"]:
            for suffix in ["","_disabled"]:
                bind_appearance(t,NodePath(target+"/icons/"+kind+suffix),
                    _choice_icon.bind(kind,suffix != "",target == "PopupMenu"))
    for target in ["LineEdit","TextEdit"]:
        bind_appearance(t,NodePath(target+"/icons/clear"),_symbol_icon.bind("close",SOFT))


static func _vector(svg: String, size: int, canvas: float = 24.) -> Texture2D:
    var image := Image.new()
    image.load_svg_from_string(svg,size/canvas)
    image.fix_alpha_edges()
    return ImageTexture.create_from_image(image)


static func _symbol_icon(symbol: String, role: Variant) -> Texture2D:
    return _vector(Ink.svg(symbol,foreground(role),false),px(ICON_MD),72.)


static func _thumb_texture(state: String) -> Texture2D:
    var idle := state == "grabber_disabled"
    var edge := &"quiet_outline" if idle else &"slider_rim"
    var fill := &"readonly_face" if idle else &"slider_handle"
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28"><circle cx="14" cy="14" r="12" stroke-width="3" stroke="%s" fill="%s"/></svg>'
    return _vector(svg % [svg_color(edge), svg_color(fill)],px(ICON_LG),28.)


static func _choice_icon(kind: String, disabled: bool, menu: bool) -> Texture2D:
    var selected := kind in ["checked","radio_checked"]
    var edge := &"quiet_outline" if disabled else (ACTIVE_OUTLINE if selected else CONTROL_OUTLINE)
    var fill := &"readonly_face" if disabled else (ACTIVE if selected else FACE)
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">'
    if menu:
        if selected: svg += '<circle cx="12" cy="12" r="11" fill="%s"/>' % svg_color(FRAME_RIM)
    else:
        var curve := 11 if kind.begins_with("radio") else 5
        svg += '<rect x="1" y="1" width="22" height="22" rx="%d" stroke-width="2" stroke="%s" fill="%s"/>' % [curve,svg_color(edge),svg_color(fill)]
    if selected:
        if kind == "radio_checked" and not menu:
            svg += '<circle cx="12" cy="12" r="5" fill="%s"/>' % svg_color(ACTIVE_INK)
        else:
            var ink := KEYCAP if menu else (SOFT if disabled else ACTIVE_INK)
            svg += '<path d="%s" fill="none" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.5" stroke="%s"/>' % [Ink.STROKES.check,svg_color(ink)]
    return _vector(svg+"</svg>",px(ICON))


static func style_slider(slider: Slider) -> void:
    var stock := theme()
    var type := &"VSlider" if slider is VSlider else &"HSlider"
    for state in ["slider","grabber_area","grabber_area_highlight"]:
        slider.add_theme_stylebox_override(state,stock.get_stylebox(state,type))
    for state in ["grabber","grabber_highlight","grabber_disabled"]:
        bind_appearance(slider,NodePath("theme_override_icons/"+state),_thumb_texture.bind(state))
    slider_focus(slider)
    slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


static func slider_focus(slider: Slider) -> void:
    slider.add_theme_stylebox_override("focus",focus_ring(R_CHIP))
    var draw_focus := _draw_slider_focus.bind(slider)
    if not slider.draw.is_connected(draw_focus):
        slider.draw.connect(draw_focus)
        slider.focus_entered.connect(slider.queue_redraw)
        slider.focus_exited.connect(slider.queue_redraw)
        watch_draw(slider)


static func _draw_slider_focus(slider: Slider) -> void:
    # Native Slider draws a highlighted thumb on focus. Paint also marks the entire control.
    if slider.has_focus(true) and slider.editable:
        slider.draw_style_box(slider.get_theme_stylebox("focus"), Rect2(Vector2.ZERO, slider.size))


static func progress_bar(parent: Node, height: StringName = MD, maximum := 100., step := .01,
        track: Variant = &"slider_track", fill_role: Variant = &"slider_fill") -> ProgressBar:
    var bar := ProgressBar.new()
    bar.max_value = maximum
    bar.step = step
    bar.show_percentage = false
    min_height(bar,height)
    bar.add_theme_stylebox_override("background",plate(track,R_TRACK))
    bar.add_theme_stylebox_override("fill",plate(fill_role,R_TRACK))
    attach(parent,bar)
    return bar


static func progress_to(bar: ProgressBar, target: float, duration := .18) -> void:
    if bar.step > 0.: target = bar.min_value + snappedf(target-bar.min_value,bar.step)
    target = clampf(target,bar.min_value,bar.max_value)
    var previous: Tween = bar.get_meta(&"fill_transition") if bar.has_meta(&"fill_transition") else null
    if previous and previous.is_valid():
        # Polling a transfer can report the same byte count on many frames.
        if bar.get_meta(&"fill_target") == target and not reduced_motion and seconds(duration) > 0.: return
        previous.kill()
    if is_equal_approx(bar.value,target): return
    var next := motion(bar,bar.set_value,bar.value,target,duration,QUINT)
    if next:
        bar.set_meta(&"fill_target",target)
        bar.set_meta(&"fill_transition",next)

const WINDOW_CONTROL := "button.window_control"

# Connect once per material, not once per corner and side. A bound method
# disconnects when Godot releases its StyleBox. Draw-only plates can opt out.
class Surface extends StyleBoxFlat:
    var radius: Variant
    var horizontal: Variant
    var vertical: Variant
    var stroke: Variant
    var part := ""
    var state := "normal"
    var ring := false
    var square_end := -1
    var trailing_icon: Variant = 0
    var round_top := true
    var round_bottom := true
    var depth: Variant = 0
    var recipe_shadow := false
    var bevel: Variant = 0
    var bevel_color: Color
    var tint_target: Color
    var transition: WeakRef

    # Restore the actual role before comparing live bindings or reversing a
    # transition. The in-between color must never become a saved override.
    func finish_tint() -> void:
        if not transition: return
        var tween: Tween = transition.get_ref()
        if tween and tween.is_valid():
            tween.kill()
            bg_color = tint_target
        transition = null

    func measure() -> void:
        var smoothing := Config.number("ui.paint","outline_smoothing_px",1.5,.75,2.)
        if not is_equal_approx(anti_aliasing_size,smoothing): anti_aliasing_size = smoothing
        var curve := int(radius) if part == WINDOW_CONTROL else Metrics.scaled(Metrics.part_metric(part,"","radius",radius), "corner")
        var in_focus := state == "focus"
        var edge_width: Variant = stroke if in_focus else Metrics.part_metric(part,"","border_width",stroke)
        var line := Metrics.scaled(Metrics.part_metric(part,state,"border_width",edge_width), "")
        # An outside focus ring needs the same corner centers as the button.
        # Leave one stroke of space between the two outlines.
        if ring:
            var outset := line * 2
            if expand_margin_left != outset: set_expand_margin_all(outset)
            if curve > 0: curve += outset
        var x := Metrics.scaled(horizontal if in_focus else Metrics.part_metric(part,"","padding_x",horizontal), "spacing")
        var y := Metrics.scaled(vertical if in_focus else Metrics.part_metric(part,"","padding_y",vertical), "spacing")
        var top := curve if round_top and square_end != SIDE_TOP else 0
        var bottom := curve if round_bottom else 0
        corner_radius_top_left = top
        corner_radius_bottom_left = bottom
        corner_radius_top_right = 0 if square_end == SIDE_RIGHT else top
        corner_radius_bottom_right = 0 if square_end == SIDE_RIGHT else bottom
        if content_margin_left != x: content_margin_left = x
        if square_end != SIDE_RIGHT:
            var right := x
            if trailing_icon:
                right = Metrics.px(trailing_icon) + 2 * Metrics.px(Metrics.SM)
            if content_margin_right != right: content_margin_right = right
        if content_margin_top != y:
            content_margin_top = y
            content_margin_bottom = y
        if stroke or part:
            if border_width_top != line: set_border_width_all(line)
        var shadow: Variant
        if Interface.component(part,state,"shadow") != null:
            shadow = Metrics.part_metric(part,"","shadow_size",null)
        if shadow != null:
            shadow_size = Metrics.scaled(shadow,"spacing")
            shadow_offset = Vector2.DOWN * Metrics.scaled(Metrics.part_metric(part,"","shadow_offset_y",0),"spacing")
            recipe_shadow = true
        elif depth or recipe_shadow:
            var shadows: bool = Interface.control("shadows", true)
            shadow_offset = Vector2.DOWN * Metrics.px(depth) if depth and shadows else Vector2.ZERO
            shadow_size = Metrics.px(Metrics.HAIR) if depth and shadows else 0
            recipe_shadow = false
        if bevel: emit_changed()


static func _shadow(style: Surface, depth: StringName, pigment: Variant = FRAME_SHADOW, themed := true) -> void:
    style.depth = depth
    if themed: bind_appearance(style,^"shadow_color",_component_color.bind(style.part,style.state,"shadow",pigment,"surface"))
    else: style.shadow_color = background(pigment)
    style.measure()


# The inset lip is drawn inside the keyline. It must not alter minimum size,
# the clickable region, the shape of a focus ring, or a button's text baseline.
static var _lip := StyleBoxFlat.new()


static func _bevel(style: Surface, pigment: Variant, height: StringName, themed := true) -> void:
    style.bevel = height
    if themed: bind_color(style,^"bevel_color",pigment)
    else: style.bevel_color = background(pigment)


static func _draw_lip(c: Control) -> void:
    if not Interface.control("bevels", true): return
    var key := &"panel"
    if c is Button:
        match c.get_draw_mode():
            BaseButton.DRAW_PRESSED,BaseButton.DRAW_HOVER_PRESSED: return
            BaseButton.DRAW_DISABLED: key = &"disabled"
            BaseButton.DRAW_HOVER: key = &"hover"
            _: key = &"normal"
    var face := c.get_theme_stylebox(key) as Surface
    if not face or not face.bevel: return
    var line := face.border_width_bottom
    var area := Rect2(Vector2.ZERO,c.size).grow(-line)
    if not area.has_area(): return
    _lip.draw_center = false
    _lip.anti_aliasing_size = face.anti_aliasing_size
    _lip.corner_detail = face.corner_detail
    _lip.border_width_bottom = px(face.bevel)
    _lip.border_color = face.bevel_color
    _lip.set_corner_radius_all(maxi(0,face.corner_radius_bottom_left-line))
    _lip.corner_radius_bottom_right = maxi(0,face.corner_radius_bottom_right-line)
    c.draw_style_box(_lip,area)


static func _flat_plate(radius: Variant, x: Variant, y: Variant, width: Variant = 0, themed := true,
        part := "", state := "normal") -> Surface:
    var style := Surface.new()
    style.radius = radius
    style.horizontal = x
    style.vertical = y
    style.stroke = width
    style.part = part if themed else ""
    style.state = state
    style.corner_detail = 12
    style.measure()
    if themed: _events.refreshed.connect(style.measure)
    return style


# Keep the old depth slot for positional callers that specify a border after it.
static func plate(color: Variant, r: Variant = R_CARD, x: Variant = 0, y: Variant = 0,
        _depth := 0, edge: Variant = CLEAR, width: Variant = 0, themed := true,
        part := "", state := "normal") -> StyleBoxFlat:
    # Use a stronger outer edge than an internal row divider. This also covers
    # scoped plugin colors and custom cards drawn directly with plate().
    if not width and edge == CLEAR and r in [R_CARD,R_GROUP,R_DIALOG,R_CONTROL,R_SMALL] and _card_fill(color):
        edge = CARD_OUTLINE
        width = FOCUS
    return _component_face(color,r,x,y,edge,width,themed,part,state)


static func _component_face(color: Variant, radius: Variant, x: Variant, y: Variant, edge: Variant,
        width: Variant, themed: bool, part: String, state: String, stock_role: Variant = null) -> Surface:
    var style := _flat_plate(radius,x,y,width,themed,part,state)
    if themed:
        bind_appearance(style,^"bg_color",_surface_fill.bind(part,state,color,stock_role))
        if part:
            bind_appearance(style,^"shadow_color",_component_color.bind(part,state,"shadow",FRAME_SHADOW,"surface"))
            bind_appearance(style,^"border_blend",_smooth_border.bind(part,state,color,stock_role))
    else: style.bg_color=background(color)
    if width or style.part:
        if themed:
            bind_appearance(style,^"border_color",_surface_border.bind(part,state,color,edge,stock_role))
        else: style.border_color=_border(edge)
    return style


static func _surface_fill(part: String, state: String, paint: Variant, stock_role: Variant) -> Color:
    var face := _component_color(part,state,"fill",paint,"surface",stock_role)
    var backdrop: Variant = Interface.component(part,state,"backdrop")
    return Palette.resolve(backdrop).blend(face) if backdrop else face


static func _smooth_border(part: String, state: String, paint: Variant, stock_role: Variant) -> bool:
    return state != "focus" and Interface.component(part,"","smooth_border") == true \
        and is_equal_approx(_surface_fill(part,state,paint,stock_role).a,1.)


static func _surface_border(part: String, state: String, paint: Variant, edge: Variant, stock_role: Variant) -> Color:
    # Straight-alpha interpolation between a translucent dark edge and a bright
    # face produces dark seams. Blend an opaque edge into the face instead.
    var border := _component_color(part,state,"border",edge,"border")
    return _surface_fill(part,state,paint,stock_role).blend(border) if _smooth_border(part,state,paint,stock_role) else border


static func _card_fill(paint: Variant) -> bool:
    if paint in [WHITE,FACE,&"devices.pale"]: return true
    if not (paint is StringName or paint is String): return false
    var role := String(paint)
    return role.begins_with("plugins.") and role.get_extension() in ["white","cream","pale"]


static func focus_ring(radius: Variant = R_CONTROL, paint: Variant = &"button_focus", width: Variant = FOCUS,
        inset := false, part := "") -> StyleBoxFlat:
    var style := plate(CLEAR,radius,0,0,0,paint,width,true,part,"focus") as Surface
    style.draw_center = false
    style.ring = not inset
    style.measure()
    return style


static func shortcut_hover(color: Variant, radius: Variant) -> StyleBoxFlat:
    var style := _flat_plate(radius,0,0,FOCUS)
    bind_appearance(style,^"bg_color",_shortcut_hover_color.bind(color))
    bind_appearance(style,^"border_color", func(): return _border(PINE if Palette.dark else WHITE))
    return style


static func _shortcut_hover_color(paint: Variant) -> Color:
    if paint == PAPER: return background(Palette.SHORTCUT_HOVER)
    return background(paint).lerp(background(&"shortcut_hover_tint"),
        Config.number(Palette.section(),"shortcut_hover_blend",.12,0.,1.))



static func attach(p:Node,c:Control)->Control:
    if p:p.add_child(c)
    return c

static func fill(c: Control, margin: Variant = 0) -> Control:
    c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if margin is StringName:
        for side in ["left","top"]:
            bind_appearance(c, NodePath("offset_" + side), _inset.bind(margin, 1.))
        for side in ["right","bottom"]:
            bind_appearance(c, NodePath("offset_" + side), _inset.bind(margin, -1.))
    elif margin:
        c.offset_left=margin;c.offset_top=margin
        c.offset_right=-margin;c.offset_bottom=-margin
    return c


static func inset_x(c: Control, token: StringName, right: StringName = &"") -> void:
    bind_appearance(c, ^"offset_left", _inset.bind(token, 1.))
    bind_appearance(c, ^"offset_right", _inset.bind(right if right else token, -1.))


static func _inset(token: StringName, direction: float) -> float:
    return px(token) * direction


static func anchor(c:Control,preset:int,size:=Vector2.ZERO,delta:=Vector2.ZERO) -> Control:
    c.size=size.max(c.get_combined_minimum_size())
    c.set_anchors_and_offsets_preset(preset,Control.PRESET_MODE_KEEP_SIZE)
    c.position+=delta
    return c

static func stretch(c:Control, vertical:bool=false)->Control:
    c.size_flags_horizontal=H
    if vertical:c.size_flags_vertical=H
    return c

static func layer(p:Node)->Control:
    var c=Control.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    attach(p,c)
    return fill(c)

static func sheet(p:Node,color:Variant=PAPER,r:Variant=R_DIALOG,x:Variant=XL,y:Variant=LG,
        _depth:=0,themed:=true,component:="")->PanelContainer:
    var c=PanelContainer.new()
    _frame(c,color,r,x,y,themed,component)
    attach(p,c)
    return c

static func panel(p:Node,color:Variant=PAPER,r:Variant=R_DIALOG,_depth:int=0,themed:=true) -> Panel:
    var c=Panel.new()
    _frame(c,color,r,0,0,themed)
    attach(p,c)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return c


# Give custom shelves and selected tabs the same lower edge as the standard controls.
static func bevel(control: Control, face: StyleBoxFlat, pigment: Variant, height: StringName) -> void:
    _bevel(face as Surface,pigment,height)
    if not control.draw.is_connected(_draw_lip.bind(control)):
        control.draw.connect(_draw_lip.bind(control))


static func raised_plate(paint: Variant, radius: Variant, x: Variant = 0, y: Variant = 0,
        depth: StringName = XXS, part := "") -> StyleBoxFlat:
    var face := plate(paint,radius,x,y,0,FRAME_RIM,SELECT,true,part) as Surface
    _shadow(face,depth,FRAME_SHADOW)
    return face


static func _frame(c: Control, paint: Variant, radius: Variant, x: Variant, y: Variant, themed: bool,
        component := "") -> void:
    var rim: Variant = CLEAR
    var line: Variant = 0
    var raised: bool = paint in [PAPER] and radius in [R_DIALOG,R_FRAME,R_GROUP]
    var cap: bool = paint in [FRAME_RIM] and radius in [R_CHIP]
    if raised:
        rim = FRAME_RIM
        line = SELECT
    elif cap:
        rim = KEYCAP
        line = FOCUS
    var part := component
    if not part:
        part = "dialog" if raised else ("card" if _card_fill(paint) and radius in [R_CARD,R_GROUP,R_DIALOG,R_CONTROL] else "")
    var face := plate(paint,radius,x,y,0,rim,line,themed,part) as Surface
    if raised:
        _shadow(face,SNUG,FRAME_SHADOW,themed)
        _bevel(face,FRAME_EDGE,SNUG,themed)
        c.draw.connect(_draw_lip.bind(c))
    elif cap: _shadow(face,XXS,FRAME_SHADOW,themed)
    c.add_theme_stylebox_override("panel",face)

static func pad(p:Node,x:Variant=XL,y:Variant=LG)->MarginContainer:
    var c=MarginContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    for side in ["left","right"]:
        bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(x))
    for side in ["top","bottom"]:
        bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(y))
    attach(p,c)
    return c

static func row(p:Node,gap:Variant=MD,align:=BoxContainer.ALIGNMENT_BEGIN)->HBoxContainer:
    var c=HBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c


static func preferences_list(parent: Control) -> VBoxContainer:
    var card := sheet(parent,WHITE,R_CARD,0,0,0,true,"card.preferences")
    card.name = "PreferencesCard"
    var list := col(card,0)
    list.set_meta(&"preferences_list",true)
    list.child_order_changed.connect(_fit_preference_rows.bind(list))
    return list


static func preferences_divider(list: Control) -> void:
    if list.get_child_count():
        var divider := panel(list,CARD_OUTLINE,0)
        divider.name = "PreferencesRowDivider"
        min_height(divider,RULE)


static func preference_row(list: Control, title: String, subtitle := "") -> HBoxContainer:
    preferences_divider(list)
    var inset := pad(list,LG,SNUG)
    min_height(inset,ROW_SM)
    var line := row(inset,SNUG)
    var labels := col(line,XXS)
    stretch(labels)
    _wrap(txt(labels,title,BODY,INK,REGULAR))
    if subtitle: _wrap(txt(labels,subtitle,CAPTION,SOFT,REGULAR))
    return line


static func activate_preference_row(line: Control, action: BaseButton) -> void:
    var inset := line.get_parent_control()
    var hover := plate(CLEAR,R_CARD,0,0,0,CLEAR,0,true,"preference_row","hover")
    var pressed := plate(CLEAR,R_CARD,0,0,0,CLEAR,0,true,"preference_row","pressed")
    _track_preference_row(inset,[hover,pressed])
    var popup: PopupMenu = action.get_popup() if action is OptionButton else null
    inset.mouse_filter = Control.MOUSE_FILTER_PASS
    inset.draw.connect(func():
        var open: bool = popup != null and popup.visible
        if action.disabled or not (open or inset.get_global_rect().has_point(inset.get_global_mouse_position())):
            return
        var down := not open and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
        inset.draw_style_box(pressed if down else hover,Rect2(Vector2.ZERO,inset.size)))
    for control: Control in [inset,action]:
        control.mouse_entered.connect(inset.queue_redraw)
        control.mouse_exited.connect(inset.queue_redraw)
    action.button_down.connect(inset.queue_redraw)
    action.button_up.connect(inset.queue_redraw)
    if popup: popup.visibility_changed.connect(inset.queue_redraw)
    watch_draw(inset)
    inset.gui_input.connect(func(event: InputEvent):
        if action.disabled or not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
            return
        inset.queue_redraw()
        if event.pressed: return
        action.grab_focus(true)
        if action is OptionButton: action.show_popup()
        else: action.pressed.emit()
        inset.accept_event())


static func style_preference_link(row: Control, button: Button) -> void:
    style_button(button,CLEAR,INK,R_CARD,0,CLEAR,true,0,0,"preference_row")
    var styles: Array[Surface] = []
    for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
        styles.append(button.get_theme_stylebox(state) as Surface)
    _track_preference_row(row,styles)


static func _track_preference_row(row: Control, styles: Array) -> void:
    row.set_meta(&"preferences_surfaces",styles)
    _fit_preference_rows(row.get_parent())


static func _fit_preference_rows(list: Control) -> void:
    var last := list.get_child_count() - 1
    for row: Control in list.get_children():
        for style: Surface in row.get_meta(&"preferences_surfaces",[]):
            style.round_top = row.get_index() == 0
            style.round_bottom = row.get_index() == last
            style.measure()


static func col(p:Node,gap:Variant=GAP,align:=BoxContainer.ALIGNMENT_BEGIN)->VBoxContainer:
    var c=VBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c
static func grid(p:Node,columns:int,gap:Variant=GAP)->GridContainer:
    var c=GridContainer.new()
    c.columns=columns
    bind_appearance(c, ^"theme_override_constants/h_separation", _separation.bind(gap))
    bind_appearance(c, ^"theme_override_constants/v_separation", _separation.bind(gap))
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    attach(p,c)
    return c

static func center(p:Node)->CenterContainer:
    var c=CenterContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    attach(p,c)
    return c

static func gap(p:Node,w:Variant=0,h:Variant=0)->Control:
    var c=Control.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    bind_appearance(c, ^"custom_minimum_size", _spacer.bind(w,h))
    if not w and not h: stretch(c,true)
    return attach(p,c)

static func _spacer(w: Variant, h: Variant) -> Vector2:
    return Vector2(_separation(w), _separation(h))


static func scroll(p:Node,height:=0.,horizontal:=false)->ScrollContainer:
    var s=ScrollContainer.new()
    s.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
    s.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED if horizontal else ScrollContainer.SCROLL_MODE_AUTO
    s.custom_minimum_size.y=height
    s.follow_focus=true
    attach(p,s)
    stretch(s,true)
    return s

static func txt(p:Node,words:String,px:Variant=BODY,color:Variant=INK,weight:Variant=STRONG,align:=HORIZONTAL_ALIGNMENT_LEFT)->Label:
    var c=Label.new()
    c.text=words
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    if px in [HEADING,TITLE,DISPLAY]: bind_appearance(c, ^"theme_override_fonts/font", heading_font)
    else: _typeface(c,weight)
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
    font_color(c, color)
    c.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    c.horizontal_alignment=align
    attach(p,c)
    return c

static func wrap(c:Label)->Label:
    return _wrap(c)


static func _wrap(c: Label) -> Label:
    c.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    separation(c,HAIR,&"line_spacing")
    stretch(c)
    return c

static func trim(c:Label,width:=0.)->Label:
    c.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    c.clip_text=true
    c.custom_minimum_size.x=width
    stretch(c)
    return c

# A centered stroke keeps white lettering readable over bright scenery.
static func over_world(c:Label,size:Variant=FOCUS)->Label:
    bind_appearance(c, ^"theme_override_colors/font_outline_color", tint.bind(alpha(NIGHT,.82)))
    bind_appearance(c, ^"theme_override_constants/outline_size", scaled.bind(size,""))
    return c

static func texture(p:Node,t:Texture2D,size:Variant=ICON_XL,size_y:float=-1.)->TextureRect:
    var c=TextureRect.new()
    c.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    c.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    if size is StringName:
        bind_appearance(c, ^"custom_minimum_size", _glyph_extent.bind(size))
    else:
        c.custom_minimum_size=Vector2(size,size if size_y<0 else size_y)
    c.size_flags_vertical=MID
    c.texture=t
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    attach(p,c)
    return c

# Mask the artwork to the same inset corners as the enclosing list row.
static func thumbnail(parent: Node, art: Texture2D, side: Variant = BADGE) -> TextureRect:
    var frame := sheet(parent,FACE,R_SMALL,0,0)
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    frame.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
    frame.size_flags_vertical = MID
    var picture := texture(frame,art,side)
    picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
    return picture

static func glyph(p:Node,key:String,size:Variant=ICON,colr:Variant=INK,filled:=false)->TextureRect:
    var c := texture(p,null,0.)
    glyph_icon(c,key,colr,filled)
    bind_appearance(c, ^"custom_minimum_size", _glyph_extent.bind(size))
    return c

static func glyph_icon(c: Control, key: String, color: Variant, filled := false, themed := true) -> void:
    var property := ^"texture" if c is TextureRect else ^"icon"
    _sample_icon(c,true)
    if themed:
        var part: String = c.get_meta(&"paint_component","")
        if c is Button:
            # Keep one Ink mask per symbol. Godot can then use the same state
            # colors for the symbol and the label, including disabled actions.
            bind_appearance(c,property,Ink.line.bind(key,Color.WHITE,filled))
            for state in BUTTON_STATES:
                bind_appearance(c,NodePath("theme_override_colors/icon_"+state+"_color"),
                    _button_ink.bind(part,state,color))
            bind_appearance(c,^"theme_override_colors/icon_disabled_color",c.get_theme_color.bind(&"font_disabled_color"))
            return
        bind_appearance(c,property,func() -> Texture2D:
            return glyph_texture(key,_component_ink(part,"normal",color),filled))
    else: c.set_indexed(property,Ink.line(key,color,filled))


static func bind_icon(c: Control, resolve: Callable) -> void:
    var property := ^"texture" if c is TextureRect else ^"icon"
    var resolve_icon := func() -> Texture2D:
        var artwork: Texture2D = resolve.call()
        _sample_icon(c,artwork != null and artwork.has_meta(Ink.LINE_GLYPH),
            artwork != null and artwork.has_meta(Badges.SVG_BADGE))
        return artwork
    bind_appearance(c,property,resolve_icon)


static func _sample_icon(c: Control, line_glyph: bool, illustrated_badge := false) -> void:
    # Ink already has antialiased edges at 3x. Sampling its mip pyramid
    # softens strokes that are only one or two pixels wide on screen.
    c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if line_glyph else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    if not c is TextureRect: return
    if illustrated_badge and not c.material:
        if not _badge_sampling:
            _badge_sampling = ShaderMaterial.new()
            _badge_sampling.shader = BADGE_SAMPLING
        c.material = _badge_sampling
    elif not illustrated_badge and _badge_sampling and c.material == _badge_sampling:
        c.material = null


static func glyph_texture(key: String, color: Variant, filled := false, centered := false) -> Texture2D:
    return Ink.line(key,foreground(color),filled,centered)

static func _cue():
    if audio and audio.get_ref():audio.get_ref().cue("click")

static func connect_click(c:BaseButton,act:Callable):
    c.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    c.focus_mode=Control.FOCUS_ALL
    c.pressed.connect(_cue)
    if act.is_valid():c.pressed.connect(act)

# Height selects a coherent inset, radius, label and glyph. Use zeros only
# for controls whose child layout or host window provides that dimension.
const BUTTONS := {
    MINI: [SM, R_CHIP, CAPTION, ICON_SM],
    DENSE: [SM, R_SMALL, SMALL, ICON_SM],
    COMPACT: [GAP, R_SMALL, SMALL, ICON_MD],
    TOOL: [MD, R_SMALL, SMALL, ICON_MD],
    ACTION: [LG, R_CONTROL, BODY, ICON],
    LARGE: [LG, R_CONTROL, BODY, ICON],
    HERO: [XL, R_CARD, LEAD, ICON_LG],
}


# Action intent picks the face and matching label. The size preset owns the
# inset, corner, type and symbol so adjacent actions share the same geometry.
static func primary(parent: Node, words: String, act: Callable, icon := "", height: StringName = ACTION) -> Button:
    return button(parent,words,act,ACTIVE,ACTIVE_INK,icon,height)


static func secondary(parent: Node, words: String, act: Callable, icon := "", height: StringName = ACTION) -> Button:
    return button(parent,words,act,FACE,INK,icon,height)


static func cancel(parent: Node, words: String, act: Callable, icon := "", height: StringName = ACTION) -> Button:
    return button(parent,words,act,CANCEL_FILL,ACTIVE_INK,icon,height)


static func danger(parent: Node, words: String, act: Callable, icon := "", height: StringName = ACTION) -> Button:
    return button(parent,words,act,DANGER_FILL,ACTIVE_INK,icon,height)


# A tile owns its artwork and caption. Install its final state styles once,
# without constructing six ordinary button faces only to replace them.
static func shortcut_tile(parent: Node, act: Callable, height: Variant, selected := false,
        radius: Variant = R_CONTROL, symbol := "", ink: Variant = INK) -> Button:
    var spec: Array = BUTTONS.get(height, BUTTONS[ACTION])
    var tile := _button_control(height,spec[2],spec[3])
    style_shortcut(tile,selected,radius)
    if symbol and BUTTONS.has(height): min_width(tile,height)
    _attach_button(parent,tile,act,symbol,ink,true)
    return tile


# The caller supplies the contents. Install the choice faces before attaching the tile.
static func choice_tile(parent: Node, act: Callable, active := false) -> Button:
    var spec: Array = BUTTONS[ACTION]
    var tile := _button_control(ACTION,spec[2],spec[3])
    set_choice(tile,active)
    _attach_button(parent,tile,act,"",INK,true)
    return tile


static func _button_control(height: Variant, px: Variant, symbol_size: Variant) -> Button:
    var c := Button.new()
    min_height(c,height)
    c.size_flags_vertical = MID
    _typeface(c,HEAVY)
    type_size(c,px)
    separation(c,SM,&"h_separation")
    icon_width(c,symbol_size)
    return c


static func button(p: Node, words: String, act: Callable = Callable(), bg: Variant = FOG,
        fg: Variant = INK, icon: Variant = "", height: Variant = ACTION, padx: Variant = null,
        r: Variant = null, px: Variant = null, themed := true, part := "", inset_focus := false) -> Button:
    var spec: Array = BUTTONS.get(height, BUTTONS[ACTION])
    if padx == null: padx = spec[0]
    if r == null: r = spec[1]
    if px == null: px = spec[2]
    # Map the existing standard action recipes, leaving painted artwork,
    # installed plugin roles, transparent rows and icon palettes intact.
    if bg in [FOG]: bg = FACE
    if words and fg in [WHITE]:
        if bg in [PINE]: bg = ACTIVE
        elif bg in [CORAL]: bg = DANGER_FILL
    if bg in [SUN] and fg in [DARK,INK]: bg = ACTIVE
    if bg in ACTION_FILLS and fg in [WHITE,INK,DARK]: fg = ACTIVE_INK
    var c := _button_control(height,px,spec[3])
    if inset_focus: c.set_meta(&"inset_focus", true)
    c.text = words
    if not words and icon and BUTTONS.has(height):
        min_width(c,height)
    elif words and p is HBoxContainer and BUTTONS.has(height):
        # Let Godot measure translated text before limiting the row allocation.
        # Enabling ellipsis unconditionally would collapse its intrinsic width.
        min_width(c,height)
        bind_appearance(c, ^"custom_maximum_size:x", control_size.bind(LIMIT))

    style_button(c,bg,fg,r,padx,CLEAR,themed,null,0,part)
    _attach_button(p,c,act,icon,fg,themed)
    if c.custom_maximum_size.x > 0 and c.get_minimum_size().x > c.custom_maximum_size.x:
        c.tooltip_text = words
        c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        min_width(c,LIMIT)
    return c


# Reserve the widest state of a text action so the target stays under the pointer.
# Measure after theme changes, when both the typeface and the surface insets are live.
static func reserve_labels(c: Button, labels: Array[String], minimum := NORMAL) -> void:
    var measure := func():
        var face := c.get_theme_font(&"font")
        var size := c.get_theme_font_size(&"font_size")
        var padding := c.get_theme_stylebox(&"normal").get_minimum_size().x
        var width := control_size(minimum)
        for words: String in labels:
            width = maxf(width,ceilf(face.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x) + padding)
        c.custom_minimum_size.x = minf(width,control_size(LIMIT))
    measure.call()
    watch_palette(c,measure)


static func _attach_button(p: Node, c: Button, act: Callable, icon: Variant, fg: Variant, themed: bool) -> void:
    if icon is Texture2D:c.icon=icon
    elif icon is String and not icon.is_empty():
        c.set_meta(&"button_symbol",icon)
        glyph_icon(c,icon,fg,false,themed)
    c.expand_icon=c.text.is_empty()
    if c.text.is_empty():c.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    connect_click(c,act)
    attach(p,c)


static func _button_part(bg: Variant) -> String:
    match bg:
        ACTIVE: return "button.primary"
        DANGER_FILL: return "button.danger"
        CANCEL_FILL: return "button.cancel"
        CLEAR: return "button.quiet"
    return "button"


static func _button_ink(part: String, state: String, fg: Variant) -> Color:
    var custom: Variant = Palette.plugin_state(fg,state,"text")
    return _component_color(part,state,"ink",custom if custom is Color else fg,"text",fg)


static func style_button(c: Button, bg: Variant, fg: Variant, radius: Variant, padding: Variant = 0,
        edge: Variant = CLEAR, themed := true, line: Variant = null, depth: Variant = 0,
        component := "") -> void:
    var part := (component if component else _button_part(bg)) if themed else ""
    c.set_meta(&"paint_component",part)
    var focus := func(_usage: String) -> Color:
        var custom: Variant = Palette.plugin_state(bg, "focus", "border")
        return custom if custom is Color else _border(&"button_focus")
    c.add_theme_stylebox_override("focus",focus_ring(radius,focus,FOCUS,c.has_meta(&"inset_focus") or part == WINDOW_CONTROL,part))
    var action: bool = bg in ACTION_FILLS
    var raised: bool = action or bg in [PAPER,FOG] or _card_fill(bg)
    var book_tab := c.has_meta(&"tab_title")
    var shadowed: bool = not book_tab and (depth or action or (raised and component == "button.close"))
    if line == null:
        if raised:
            line = BUTTON_OUTLINE
            if _border(edge).a == 0.: edge = ACTIVE_OUTLINE if action else CONTROL_OUTLINE
        elif _border(edge).a > 0.:
            line = RULE
    var lip: Variant = BUTTON_LIP
    if bg in [ACTIVE]:
        lip = ACTIVE_LIP
    elif action:
        lip = func(usage: String) -> Color:
            var amount := Config.number("ui.palette.shared", "action_bevel_blend", .23, 0., 1.)
            return Palette.resolve(bg, usage).lerp(Palette.resolve(ACTIVE_INK, usage), amount)
    if raised and not c.draw.is_connected(_draw_lip.bind(c)):
        c.draw.connect(_draw_lip.bind(c))
    if not c.mouse_entered.is_connected(_hover_button.bind(c,true)):
        c.mouse_entered.connect(_hover_button.bind(c,true))
        c.mouse_exited.connect(_hover_button.bind(c,false))
        if not c is OptionButton:
            c.button_down.connect(_press_button.bind(c,true))
            c.button_up.connect(_press_button.bind(c,false))
    for state in ["normal","hover","pressed","disabled","hover_pressed"]:
        var fill := func(_usage: String) -> Color: return _button_color(state,bg,part)
        var border: Variant = &"quiet_outline" if action and state == "disabled" else edge
        var style := _component_face(fill,radius,padding,0,border,line,themed,part,state,bg)
        if raised:
            _bevel(style,BUTTON_LIP if state == "disabled" else lip,BUTTON_BEVEL,themed)
        if shadowed and state in ["normal","hover"]:
            _shadow(style,depth if depth else XXS,FRAME_SHADOW,themed)
        c.add_theme_stylebox_override(state,style)
    for state in BUTTON_STATES:
        var key := &"font_color" if state == "normal" else StringName("font_" + state + "_color")
        if themed: bind_appearance(c,NodePath("theme_override_colors/"+key),_button_ink.bind(part,state,fg))
        else: c.add_theme_color_override(key,_button_ink(part,state,fg))
    var disabled_ink := func():
        var custom: Variant = Palette.plugin_state(fg, "disabled", "text")
        if custom is Color: return custom
        return foreground(&"button_disabled_text") if background(bg).a >= .3 else Color(foreground(fg),.72)
    if themed: bind_appearance(c,^"theme_override_colors/font_disabled_color",
        _component_color.bind(part,"disabled","ink",disabled_ink.unbind(1),"text",fg))
    else: c.add_theme_color_override("font_disabled_color",disabled_ink.call())


static func _hover_button(c: Button, entering: bool) -> void:
    # A disabled button can still report a captured mouse button, but emits
    # no button_up to release a tint when that drag ends.
    if c.button_pressed and not c.disabled:
        # Dragging out cancels a momentary press until the pointer returns.
        if c.toggle_mode or c.keep_pressed_outside: return
        _press_button(c,entering)
        return
    _tint_button(c,&"hover" if entering else &"normal")


static func _press_button(c: Button, down: bool) -> void:
    c.self_modulate = color(&"button_down_modulate" if down else &"button_up_modulate")
    if c.toggle_mode and not c is OptionButton: return
    var state := &"hover" if c.is_hovered() else &"normal"
    if down: state = &"hover_pressed" if c is OptionButton and c.is_hovered() else &"pressed"
    _tint_button(c,state,.07 if down else .12)


# Animate the two private styleboxes in place, never position or minimum size.
# As a result, the hit target and the surrounding container stay still.
static func _tint_button(c: Button, state: StringName, duration := .12) -> void:
    var previous: StringName = c.get_meta(&"paint_state",&"normal")
    if previous == state: return
    c.set_meta(&"paint_state",state)
    var before := c.get_theme_stylebox(previous) as Surface
    var after := c.get_theme_stylebox(state) as Surface
    # Some controls install their own shared, static plates over Paint's.
    if not before or not after or before.state != previous or after.state != state: return
    var start := before.bg_color
    before.finish_tint()
    after.finish_tint()
    if reduced_motion or c.disabled or not c.is_visible_in_tree() or start == after.bg_color: return
    after.tint_target = after.bg_color
    after.bg_color = start
    var subtle := after.part in ["preference_row","navigation","navigation.selected",WINDOW_CONTROL]
    var tween := motion(c,after.set_bg_color,start,after.tint_target,duration,QUAD if subtle else QUINT)
    if tween: after.transition = weakref(tween)

static func _button_color(state: String, base_bg: Variant, part := "") -> Color:
    var custom: Variant = Palette.plugin_state(base_bg, state, "surface")
    if custom is Color: return custom
    var bg := _component_color(part,"normal","fill",base_bg,"surface")
    var section := Palette.section()
    match state:
        "normal": return bg
        "disabled":
            var fill := background(&"button_disabled_background") if bg.a >= .3 else bg
            return Color(fill,bg.a * Config.number(section,"disabled_opacity",.57,0.,1.))
        "hover":
            if bg.a < .3: return background(&"button_hover_transparent")
            if base_bg in ACTION_FILLS:
                var amount := Config.number("ui.palette.shared", "action_hover_blend", .18, 0., 1.)
                return bg.lerp(background(KEYCAP), amount)
            if base_bg in [FACE,PAPER,WHITE,FOG]:
                return bg.lerp(background(&"button_hover_accent"),Config.number(section,"bright_hover_blend",.24,0.,1.))
            return bg.lerp(background(&"button_hover_tint"),Config.number(section,"button_hover_blend",.105,0.,1.))
        _:
            if bg.a <= .2: return background(&"button_pressed_transparent")
            return bg.lerp(background(&"button_pressed_tint"),Config.number(section,"button_pressed_blend",.088,0.,1.))

static func style_shortcut(c: Button, selected: bool, radius: Variant = R_CARD, bg: Variant = FACE, part := "") -> void:
    style_button(c,ACTIVE if selected else bg,ACTIVE_INK if selected else INK,
        radius,0,ACTIVE_OUTLINE if selected else &"hud.shortcut_border",true,BUTTON_TILE_OUTLINE,XS,part)


static func round_btn(p: Node, key: String, hint: String, action: Callable = Callable(),
        size: Variant = ACTION, bg: Variant = FOG, fg: Variant = INK, themed := true) -> Button:
    var part := "button.close" if key == "close" else ""
    var c := button(p,"",action,bg,fg,key,size,0,R_FRAME,BODY,themed,part)
    # Empty icon slots can receive illustrated artwork after construction.
    if key.is_empty(): c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    if not c.custom_minimum_size.x: bind_appearance(c, ^"custom_minimum_size:x", control_size.bind(size))
    c.tooltip_text = hint
    c.accessibility_name = hint
    return c


static func badge_button(parent: Node, key: String, hint: String, action: Callable,
        size: Variant, bg: Variant = FOG) -> Button:
    var button := round_btn(parent,"",hint,action,size,bg)
    button.icon = badge_texture("res://assets/badges/%s.svg" % key)
    var art := ICON if size in [DENSE, COMPACT] else ICON_XL if size == TOOL else ICON_FEATURE
    # Icon scale and control scale can move in opposite directions. Keep the
    # square's diagonal within the circular frame even at the smallest size.
    bind_appearance(button, ^"theme_override_constants/icon_max_width", func() -> int:
        return mini(_icon_width(art),floori(control_size(size) / sqrt(2.))))
    return button


# The book index shares the paper with its page. Keep the icon and label
# aligned as the bookmark moves between destinations.
static func category(parent: Node, title: String, symbol: String, action: Callable, icon_only := false) -> Button:
    if icon_only:
        var tab := button(parent,"",action,FACE,INK,symbol,LARGE,0,R_CONTROL,null,true,"navigation")
        tab.set_meta(&"tab_title",title)
        tab.set_meta(&"tab_active",true)
        tab.size_flags_vertical = Control.SIZE_FILL
        set_category(tab,false)
        return tab
    var c := button(parent,title,action,CLEAR,INK,symbol,LARGE,SM,R_SMALL,SMALL,true,"navigation")
    c.alignment = HORIZONTAL_ALIGNMENT_LEFT
    separation(c,SM,&"h_separation")
    var current := fill(pad(c,SM,0))
    current.name = "CurrentCategory"
    glyph(current,"bookmark",ICON_SM,&"settings.navigation_mark",true).size_flags_horizontal = Control.SIZE_SHRINK_END
    current.visible = false
    _reserve_bookmark(c)
    return c


static func _reserve_bookmark(c: Button) -> void:
    for state in ["normal","hover","pressed","hover_pressed","disabled"]:
        var face := c.get_theme_stylebox(state) as Surface
        face.trailing_icon = ICON_SM
        face.measure()


static func set_category(c: Button, active: bool) -> void:
    if c.has_meta(&"tab_title"):
        if c.get_meta(&"tab_active") == active: return
        c.set_meta(&"tab_active",active)
        var ink := ACTIVE_INK if active else INK
        style_button(c,ACTIVE if active else FACE,ink,R_CONTROL,0,ACTIVE_OUTLINE if active else FRAME_RIM,
            true,BUTTON_TILE_OUTLINE,0,"navigation.selected" if active else "navigation")
        # A strip the width of LG tucks behind the sheet. Center the symbol
        # on the visible tab and leave the sheet in front of the focus ring.
        for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
            var surface := c.get_theme_stylebox(state) as Surface
            surface.square_end = SIDE_RIGHT
            surface.measure()
            if state != "focus":
                bind_appearance(surface,^"content_margin_right",_separation.bind(LG))
        glyph_icon(c,c.get_meta(&"button_symbol"),ink)
        c.accessibility_name = str(c.get_meta(&"tab_title")) + (L10n.text(", selected") if active else "")
        return
    var current := c.get_node("CurrentCategory") as Control
    if current.visible == active: return
    var label := ACTIVE_INK if active else INK
    style_button(c,&"settings.navigation" if active else CLEAR,label,R_SMALL,SM,CLEAR,true,null,0,
        "navigation.selected" if active else "navigation")
    _reserve_bookmark(c)
    if c.has_meta(&"button_symbol"): glyph_icon(c,c.get_meta(&"button_symbol"),label)
    c.accessibility_name = c.text + (L10n.text(", selected") if active else "")
    current.visible = active


static func set_choice(c: Button, active: bool, show_check := true, ribbon := &"") -> void:
    var ink := ACTIVE_INK if active else INK
    if ribbon:
        # Destination colors identify places even when the selection changes.
        ink = KEYCAP
        style_button(c,ribbon,ink,R_CONTROL,MD)
    else:
        style_button(c,ACTIVE if active else FACE,ink,R_CONTROL,SM,ACTIVE_OUTLINE if active else CONTROL_OUTLINE,
            true,BUTTON_TILE_OUTLINE,XXS,"choice.selected" if active else "choice")
    var suffix := L10n.text(", selected")
    var name := c.text if c.text else c.accessibility_name.trim_suffix(suffix)
    if not name: name = c.tooltip_text
    if name: c.accessibility_name = name + (suffix if active else "")
    if c.has_meta(&"button_symbol"): glyph_icon(c,c.get_meta(&"button_symbol"),ink)
    var mark := c.get_node_or_null("ChoiceMark") as Control
    if active and show_check and not mark and ribbon:
        mark = fill(pad(c,MD,0))
        mark.name = "ChoiceMark"
        glyph(mark,"check",ICON,ink).size_flags_horizontal = Control.SIZE_SHRINK_END
    if active and show_check and not mark:
        mark = panel(c,CLEAR,R_FRAME)
        mark.name = "ChoiceMark"
        mark.add_theme_stylebox_override("panel",plate(FRAME_RIM,R_FRAME,0,0,0,KEYCAP,FOCUS))
        mark.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
        mark.grow_horizontal = Control.GROW_DIRECTION_BEGIN
        min_width(mark,ICON_LG)
        min_height(mark,ICON_LG)
        bind_appearance(mark,^"offset_top",_inset.bind(SNUG,-1.))
        bind_appearance(mark,^"offset_right",_inset.bind(XS,1.))
        fill(glyph(mark,"check",ICON_SM,KEYCAP),XS)
    if mark: mark.visible = active and show_check


# The finish is item artwork. Keep the check on a known surface even when
# the player chooses a color that matches the current theme's ink.
static func finish_swatch(parent: Node, title: String, paint: Variant, active: bool, act: Callable,
        size: StringName = ACTION) -> Button:
    var button := round_btn(parent,"",title,act,size)
    var sample := panel(button,paint,R_SMALL)
    sample.name = "FinishColor"
    sample.add_theme_stylebox_override("panel",plate(paint,R_SMALL,0,0,0,&"pockets.swatches_panel",RULE))
    fill(sample,XS)
    set_finish_swatch(button,active)
    return button


static func set_finish_swatch(button: Button, active: bool) -> void:
    set_choice(button,active,false)
    var mark := button.get_node_or_null("ChoiceMark") as Control
    if not active:
        if mark:
            button.remove_child(mark)
            mark.queue_free()
        return
    if mark:
        mark.show()
        return
    mark = fill(center(button))
    mark.name = "ChoiceMark"
    var badge := panel(mark,FRAME_RIM,R_FRAME)
    badge.name = "FinishCheck"
    min_width(badge,ICON)
    min_height(badge,ICON)
    fill(glyph(badge,"check",ICON_XS,KEYCAP),XS)


# The owner commits a change first, then calls set_toggle with the saved
# value. This also works for asynchronous device settings and managed options.
static func toggle(parent: Node, title: String, on: bool, action: Callable) -> Button:
    var c := button(parent,"",action,CLEAR,INK,"",ACTION,GAP,R_FRAME,SMALL)
    c.set_meta(&"setting_title",title)
    bind_appearance(c,^"custom_minimum_size:x",_toggle_width)
    bind_appearance(c,^"custom_minimum_size:y",func(): return control_size(
        ACTION if Interface.control("toggle_labels",true) else TOGGLE_HEIGHT))
    var thumb := panel(c,CLEAR,R_FRAME)
    thumb.name = "Thumb"
    thumb.draw.connect(_draw_lip.bind(thumb))
    c.draw.connect(func():
        var style: Surface = thumb.get_theme_stylebox("panel") as Surface
        if style:
            var labeled: bool = Interface.control("toggle_labels",true)
            var stroke := px(RULE) if c.disabled and labeled else 0
            if style.border_width_top != stroke: style.set_border_width_all(stroke))
    var position_thumb := _position_thumb.bind(c,thumb)
    c.resized.connect(position_thumb)
    watch_palette(c,position_thumb)
    set_toggle(c,on)
    return c


# Measure both localized labels before the first press. A change of value
# must leave room for the thumb without resizing the row or covering text.
static func _toggle_width() -> float:
    var face := font(HEAVY)
    var size := _font_size(SMALL)
    var width := float(px(TOGGLE))
    var thumb := px(SNUG) + px(ICON_LG) + px(SM)
    for on in [false,true]:
        var part := "toggle.on" if on else "toggle"
        var padding := _separation(part_metric(part,"","padding_x",GAP))
        var words := L10n.text("On") if on else L10n.text("Off")
        var label := face.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
        width = maxf(width,ceilf(label) + padding + maxi(padding,thumb))
    return width


static func _position_thumb(c: Button, thumb: Panel) -> void:
    var labeled: bool = Interface.control("toggle_labels",true)
    var inset := px(SNUG if labeled else TOGGLE_INSET)
    var diameter := maxf(0.,minf(px(ICON_LG if labeled else TOGGLE_THUMB),c.size.y-2*inset))
    var travel := maxf(0.,c.size.x-2*inset-diameter)
    thumb.size = Vector2.ONE * diameter
    thumb.position = Vector2(inset+travel*thumb.get_meta(&"progress",0.),(c.size.y-diameter)*.5).round()


static func set_toggle(c: Button, on: bool) -> void:
    var thumb := c.get_node("Thumb") as Panel
    var words := L10n.text("On") if on else L10n.text("Off")
    var label := L10n.text(str(c.get_meta(&"setting_title"))) + " · " + words
    if c.get_meta(&"setting_on",not on) == on and c.accessibility_name == label: return
    c.set_meta(&"setting_on",on)
    bind_appearance(c,^"text",func(): return words if Interface.control("toggle_labels",true) else "")
    c.alignment = HORIZONTAL_ALIGNMENT_LEFT if on else HORIZONTAL_ALIGNMENT_RIGHT
    c.accessibility_name = label
    var ink: Variant = background.bind(PAPER).unbind(1) if on else INK
    var part := "toggle.on" if on else "toggle"
    style_button(c,HEADING_INK if on else &"settings.switch_idle",ink,R_FRAME,GAP,CONTROL_OUTLINE,true,BUTTON_OUTLINE,0,part)
    var hover := &"settings.switch_on_hover" if on else &"settings.switch_off_hover"
    c.add_theme_stylebox_override("hover",plate(hover,R_FRAME,GAP,0,0,CONTROL_OUTLINE,BUTTON_OUTLINE,true,part,"hover"))
    var face := plate(PAPER if on else foreground.bind(SOFT).unbind(1),R_FRAME,0,0,0,&"quiet_outline",0,true,
        "toggle_thumb.on" if on else "toggle_thumb") as Surface
    _bevel(face,FRAME_SHADOW,BUTTON_BEVEL)
    thumb.add_theme_stylebox_override("panel",face)
    if thumb.has_meta(&"slide"):
        var previous: Tween = thumb.get_meta(&"slide")
        if previous and previous.is_valid(): previous.kill()
    var dest := float(on)
    var place := func(fraction: float):
        thumb.set_meta(&"progress",fraction)
        _position_thumb(c,thumb)
    if not thumb.has_meta(&"progress") or not c.is_visible_in_tree():
        place.call(dest)
    else:
        var tween := motion(c,place,thumb.get_meta(&"progress"),dest,.16)
        if tween: thumb.set_meta(&"slide",tween)


static func dropdown(parent: Node, title: String, hide_scrollbar := false) -> OptionButton:
    var c := OptionButton.new()
    c.accessibility_name = title
    c.fit_to_longest_item = false
    c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    c.size_flags_vertical = MID
    min_width(c,PICKER)
    min_height(c,TOOL)
    type_size(c,SMALL)
    _typeface(c,STRONG)
    separation(c,SM,&"arrow_margin")
    separation(c,SM,&"h_separation")
    style_button(c,FACE,INK,R_SMALL,MD,CLEAR,true,null,0,"dropdown")
    c.add_theme_constant_override("modulate_arrow",1)
    var popup := c.get_popup()
    popup.theme = theme()
    if hide_scrollbar:
        for list: ScrollContainer in popup.find_children("*","ScrollContainer",true,false):
            list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
    popup.visibility_changed.connect(_open_dropdown.bind(c,popup))
    popup.window_input.connect(_restore_dropdown_focus.bind(c))
    bind_appearance(c,^"theme_override_icons/arrow",_symbol_icon.bind("down",Color.WHITE))
    popup.about_to_popup.connect(func():
        bind_appearance(c,^"theme_override_icons/arrow",_symbol_icon.bind("up",Color.WHITE)))
    popup.popup_hide.connect(func():
        bind_appearance(c,^"theme_override_icons/arrow",_symbol_icon.bind("down",Color.WHITE)))
    attach(parent,c)
    return c


static func _restore_dropdown_focus(event: InputEvent, anchor: OptionButton) -> void:
    if not anchor.has_focus(): return
    # The popup handles keys in its own window; the anchor keeps its original focus style.
    if event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_cancel"):
        anchor.grab_focus()
    elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        anchor.grab_focus(true)


static func _open_dropdown(anchor: OptionButton, popup: PopupMenu) -> void:
    _press_button(anchor,popup.visible)
    if not popup.visible: return
    # Opening with a pointer starts keyboard navigation from the current choice.
    if anchor.selected >= 0 and not popup.is_item_disabled(anchor.selected):
        popup.set_focused_item.call_deferred(anchor.selected)
    if not popup.is_embedded(): return
    # Keep Godot's edge-aware placement. Leave breathing room only where
    # the menu opens directly below its control and the viewport allows it.
    var bottom := (anchor.get_global_transform_with_canvas() * anchor.size).y
    var gap := px(XS)
    if popup.position.y == roundi(bottom) and popup.position.y + popup.size.y + gap <= anchor.get_viewport_rect().end.y:
        popup.position.y += gap
    # The embedded PopupMenu paints its own PanelContainer. Fade just that
    # canvas item so positioning, hit testing and keyboard focus stay native.
    for panel in popup.get_children(true):
        if not panel is PanelContainer: continue
        if panel.has_meta(&"menu_fade"):
            var previous: Tween = panel.get_meta(&"menu_fade")
            if previous.is_valid(): previous.kill()
        panel.modulate.a = 0.
        var tween := motion(panel,func(t: float): panel.modulate.a = t,0.,1.,.14,EXPO)
        if tween: panel.set_meta(&"menu_fade",tween)
        break


static func input(p:Node,hint:String,initial:="",height:Variant=LARGE,group:="")->LineEdit:
    var c:=LineEdit.new()
    c.placeholder_text=hint
    c.text=initial
    bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(height))
    c.size_flags_vertical=MID
    c.clear_button_enabled=true
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(BODY))
    _typeface(c,REGULAR)
    _editor_colors(c,group)
    font_color(c,scoped(group,SOFT),&"clear_button_color")
    _field_faces(c,MD,XS,group)
    bind_appearance(c,^"theme_override_colors/font_uneditable_color",_component_ink.bind("field","read_only",scoped(group,SOFT)))
    c.add_theme_stylebox_override("focus",focus_ring(R_SMALL,scoped(group,&"button_focus"),FOCUS,false,"field"))
    attach(p,c)
    stretch(c)
    return c

static func text_box(p:Node,hint:String,height:Variant=EDIT_SHORT,label:="")->TextEdit:
    var e=TextEdit.new()
    e.placeholder_text=hint
    e.accessibility_name=label if label else hint
    e.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    bind_appearance(e, ^"custom_minimum_size:y", control_size.bind(height))
    _typeface(e,REGULAR)
    bind_appearance(e, ^"theme_override_font_sizes/font_size", _font_size.bind(BODY))
    _editor_colors(e)
    bind_appearance(e,^"theme_override_colors/font_readonly_color",_component_ink.bind("field","read_only",INK))
    _field_faces(e,LG,GAP)
    e.add_theme_stylebox_override("focus",focus_ring(R_SMALL,&"button_focus",FOCUS,false,"field"))
    attach(p,e)
    stretch(e)
    return e

static func _field_faces(c: Control, x: StringName, y: StringName, group := "") -> void:
    var face := scoped(group,WHITE) if group else &"input_face"
    var idle := face if group else &"readonly_face"
    var rim := scoped(group,&"input_border")
    var border := rim if group else &"quiet_outline"
    c.add_theme_stylebox_override("normal",plate(face,R_SMALL,x,y,0,rim,FOCUS,true,"field"))
    c.add_theme_stylebox_override("read_only",plate(idle,R_SMALL,x,y,0,border,FOCUS,true,"field","read_only"))


static func _editor_colors(c: Control, group := "") -> void:
    bind_appearance(c,^"theme_override_colors/font_color",_component_ink.bind("field","normal",scoped(group,INK)))
    font_color(c,scoped(group,SOFT),&"font_placeholder_color")
    font_color(c,scoped(group,PINE),&"caret_color")
    bind_appearance(c, ^"theme_override_colors/selection_color", tint.bind(scoped(group,&"text_selection")))

static func key(p:Node,words:String,bg:Variant=PAPER,fg:Variant=INK,edge:Variant=null,compact:=false)->PanelContainer:
    if bg in [DARK] and fg in [WHITE]:
        bg = FRAME_RIM
        fg = KEYCAP
    # Keep the square minimum for a single key and leave room for a full
    # modifier chord beside the app icon on a narrow grid tile.
    var c=sheet(p,bg,R_CHIP,XS if compact else SM,XXS)
    if edge != null:
        bind_color(c.get_theme_stylebox("panel"),^"border_color",edge,"border")
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.size_flags_vertical=MID
    min_width(c,ICON_MD if compact else MINI)
    min_height(c,ICON_MD if compact else MINI)
    txt(c,words,MICRO if compact else CAPTION,fg,HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func badge(p:Node,text:String,bg:Variant=MINT,fg:Variant=PINE,px:Variant=SMALL)->PanelContainer:
    if bg in [SUN,ACTIVE] and fg in [DARK,INK]: fg = ACTIVE_INK
    var c=sheet(p,bg,R_CARD,MD,XS)
    c.size_flags_vertical=MID
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    txt(c,text,px,fg,HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func clear(parent:Node):
    for child in parent.get_children():
        parent.remove_child(child)
        child.queue_free()

static func pop(c: Control, shift: Variant = null, duration := .17) -> void:
    if c.has_meta(&"popup_motion"):
        var previous: Tween = c.get_meta(&"popup_motion")
        if previous and previous.is_valid():
            previous.kill()
            c.position = c.get_meta(&"popup_target")
            c.modulate.a = 1.
    if reduced_motion or seconds(duration) <= 0.: return
    var target := c.position
    var offset: Vector2 = Vector2.DOWN * px(GAP) if shift == null else shift
    c.position += offset
    c.modulate.a = 0.
    var tween := motion(c,func(progress: float):
        c.position = target + offset*(1.-progress)
        c.modulate.a = progress,0.,1.,duration,EXPO)
    if tween:
        c.set_meta(&"popup_target",target)
        c.set_meta(&"popup_motion",tween)

static func num_time(seconds:float)->String:
    var sec=maxi(0,int(seconds))
    return "%d:%02d:%02d"%[sec/3600,(sec%3600)/60,sec%60] if sec>=3600 else "%d:%02d"%[sec/60,sec%60]


## The native Chromium HWND uses physical client pixels. This game uses an
## expanded canvas without letterboxing, so both DPI scaling and window resizing
## are handled by the viewport-to-client ratio.
static func pixel_rect(c:Control)->Rect2i:
    var client=Vector2(c.get_window().size)
    var scale=client/c.get_viewport().get_visible_rect().size
    var rect=c.get_global_rect()
    var pos=Vector2i((rect.position*scale).round())
    return Rect2i(pos,Vector2i((rect.end*scale).round())-pos)

