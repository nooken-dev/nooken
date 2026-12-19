extends RefCounted
const Ink=preload("res://ui/ink.gd")
const Art=preload("res://ui/art.gd")
const Badges=preload("res://ui/badge_paint.gd")
const Config=preload("res://config/game_config.gd")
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


static func _font_size(px: int) -> int:
    return maxi(1, roundi(px * Config.number("ui.sizing", "font_scale", 1., .75, 1.3)))


static func _icon_size(px: float) -> float:
    return px * Config.number("ui.sizing", "icon_scale", 1., .6, 1.3)


static func _icon_width(px: int) -> int:
    return roundi(_icon_size(px))


static func _glyph_extent(px: float) -> Vector2:
    return Vector2.ONE * _icon_size(px)


static func control_size(px: float) -> float:
    return px * Config.number("ui.sizing", "control_scale", 1., .8, 1.25)


static func _spacing(px: float) -> float:
    return px * Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35)


static func _separation(px: int) -> int:
    return roundi(_spacing(px))


static func font_color(c: Control, color: Variant, key := &"font_color") -> void:
    bind_appearance(c,NodePath("theme_override_colors/"+key),foreground.bind(color))


static func seconds(base: float) -> float:
    return base * Config.number("ui.motion", "duration_scale", 1., 0., 4.)


static func font(weight:int=800)->Font:
    if not _fonts.has(weight):
        var v=FontVariation.new()
        v.base_font=BASE_FONT
        v.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
        var local=SystemFont.new()
        local.font_names=PackedStringArray(["Microsoft YaHei UI","Segoe UI","Yu Gothic UI"])
        v.fallbacks=[local]
        _fonts[weight]=v
    return _fonts[weight]

static func theme() -> Theme:
    if _theme: return _theme
    var t=Theme.new()
    _theme=t
    Widgets.install(t,bind_appearance)
    t.default_font=font(750)
    bind_appearance(t, ^"default_font_size", _font_size.bind(19))
    t.set_stylebox("panel","TooltipPanel",plate(DARK,14,13,8))
    bind_appearance(t, ^"TooltipLabel/colors/font_color", foreground.bind(WHITE))
    bind_appearance(t, ^"TooltipLabel/font_sizes/font_size", _font_size.bind(16))
    for type in ["HScrollBar","VScrollBar"]:
        t.set_stylebox("scroll",type,plate(&"scroll_track",4,3,3))
        for state in ["grabber","grabber_highlight","grabber_pressed"]:
            t.set_stylebox(state,type,plate(&"scroll_thumb",5,4,4))
    for type in ["HSlider","VSlider"]:
        t.set_stylebox("slider",type,plate(&"slider_track",5,4,4))
        t.set_stylebox("grabber_area",type,plate(TEAL,5,4,4))
        t.set_stylebox("grabber_area_highlight",type,plate(PINE,5,4,4))
    return t

# Keep the old depth slot for positional callers that specify a border after it.
static func plate(color:Variant,r:int=22,x:float=0.,y:float=0.,_depth:int=0,edge:Variant=CLEAR,width:int=0,themed:=true)->StyleBoxFlat:
    var style := _flat_plate(r,x,y)
    if themed: bind_color(style,^"bg_color",color)
    else: style.bg_color=background(color)
    if width:
        if themed: bind_appearance(style,^"border_color",_border.bind(edge))
        else: style.border_color=_border(edge)
        style.set_border_width_all(width)
    return style

static func focus_ring(radius: int, paint: Variant = &"button_focus", width := 2) -> StyleBoxFlat:
    var style := plate(CLEAR,radius,0,0,0,paint,width)
    style.draw_center = false
    style.set_expand_margin_all(2.)
    return style

static func shortcut_hover(color: Variant, radius: int) -> StyleBoxFlat:
    var style := _flat_plate(radius,0.,0.)
    bind_appearance(style,^"bg_color",_shortcut_hover_color.bind(color))
    bind_appearance(style,^"border_color", func(): return _border(PINE if Palette.dark else WHITE))
    style.set_border_width_all(2)
    return style

static func _shortcut_hover_color(paint: Variant) -> Color:
    if paint == PAPER: return background(Palette.SHORTCUT_HOVER)
    return background(paint).lerp(background(&"shortcut_hover_tint"),
        Config.number(Palette.section(),"shortcut_hover_blend",.12,0.,1.))

static func _flat_plate(radius: int, x: float, y: float) -> StyleBoxFlat:
    var s=StyleBoxFlat.new()
    s.set_corner_radius_all(roundi(radius * Config.number("ui.sizing", "corner_scale", 1., 0., 1.5)))
    s.corner_detail=12
    s.content_margin_left=_spacing(x)
    s.content_margin_right=_spacing(x)
    s.content_margin_top=_spacing(y)
    s.content_margin_bottom=_spacing(y)
    s.anti_aliasing=true
    return s

static func attach(p:Node,c:Control)->Control:
    if p:p.add_child(c)
    return c

static func fill(c:Control,margin:float=0.)->Control:
    c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    c.offset_left=margin;c.offset_top=margin
    c.offset_right=-margin;c.offset_bottom=-margin
    return c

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

static func sheet(p:Node,color:Variant=PAPER,r:int=28,x:int=20,y:int=18,_depth:=0,themed:=true)->PanelContainer:
    var c=PanelContainer.new()
    c.add_theme_stylebox_override("panel",plate(color,r,x,y,0,CLEAR,0,themed))
    attach(p,c)
    return c

static func panel(p:Node,color:Variant=PAPER,r:int=28,_depth:int=0,themed:=true) -> Panel:
    var c=Panel.new()
    c.add_theme_stylebox_override("panel",plate(color,r,0,0,0,CLEAR,0,themed))
    attach(p,c)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return c

static func pad(p:Node,x:=20,y:=18)->MarginContainer:
    var c=MarginContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    for side in ["left","right"]:
        bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(x))
    for side in ["top","bottom"]:
        bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(y))
    attach(p,c)
    return c

static func row(p:Node,gap:=12,align:=BoxContainer.ALIGNMENT_BEGIN)->HBoxContainer:
    var c=HBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c
static func col(p:Node,gap:=10,align:=BoxContainer.ALIGNMENT_BEGIN)->VBoxContainer:
    var c=VBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c
static func grid(p:Node,columns:int,gap:=10)->GridContainer:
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

static func gap(p:Node,w:=0.,h:=0.)->Control:
    var c=Control.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.custom_minimum_size=Vector2(w,h)
    if w==0 and h==0:stretch(c,true)
    return attach(p,c)

static func scroll(p:Node,height:=0.,horizontal:=false)->ScrollContainer:
    var s=ScrollContainer.new()
    s.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
    s.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED if horizontal else ScrollContainer.SCROLL_MODE_AUTO
    s.custom_minimum_size.y=height
    s.follow_focus=true
    attach(p,s)
    stretch(s,true)
    return s

static func txt(p:Node,words:String,px:int=19,color:Variant=INK,weight:=800,align:=HORIZONTAL_ALIGNMENT_LEFT)->Label:
    var c=Label.new()
    c.text=words
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.add_theme_font_override("font",font(weight))
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
    font_color(c, color)
    c.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    c.horizontal_alignment=align
    attach(p,c)
    return c

static func wrap(c:Label)->Label:
    c.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    c.add_theme_constant_override("line_spacing",1)
    stretch(c)
    return c

static func trim(c:Label,width:=0.)->Label:
    c.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    c.clip_text=true
    c.custom_minimum_size.x=width
    stretch(c)
    return c

# A centered stroke keeps white lettering readable over bright scenery.
static func over_world(c:Label,size:int=2)->Label:
    bind_appearance(c, ^"theme_override_colors/font_outline_color", tint.bind(alpha(NIGHT,.82)))
    c.add_theme_constant_override("outline_size",size)
    return c

static func texture(p:Node,t:Texture2D,size:=32.,size_y:float=-1.)->TextureRect:
    var c=TextureRect.new()
    c.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    c.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    c.custom_minimum_size=Vector2(size,size if size_y<0 else size_y)
    c.size_flags_vertical=MID
    c.texture=t
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    attach(p,c)
    return c

static func glyph(p:Node,key:String,size:=25.,colr:Variant=INK,filled:=false)->TextureRect:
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
    c.focus_mode=Control.FOCUS_CLICK
    c.pressed.connect(_cue)
    if act.is_valid():c.pressed.connect(act)
    c.button_down.connect(func():c.self_modulate=color(&"button_down_modulate"))
    c.button_up.connect(func():c.self_modulate=color(&"button_up_modulate"))

static func button(p:Node,words:String,act:Callable=Callable(),bg:Variant=FOG,fg:Variant=INK,icon:Variant="",height:int=46,padx:int=17,r:int=17,px:int=18,themed:=true)->Button:
    var c=Button.new()
    c.text=words
    bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(height))
    c.size_flags_vertical=MID
    c.add_theme_font_override("font",font(840))
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
    bind_appearance(c, ^"theme_override_constants/h_separation", _separation.bind(9))
    bind_appearance(c, ^"theme_override_constants/icon_max_width", _icon_width.bind(maxi(0,mini(26,height-12))))
    if icon is Texture2D:c.icon=icon
    elif icon is String and not icon.is_empty():
        glyph_icon(c,icon,fg,false,themed)
    c.expand_icon=words.is_empty()
    if words.is_empty():c.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    style_button(c,bg,fg,r,padx,CLEAR,themed)
    var focus := func(_usage: String) -> Color:
        var custom: Variant = Palette.plugin_state(bg, "focus", "border")
        return custom if custom is Color else _border(&"button_focus")
    c.add_theme_stylebox_override("focus",focus_ring(r,focus))
    connect_click(c,act)
    attach(p,c)
    return c

static func style_button(c: Button, bg: Variant, fg: Variant, radius: int, padding := 0, edge: Variant = CLEAR, themed := true) -> void:
    for state in ["normal","hover","pressed","disabled","hover_pressed"]:
        var style := _flat_plate(radius,padding,0.)
        if themed: bind_appearance(style,^"bg_color",_button_color.bind(state,bg,fg,true))
        else: style.bg_color=_button_color(state,bg,fg,false)
        if _border(edge).a > 0.:
            style.set_border_width_all(1)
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

static func round_btn(p:Node,key:String,hint:String,action:Callable=Callable(),size:=44,bg:Variant=FOG,fg:Variant=INK,themed:=true)->Button:
    var c=button(p,"",action,bg,fg,key,size,0,size/2,18,themed)
    bind_appearance(c, ^"custom_minimum_size:x", control_size.bind(size))
    bind_appearance(c, ^"theme_override_constants/icon_max_width", _icon_width.bind(roundi(.517*size)))
    c.tooltip_text=hint
    return c

static func badge_button(parent:Node,key:String,hint:String,action:Callable,size:int,bg:Variant=FOG)->Button:
    var button := round_btn(parent,"",hint,action,size,bg)
    button.icon = badge_texture("res://badges/%s.svg" % key)
    button.accessibility_name = hint
    bind_appearance(button,^"theme_override_constants/icon_max_width",_icon_width.bind(roundi(size * .82)))
    return button

static func input(p:Node,hint:String,initial:="",height:=48,group:="")->LineEdit:
    var c:=LineEdit.new()
    c.placeholder_text=hint
    c.text=initial
    bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(height))
    c.size_flags_vertical=MID
    c.clear_button_enabled=true
    bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(19))
    c.add_theme_font_override("font",font(680))
    _editor_colors(c,group)
    font_color(c,scoped(group,SOFT),&"clear_button_color")
    c.add_theme_stylebox_override("normal",plate(scoped(group,WHITE),16,14,5,0,scoped(group,&"input_border"),1))
    c.add_theme_stylebox_override("read_only",plate(scoped(group,WHITE),16,14,5,0,scoped(group,&"input_border"),1))
    font_color(c,scoped(group,SOFT),&"font_uneditable_color")
    c.add_theme_stylebox_override("focus",plate(CLEAR,16,14,5,0,scoped(group,TEAL),2))
    attach(p,c)
    stretch(c)
    return c

static func text_box(p:Node,hint:String,height:=116.)->TextEdit:
    var e=TextEdit.new()
    e.placeholder_text=hint
    e.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    bind_appearance(e, ^"custom_minimum_size:y", control_size.bind(height))
    e.add_theme_font_override("font",font(660))
    bind_appearance(e, ^"theme_override_font_sizes/font_size", _font_size.bind(19))
    _editor_colors(e)
    font_color(e,INK,&"font_readonly_color")
    e.add_theme_stylebox_override("normal",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("read_only",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("focus",plate(CLEAR,18,15,11,0,TEAL,2))
    attach(p,e)
    stretch(e)
    return e

static func _editor_colors(c: Control, group := "") -> void:
    font_color(c,scoped(group,INK))
    font_color(c,scoped(group,SOFT),&"font_placeholder_color")
    font_color(c,scoped(group,PINE),&"caret_color")
    bind_appearance(c, ^"theme_override_colors/selection_color", tint.bind(scoped(group,&"text_selection")))

static func key(p:Node,words:String,bg:Variant=PAPER,fg:Variant=INK)->PanelContainer:
    var c=sheet(p,bg,9,8,2)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.size_flags_vertical=MID
    c.custom_minimum_size=Vector2(27,25)
    txt(c,words,15,fg,950,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func badge(p:Node,text:String,bg:Variant=MINT,fg:Variant=PINE,px:=16)->PanelContainer:
    var c=sheet(p,bg,20,12,4)
    c.size_flags_vertical=MID
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    txt(c,text,px,fg,870,HORIZONTAL_ALIGNMENT_CENTER)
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

