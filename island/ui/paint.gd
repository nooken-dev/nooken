extends "res://ui/metrics.gd"
const Ink=preload("res://ui/ink.gd")
const Art=preload("res://ui/art.gd")
const Badges=preload("res://ui/badge_paint.gd")
const Metrics := preload("res://ui/metrics.gd")
const Palette=preload("res://ui/palette.gd")
const Widgets=preload("res://ui/widget_paint.gd")
const BASE_FONT=preload("res://art/fonts/Nunito.ttf")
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
    var mode: Variant = Config.preferred(settings,"preferences.display","app_theme","dark",Palette.MODES)
    return mode if mode in Palette.MODES else "dark"


static func apply_theme(mode: String) -> void:
    if Palette.apply(mode): _refresh_appearance()


static func set_plugin_colors(id: String, defaults: Dictionary, overrides: Dictionary) -> void:
    Palette.set_plugin_colors(id, defaults, overrides)
    _refresh_appearance()


static func _refresh_appearance() -> void:
    _prune_appearance()
    Badges.refresh()
    for binding in _appearance.values():
        var object: Object = binding.target.get_ref()
        if not is_instance_valid(object): continue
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
    return base * Config.number("ui.motion", "duration_scale", 1., 0., 4.)


static func font(face: Variant = STRONG) -> Font:
    var weight := metric(face) if face is StringName else int(face)
    if not _fonts.has(weight):
        var v=FontVariation.new()
        v.base_font=BASE_FONT
        v.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
        var local=SystemFont.new()
        local.font_names=PackedStringArray(["Microsoft YaHei UI","Segoe UI","Yu Gothic UI"])
        v.fallbacks=[local]
        _fonts[weight]=v
    return _fonts[weight]

# Use the system UI face for settings and technical copy. Fall back to the
# bundled typeface on minimal hosts. Tabular digits keep live readings still.
static func interface_text(c: Control) -> void:
    bind_appearance(c, ^"theme_override_fonts/font", _interface_font)


static func _interface_font() -> Font:
    var weight := metric(TEXT)
    if not _interface_fonts.has(weight):
        var local := SystemFont.new()
        local.font_names = PackedStringArray(["Segoe UI","SF Pro Text","Inter","Noto Sans","DejaVu Sans"])
        local.font_weight = weight
        var face := FontVariation.new()
        face.base_font = local if local.get_font_name() else font(TEXT)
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
    t.set_stylebox("panel","TooltipPanel",plate(DARK,R_CONTROL,MD,SM))
    bind_appearance(t, ^"TooltipLabel/colors/font_color", foreground.bind(WHITE))
    bind_appearance(t, ^"TooltipLabel/font_sizes/font_size", _font_size.bind(SMALL))
    for type in ["HScrollBar","VScrollBar"]:
        t.set_stylebox("scroll",type,plate(&"scroll_track",R_TRACK,XXS,XXS))
        for state in ["grabber","grabber_highlight","grabber_pressed"]:
            t.set_stylebox(state,type,plate(&"scroll_thumb",R_TRACK,XS,XS))
    for type in ["HSlider","VSlider"]:
        t.set_stylebox("slider",type,plate(&"slider_track",R_TRACK,XS,XS))
        t.set_stylebox("grabber_area",type,plate(TEAL,R_TRACK,XS,XS))
        t.set_stylebox("grabber_area_highlight",type,plate(PINE,R_TRACK,XS,XS))
    t.set_stylebox("panel","PopupMenu",plate(WHITE,R_CONTROL,XS,XS,0,&"input_border",RULE))
    t.set_stylebox("hover","PopupMenu",plate(MINT,R_SMALL,SM,SNUG))
    for key in ["font_color","font_hover_color","font_disabled_color","font_accelerator_color","font_separator_color"]:
        var role := INK if key == "font_color" else (PINE if key == "font_hover_color" else SOFT)
        bind_appearance(t,NodePath("PopupMenu/colors/"+key),foreground.bind(role))
    bind_appearance(t,^"PopupMenu/font_sizes/font_size",_font_size.bind(SMALL))
    bind_appearance(t,^"PopupMenu/constants/v_separation",_separation.bind(MD))
    bind_appearance(t,^"PopupMenu/constants/h_separation",_separation.bind(SM))
    return t

# Connect once per material, not once per corner and side. A bound method
# disconnects when Godot releases its StyleBox. Draw-only plates can opt out.
class Surface extends StyleBoxFlat:
    var radius: Variant
    var horizontal: Variant
    var vertical: Variant
    var stroke: Variant
    var ring := false

    func measure() -> void:
        var curve := Metrics.scaled(radius, "corner")
        var x := Metrics.scaled(horizontal, "spacing")
        var y := Metrics.scaled(vertical, "spacing")
        if corner_radius_top_left != curve: set_corner_radius_all(curve)
        if content_margin_left != x:
            content_margin_left = x
            content_margin_right = x
        if content_margin_top != y:
            content_margin_top = y
            content_margin_bottom = y
        if stroke:
            var line := Metrics.scaled(stroke, "")
            if border_width_top != line: set_border_width_all(line)
            if ring and expand_margin_left != line: set_expand_margin_all(line)


static func _flat_plate(radius: Variant, x: Variant, y: Variant, width: Variant = 0, themed := true) -> Surface:
    var style := Surface.new()
    style.radius = radius
    style.horizontal = x
    style.vertical = y
    style.stroke = width
    style.corner_detail = 12
    style.measure()
    if themed: _events.refreshed.connect(style.measure)
    return style


# Keep the old depth slot for positional callers that specify a border after it.
static func plate(color: Variant, r: Variant = R_CARD, x: Variant = 0, y: Variant = 0,
        _depth := 0, edge: Variant = CLEAR, width: Variant = 0, themed := true) -> StyleBoxFlat:
    var style := _flat_plate(r,x,y,width,themed)
    if themed: bind_color(style,^"bg_color",color)
    else: style.bg_color=background(color)
    if width:
        if themed: bind_appearance(style,^"border_color",_border.bind(edge))
        else: style.border_color=_border(edge)
    return style


static func focus_ring(radius: Variant = R_CONTROL, paint: Variant = &"button_focus", width: Variant = FOCUS, inset := false) -> StyleBoxFlat:
    var style := plate(CLEAR,radius,0,0,0,paint,width) as Surface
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

static func sheet(p:Node,color:Variant=PAPER,r:Variant=R_DIALOG,x:Variant=XL,y:Variant=LG,_depth:=0,themed:=true)->PanelContainer:
    var c=PanelContainer.new()
    c.add_theme_stylebox_override("panel",plate(color,r,x,y,0,CLEAR,0,themed))
    attach(p,c)
    return c

static func panel(p:Node,color:Variant=PAPER,r:Variant=R_DIALOG,_depth:int=0,themed:=true) -> Panel:
    var c=Panel.new()
    c.add_theme_stylebox_override("panel",plate(color,r,0,0,0,CLEAR,0,themed))
    attach(p,c)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return c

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
    _typeface(c,weight)
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
    font_color(c, color)
    c.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    c.horizontal_alignment=align
    attach(p,c)
    return c

static func wrap(c:Label)->Label:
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

static func glyph(p:Node,key:String,size:Variant=ICON,colr:Variant=INK,filled:=false)->TextureRect:
    var c := texture(p,null,0.)
    glyph_icon(c,key,colr,filled)
    bind_appearance(c, ^"custom_minimum_size", _glyph_extent.bind(size))
    return c

static func glyph_icon(c: Control, key: String, color: Variant, filled := false, themed := true) -> void:
    var property := ^"texture" if c is TextureRect else ^"icon"
    if themed: bind_appearance(c,property,glyph_texture.bind(key,color,filled))
    else: c.set_indexed(property,Ink.line(key,color,filled))

static func glyph_texture(key: String, color: Variant, filled := false, centered := false) -> Texture2D:
    return Ink.line(key,foreground(color),filled,centered)

static func _cue():
    if audio and audio.get_ref():audio.get_ref().cue("click")

static func connect_click(c:BaseButton,act:Callable):
    c.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    c.focus_mode=Control.FOCUS_ALL
    c.pressed.connect(_cue)
    if act.is_valid():c.pressed.connect(act)
    c.button_down.connect(func():c.self_modulate=color(&"button_down_modulate"))
    c.button_up.connect(func():c.self_modulate=color(&"button_up_modulate"))

# Height selects a coherent inset, radius, label and glyph. Use zeros only
# for controls whose child layout or host window provides that dimension.
const BUTTONS := {
    MINI: [SM, R_CHIP, CAPTION, ICON_SM],
    DENSE: [SM, R_SMALL, CAPTION, ICON_SM],
    COMPACT: [GAP, R_SMALL, CAPTION, ICON_MD],
    TOOL: [MD, R_SMALL, SMALL, ICON_MD],
    ACTION: [LG, R_CONTROL, BODY, ICON],
    LARGE: [LG, R_CONTROL, BODY, ICON],
    HERO: [XL, R_CARD, LEAD, ICON_LG],
}


static func button(p: Node, words: String, act: Callable = Callable(), bg: Variant = FOG,
        fg: Variant = INK, icon: Variant = "", height: Variant = ACTION, padx: Variant = null,
        r: Variant = null, px: Variant = null, themed := true) -> Button:
    var spec: Array = BUTTONS.get(height, BUTTONS[ACTION])
    if padx == null: padx = spec[0]
    if r == null: r = spec[1]
    if px == null: px = spec[2]
    var c := Button.new()
    c.text = words
    min_height(c,height)
    c.size_flags_vertical = MID
    _typeface(c,STRONG)
    type_size(c,px)
    separation(c,SM,&"h_separation")
    icon_width(c,spec[3])
    if words and p is HBoxContainer and BUTTONS.has(height):
        # Let Godot measure translated text before limiting the row allocation.
        # Enabling ellipsis unconditionally would collapse its intrinsic width.
        min_width(c,height)
        bind_appearance(c, ^"custom_maximum_size:x", control_size.bind(LIMIT))

    if icon is Texture2D:c.icon=icon
    elif icon is String and not icon.is_empty():
        glyph_icon(c,icon,fg,false,themed)
    c.expand_icon=words.is_empty()
    if words.is_empty():c.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    style_button(c,bg,fg,r,padx,CLEAR,themed)
    connect_click(c,act)
    attach(p,c)
    if c.custom_maximum_size.x > 0 and c.get_minimum_size().x > c.custom_maximum_size.x:
        c.tooltip_text = words
        c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        min_width(c,LIMIT)
    return c


static func style_button(c: Button, bg: Variant, fg: Variant, radius: Variant, padding: Variant = 0,
        edge: Variant = CLEAR, themed := true) -> void:
    var focus := func(_usage: String) -> Color:
        var custom: Variant = Palette.plugin_state(bg, "focus", "border")
        return custom if custom is Color else _border(&"button_focus")
    c.add_theme_stylebox_override("focus",focus_ring(radius,focus))
    var outline := _border(edge).a > 0.
    for state in ["normal","hover","pressed","disabled","hover_pressed"]:
        var style := _flat_plate(radius,padding,0,RULE if outline else 0,themed)
        if themed: bind_appearance(style,^"bg_color",_button_color.bind(state,bg,fg,true))
        else: style.bg_color=_button_color(state,bg,fg,false)
        if outline:
            if themed: bind_appearance(style,^"border_color",_border.bind(edge))
            else: style.border_color=_border(edge)
        c.add_theme_stylebox_override(state,style)
    for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
        var key := &"font_color" if state == "normal" else StringName("font_" + state + "_color")
        var ink := func(_usage: String) -> Color:
            var custom: Variant = Palette.plugin_state(fg, state, "text")
            return custom if custom is Color else foreground(fg)
        if themed: font_color(c,ink,key)
        else: c.add_theme_color_override(key,ink.call("text"))
    var disabled_ink := func():
        var custom: Variant = Palette.plugin_state(fg, "disabled", "text")
        if custom is Color: return custom
        return foreground(&"button_disabled_text") if background(bg).a >= .3 else Color(foreground(fg),.72)
    if themed: bind_appearance(c,^"theme_override_colors/font_disabled_color",disabled_ink)
    else: c.add_theme_color_override("font_disabled_color",disabled_ink.call())

static func _button_color(state: String, base_bg: Variant, _base_fg: Variant, _themed: bool) -> Color:
    var custom: Variant = Palette.plugin_state(base_bg, state, "surface")
    if custom is Color: return custom
    var bg := background(base_bg)
    var section := Palette.section()
    match state:
        "normal": return bg
        "disabled":
            var fill := background(&"button_disabled_background") if bg.a >= .3 else bg
            return Color(fill,bg.a * Config.number(section,"disabled_opacity",.57,0.,1.))
        "hover":
            if bg.a < .3: return background(&"button_hover_transparent")
            if not Palette.dark and bg.get_luminance() > .76:
                return bg.lerp(background(&"button_hover_accent"),Config.number(section,"bright_hover_blend",.24,0.,1.))
            return bg.lerp(background(&"button_hover_tint"),Config.number(section,"button_hover_blend",.105,0.,1.))
        _:
            if bg.a <= .2: return background(&"button_pressed_transparent")
            return bg.lerp(background(&"button_pressed_tint"),Config.number(section,"button_pressed_blend",.088,0.,1.))

static func round_btn(p: Node, key: String, hint: String, action: Callable = Callable(),
        size: Variant = ACTION, bg: Variant = FOG, fg: Variant = INK, themed := true) -> Button:
    var c := button(p,"",action,bg,fg,key,size,0,R_FRAME,BODY,themed)
    bind_appearance(c, ^"custom_minimum_size:x", control_size.bind(size))
    c.tooltip_text = hint
    c.accessibility_name = hint
    return c


static func badge_button(parent: Node, key: String, hint: String, action: Callable,
        size: Variant, bg: Variant = FOG) -> Button:
    var button := round_btn(parent,"",hint,action,size,bg)
    button.icon = badge_texture("res://badges/%s.svg" % key)
    icon_width(button, ICON_XL if size in [DENSE, COMPACT, TOOL] else ICON_FEATURE)
    return button


# Category changes swap the visible page. A marker and accessible selection
# keep the active destination distinct from both switches and saved choices.
static func category(parent: Node, title: String, symbol: String, action: Callable) -> Button:
    var c := button(parent,title,action,CLEAR,INK,symbol,LARGE,LG,R_SMALL,SMALL)
    c.alignment = HORIZONTAL_ALIGNMENT_LEFT
    interface_text(c)
    separation(c,MD,&"h_separation")
    var marker := panel(c,&"settings.navigation_mark",R_TRACK)
    marker.name = "Selection"
    marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
    marker.grow_vertical = Control.GROW_DIRECTION_BOTH
    min_width(marker,RIM)
    min_height(marker,ICON)
    marker.visible = false
    return c


static func set_category(c: Button, active: bool) -> void:
    if c.get_node("Selection").visible == active: return
    style_button(c,&"settings.navigation" if active else CLEAR,INK,R_SMALL,LG)
    c.accessibility_name = c.text + (", selected" if active else "")
    c.get_node("Selection").visible = active


static func set_choice(c: Button, active: bool, show_check := true) -> void:
    style_button(c,MINT if active else FOG,INK,R_SMALL,SM,PINE if active else CLEAR)
    c.accessibility_name = c.text + (", selected" if active else "")
    if show_check:
        icon_width(c,ICON_SM)
        bind_appearance(c,^"icon",glyph_texture.bind("check",PINE) if active else func(): return null)


# The owner commits a change first, then calls set_toggle with the saved
# value. This also works for asynchronous device settings and managed options.
static func toggle(parent: Node, title: String, on: bool, action: Callable) -> Button:
    var c := button(parent,"",action,CLEAR,INK,"",COMPACT,XS,R_SMALL,SMALL)
    c.set_meta("setting_title",title)
    min_width(c,TOGGLE)
    interface_text(c)
    c.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    c.expand_icon = false
    bind_appearance(c,^"theme_override_constants/icon_max_width",px.bind(ACTION))
    set_toggle(c,on)
    return c


static func _switch_icon(on: bool) -> Texture2D:
    var w := px(ACTION)
    var h := mini(px(ICON),w)
    var half := h * .5
    var track := svg_color(TEAL if on else &"settings.switch_idle")
    var thumb := svg_color(&"settings.switch_thumb")
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s">' % [w,h]
    svg += '<rect width="%s" height="%s" rx="%s" fill="%s"/>' % [w,h,half,track]
    svg += '<circle cx="%s" cy="%s" r="%s" fill="%s"/></svg>' % [w-half if on else half,half,half-px(XXS),thumb]
    var image := Image.new()
    image.load_svg_from_string(svg)
    return ImageTexture.create_from_image(image)


static func set_toggle(c: Button, on: bool) -> void:
    c.text = "On" if on else "Off"
    c.accessibility_name = str(c.get_meta("setting_title")) + " · " + c.text
    bind_appearance(c,^"icon",_switch_icon.bind(on))
    var hover := &"settings.switch_on_hover" if on else &"settings.switch_off_hover"
    c.add_theme_stylebox_override("hover",plate(hover,R_SMALL,XS))


static func dropdown(parent: Node, title: String) -> OptionButton:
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
    style_button(c,FOG,INK,R_SMALL,MD)
    c.add_theme_constant_override("modulate_arrow",1)
    c.get_popup().theme = theme()
    attach(parent,c)
    return c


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
    c.add_theme_stylebox_override("normal",plate(scoped(group,WHITE),R_CONTROL,MD,XS,0,scoped(group,&"input_border"),RULE))
    c.add_theme_stylebox_override("read_only",plate(scoped(group,WHITE),R_CONTROL,MD,XS,0,scoped(group,&"input_border"),RULE))
    font_color(c,scoped(group,SOFT),&"font_uneditable_color")
    c.add_theme_stylebox_override("focus",focus_ring(R_CONTROL,scoped(group,&"button_focus")))
    attach(p,c)
    stretch(c)
    return c

static func text_box(p:Node,hint:String,height:Variant=EDIT_SHORT)->TextEdit:
    var e=TextEdit.new()
    e.placeholder_text=hint
    e.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    bind_appearance(e, ^"custom_minimum_size:y", control_size.bind(height))
    _typeface(e,REGULAR)
    bind_appearance(e, ^"theme_override_font_sizes/font_size", _font_size.bind(BODY))
    _editor_colors(e)
    font_color(e,INK,&"font_readonly_color")
    e.add_theme_stylebox_override("normal",plate(WHITE,R_CONTROL,LG,GAP,0,&"input_border",RULE))
    e.add_theme_stylebox_override("read_only",plate(WHITE,R_CONTROL,LG,GAP,0,&"input_border",RULE))
    e.add_theme_stylebox_override("focus",focus_ring(R_CONTROL))
    attach(p,e)
    stretch(e)
    return e

static func _editor_colors(c: Control, group := "") -> void:
    font_color(c,scoped(group,INK))
    font_color(c,scoped(group,SOFT),&"font_placeholder_color")
    font_color(c,scoped(group,PINE),&"caret_color")
    bind_appearance(c, ^"theme_override_colors/selection_color", tint.bind(scoped(group,&"text_selection")))

static func key(p:Node,words:String,bg:Variant=PAPER,fg:Variant=INK)->PanelContainer:
    var c=sheet(p,bg,R_CHIP,SM,XXS)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.size_flags_vertical=MID
    min_width(c,MINI)
    min_height(c,MINI)
    txt(c,words,CAPTION,fg,HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func badge(p:Node,text:String,bg:Variant=MINT,fg:Variant=PINE,px:Variant=SMALL)->PanelContainer:
    var c=sheet(p,bg,R_CARD,MD,XS)
    c.size_flags_vertical=MID
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    txt(c,text,px,fg,HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func clear(parent:Node):
    for child in parent.get_children():
        parent.remove_child(child)
        child.queue_free()

static func pop(c:Control,shift:=Vector2(0,16),duration:=.21):
    duration=seconds(duration)
    if duration<=0.:return
    var target=c.position
    c.position+=shift
    c.modulate.a=0.
    var tween=c.create_tween().set_parallel(true)
    tween.tween_property(c,"position",target,duration).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
    tween.tween_property(c,"modulate:a",1.,duration*.7)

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

