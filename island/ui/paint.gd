extends RefCounted
const Ink=preload("res://ui/ink.gd")
const Art=preload("res://ui/art.gd")
const Config=preload("res://config/game_config.gd")
const Palette=preload("res://ui/palette.gd")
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
const CLEAR=Color(0,0,0,0)
const NIGHT=Palette.NIGHT
const GHOST=Color("ffffff1a")
const PALETTE = {
    PAPER: "paper", WHITE: "white", INK: "ink", SOFT: "soft", PINE: "pine",
    DARK: "dark", TEAL: "teal", MINT: "mint", SEA: "sea", SUN: "sun",
    GOLD: "gold", GOLD_INK: "gold_ink",
    TANGERINE: "tangerine", CORAL: "coral", FOG: "fog", NIGHT: "night",
    GHOST: "ghost", Color("2447410c"): "scroll_track", Color("5697838a"): "scroll_thumb",
    Color("75888652"): "slider_track", Color("f5be52"): "button_hover_accent",
    Color("18836e55"): "text_selection", Color("d9dfd1"): "input_border",
    Palette.SHORTCUT_HOVER: "shortcut_hover", Color("144744f2"): "world_hint",
    Color("193f3dfb"): "toast_background", Color("fffff7"): "quickbar_border",
}
const H=Control.SIZE_EXPAND_FILL
const MID=Control.SIZE_SHRINK_CENTER
static var _fonts:Dictionary={}
static var audio: WeakRef
static var _dialog_theme: Theme

class AppearanceBinding:
    var target: WeakRef
    var properties: Dictionary[NodePath, Array] = {}

static var _appearance: Dictionary[int, AppearanceBinding] = {}
static var _registrations := 0


static func watch_appearance(owner: Node) -> void:
    Config.watch(owner, ["ui.palette", "ui.sizing"], _refresh_appearance)


static func theme_mode(settings: Dictionary) -> String:
    var mode: Variant = Config.preferred(settings,"preferences.display","app_theme","dark",Palette.MODES)
    return mode if mode in Palette.MODES else "dark"


static func apply_theme(mode: String) -> void:
    if Palette.apply(mode): _refresh_appearance()


static func _refresh_appearance() -> void:
    _prune_appearance()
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


static func _prune_appearance() -> void:
    for id in _appearance.keys():
        if not _appearance[id].target.get_ref():
            _appearance.erase(id)
    _registrations = 0


static func _bind_appearance(object: Object, property: NodePath, resolve: Callable) -> void:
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


static func tint(base: Color) -> Color:
    var name: String = PALETTE.get(base, "")
    if not name.is_empty(): return Config.color("ui.palette", name, base)
    if base.a == 0. or base.a == 1.: return base
    var solid := Color(base, 1.)
    name = PALETTE.get(solid, "")
    if name.is_empty(): return base
    var configured := Config.color("ui.palette", name, solid)
    return Color(configured, configured.a * base.a)

static func background(color: Color) -> Color:
    var configured := tint(color)
    return Palette.surface(color) if Palette.dark and configured == color else configured


static func foreground(color: Color) -> Color:
    var configured := tint(color)
    return Palette.text(color) if Palette.dark and configured == color else configured


static func _border(color: Color) -> Color:
    var configured := tint(color)
    return Palette.border(color) if Palette.dark and configured == color else configured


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


static func font_color(c: Control, color: Color, key := &"font_color") -> void:
    _bind_appearance(c,NodePath("theme_override_colors/"+key),foreground.bind(color))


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
    var t=Theme.new()
    t.default_font=font(750)
    _bind_appearance(t, ^"default_font_size", _font_size.bind(19))
    t.set_stylebox("panel","TooltipPanel",plate(DARK,14,13,8))
    _bind_appearance(t, ^"TooltipLabel/colors/font_color", foreground.bind(WHITE))
    _bind_appearance(t, ^"TooltipLabel/font_sizes/font_size", _font_size.bind(16))
    for type in ["HScrollBar","VScrollBar"]:
        t.set_stylebox("scroll",type,plate(Color("2447410c"),4,3,3))
        for state in ["grabber","grabber_highlight","grabber_pressed"]:
            t.set_stylebox(state,type,plate(Color("5697838a"),5,4,4))
    for type in ["HSlider","VSlider"]:
        t.set_stylebox("slider",type,plate(Color("75888652"),5,4,4))
        t.set_stylebox("grabber_area",type,plate(TEAL,5,4,4))
        t.set_stylebox("grabber_area_highlight",type,plate(PINE,5,4,4))
    return t

# Embedded FileDialog uses Godot's controls in a separate Window theme.
static func dialog_theme() -> Theme:
    if _dialog_theme: return _dialog_theme
    var base := ThemeDB.get_default_theme()
    var t := Theme.new()
    t.merge_with(theme())
    _dialog_theme = t
    var surfaces := {
        "Window":{"embedded_border":PAPER,"embedded_unfocused_border":FOG},
        "AcceptDialog":{"panel":PAPER},
        "LineEdit":{"normal":WHITE,"read_only":FOG},
        "ItemList":{"panel":WHITE,"hovered":FOG,"selected":MINT,"selected_focus":MINT,
            "hovered_selected":SEA,"hovered_selected_focus":SEA},
        "PopupMenu":{"panel":PAPER,"hover":MINT},
        "Button":{"normal":FOG,"hover":MINT,"pressed":SEA,"disabled":FOG},
        "OptionButton":{"normal":FOG,"hover":MINT,"pressed":SEA,"disabled":FOG},
    }
    for type in surfaces:
        for state in surfaces[type]:
            var style := base.get_stylebox(state,type).duplicate() as StyleBoxFlat
            var color: Color = surfaces[type][state]
            _bind_appearance(style,^"bg_color",background.bind(color))
            t.set_stylebox(state,type,style)
    for type in ["Button","OptionButton","LineEdit","ItemList","PopupMenu","Label"]:
        for key in base.get_color_list(type):
            if key.begins_with("font_") and not key.ends_with("outline_color") and not key.ends_with("shadow_color"):
                var color := SOFT if "disabled" in key or "placeholder" in key else INK
                _bind_appearance(t,NodePath("%s/colors/%s" % [type,key]),foreground.bind(color))
    for state in ["normal","hover","focus","pressed"]:
        _bind_appearance(t,NodePath("Button/colors/icon_%s_color" % state),foreground.bind(PINE))
    for key in ["folder_icon_color","file_icon_color"]:
        _bind_appearance(t,NodePath("FileDialog/colors/"+key),foreground.bind(PINE))
    _bind_appearance(t,^"FileDialog/colors/file_disabled_color",foreground.bind(SOFT))
    _bind_appearance(t,^"Window/colors/title_color",foreground.bind(INK))
    _bind_appearance(t,^"LineEdit/colors/caret_color",foreground.bind(PINE))
    return t

# Keep the old depth slot for positional callers that specify a border after it.
static func plate(color:Color,r:int=22,x:float=0.,y:float=0.,_depth:int=0,edge:=CLEAR,width:int=0,themed:=true)->StyleBoxFlat:
    var style := _flat_plate(r,x,y)
    if themed: _bind_appearance(style,^"bg_color",background.bind(color))
    else: style.bg_color=color
    if width:
        if themed: _bind_appearance(style,^"border_color",_border.bind(edge))
        else: style.border_color=edge
        style.set_border_width_all(width)
    return style

static func shortcut_hover(color: Color, radius: int) -> StyleBoxFlat:
    var style := _flat_plate(radius,0.,0.)
    _bind_appearance(style,^"bg_color",_shortcut_hover_color.bind(color))
    _bind_appearance(style,^"border_color", func(): return _border(PINE if Palette.dark else WHITE))
    style.set_border_width_all(2)
    return style

static func _shortcut_hover_color(color: Color) -> Color:
    if color == PAPER: return background(Palette.SHORTCUT_HOVER)
    var fill := background(color)
    return Palette.dark_hover(fill) if Palette.dark else fill.lightened(.082)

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

static func sheet(p:Node,color:Color=PAPER,r:int=28,x:int=20,y:int=18,_depth:=0,themed:=true)->PanelContainer:
    var c=PanelContainer.new()
    c.add_theme_stylebox_override("panel",plate(color,r,x,y,0,CLEAR,0,themed))
    attach(p,c)
    return c

static func panel(p:Node,color:Color=PAPER,r:int=28,_depth:int=0,themed:=true) -> Panel:
    var c=Panel.new()
    c.add_theme_stylebox_override("panel",plate(color,r,0,0,0,CLEAR,0,themed))
    attach(p,c)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return c

static func pad(p:Node,x:=20,y:=18)->MarginContainer:
    var c=MarginContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    for side in ["left","right"]:
        _bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(x))
    for side in ["top","bottom"]:
        _bind_appearance(c, NodePath("theme_override_constants/margin_" + side), _separation.bind(y))
    attach(p,c)
    return c

static func row(p:Node,gap:=12,align:=BoxContainer.ALIGNMENT_BEGIN)->HBoxContainer:
    var c=HBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c
static func col(p:Node,gap:=10,align:=BoxContainer.ALIGNMENT_BEGIN)->VBoxContainer:
    var c=VBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _bind_appearance(c, ^"theme_override_constants/separation", _separation.bind(gap))
    c.alignment=align
    attach(p,c)
    return c
static func grid(p:Node,columns:int,gap:=10)->GridContainer:
    var c=GridContainer.new()
    c.columns=columns
    _bind_appearance(c, ^"theme_override_constants/h_separation", _separation.bind(gap))
    _bind_appearance(c, ^"theme_override_constants/v_separation", _separation.bind(gap))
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

static func txt(p:Node,words:String,px:int=19,color:Color=INK,weight:=800,align:=HORIZONTAL_ALIGNMENT_LEFT)->Label:
    var c=Label.new()
    c.text=words
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.add_theme_font_override("font",font(weight))
    _bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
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
    _bind_appearance(c, ^"theme_override_colors/font_outline_color", tint.bind(Color(NIGHT,.82)))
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

static func glyph(p:Node,key:String,size:=25.,colr:Color=INK,filled:=false)->TextureRect:
    var c := texture(p,null,0.)
    glyph_icon(c,key,colr,filled)
    _bind_appearance(c, ^"custom_minimum_size", _glyph_extent.bind(size))
    return c

static func glyph_icon(c: Control, key: String, color: Color, filled := false, themed := true) -> void:
    var property := ^"texture" if c is TextureRect else ^"icon"
    if themed: _bind_appearance(c,property,glyph_texture.bind(key,color,filled))
    else: c.set_indexed(property,Ink.line(key,color,filled))

static func glyph_texture(key: String, color: Color, filled := false) -> Texture2D:
    return Ink.line(key,foreground(color),filled)

static func _cue():
    if audio and audio.get_ref():audio.get_ref().cue("click")

static func connect_click(c:BaseButton,act:Callable):
    c.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    c.focus_mode=Control.FOCUS_CLICK
    c.pressed.connect(_cue)
    if act.is_valid():c.pressed.connect(act)
    c.button_down.connect(func():c.self_modulate=Color(.91,.948,.925))
    c.button_up.connect(func():c.self_modulate=Color.WHITE)

static func button(p:Node,words:String,act:Callable=Callable(),bg:Color=FOG,fg:Color=INK,icon:Variant="",height:int=46,padx:int=17,r:int=17,px:int=18,themed:=true)->Button:
    var c=Button.new()
    c.text=words
    _bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(height))
    c.size_flags_vertical=MID
    c.add_theme_font_override("font",font(840))
    _bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(px))
    _bind_appearance(c, ^"theme_override_constants/h_separation", _separation.bind(9))
    _bind_appearance(c, ^"theme_override_constants/icon_max_width", _icon_width.bind(maxi(0,mini(26,height-12))))
    if icon is Texture2D:c.icon=icon
    elif icon is String and not icon.is_empty():
        glyph_icon(c,icon,fg,false,themed)
    c.expand_icon=words.is_empty()
    if words.is_empty():c.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    style_button(c,bg,fg,r,padx,CLEAR,themed)
    c.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    connect_click(c,act)
    attach(p,c)
    return c

static func style_button(c: Button, bg: Color, fg: Color, radius: int, padding := 0, edge := CLEAR, themed := true) -> void:
    for state in ["normal","hover","pressed","disabled","hover_pressed"]:
        var style := _flat_plate(radius,padding,0.)
        if themed: _bind_appearance(style,^"bg_color",_button_color.bind(state,bg,fg,true))
        else: style.bg_color=_button_color(state,bg,fg,false)
        if edge.a > 0.:
            style.set_border_width_all(1)
            if themed: _bind_appearance(style,^"border_color",_border.bind(edge))
            else: style.border_color=edge
        c.add_theme_stylebox_override(state,style)
    for key in [&"font_color",&"font_hover_color",&"font_pressed_color",&"font_hover_pressed_color",&"font_focus_color"]:
        if themed: font_color(c,fg,key)
        else: c.add_theme_color_override(key,fg)
    if themed: font_color(c,Color(fg,.45),&"font_disabled_color")
    else: c.add_theme_color_override("font_disabled_color",Color(fg,.45))

static func _button_color(state: String, base_bg: Color, base_fg: Color, themed: bool) -> Color:
    var bg := background(base_bg) if themed else base_bg
    var fg := foreground(base_fg) if themed else base_fg
    match state:
        "normal": return bg
        "disabled": return Color(bg,bg.a*.57)
        "hover":
            var dark := themed and Palette.dark
            if bg.a < .3: return Color(fg,.18 if dark else .115)
            if dark: return Palette.dark_hover(bg)
            if bg.get_luminance() > .76:
                var accent := tint(Color("f5be52")) if themed else Color("f5be52")
                return bg.lerp(accent,.24)
            return bg.lightened(.105)
        _: return bg.darkened(.088) if bg.a > .2 else Color(fg,.175)

static func round_btn(p:Node,key:String,hint:String,action:Callable=Callable(),size:=44,bg:Color=FOG,fg:Color=INK,themed:=true)->Button:
    var c=button(p,"",action,bg,fg,key,size,0,size/2,18,themed)
    _bind_appearance(c, ^"custom_minimum_size:x", control_size.bind(size))
    _bind_appearance(c, ^"theme_override_constants/icon_max_width", _icon_width.bind(roundi(.517*size)))
    c.tooltip_text=hint
    return c

static func input(p:Node,hint:String,initial:="",height:=48)->LineEdit:
    var c:=LineEdit.new()
    c.placeholder_text=hint
    c.text=initial
    _bind_appearance(c, ^"custom_minimum_size:y", control_size.bind(height))
    c.size_flags_vertical=MID
    c.clear_button_enabled=true
    _bind_appearance(c, ^"theme_override_font_sizes/font_size", _font_size.bind(19))
    c.add_theme_font_override("font",font(680))
    _editor_colors(c)
    font_color(c,SOFT,&"clear_button_color")
    c.add_theme_stylebox_override("normal",plate(WHITE,16,14,5,0,Color("d9dfd1"),1))
    c.add_theme_stylebox_override("read_only",plate(WHITE,16,14,5,0,Color("d9dfd1"),1))
    font_color(c,SOFT,&"font_uneditable_color")
    c.add_theme_stylebox_override("focus",plate(CLEAR,16,14,5,0,TEAL,2))
    attach(p,c)
    stretch(c)
    return c

static func text_box(p:Node,hint:String,height:=116.)->TextEdit:
    var e=TextEdit.new()
    e.placeholder_text=hint
    e.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    _bind_appearance(e, ^"custom_minimum_size:y", control_size.bind(height))
    e.add_theme_font_override("font",font(660))
    _bind_appearance(e, ^"theme_override_font_sizes/font_size", _font_size.bind(19))
    _editor_colors(e)
    font_color(e,INK,&"font_readonly_color")
    e.add_theme_stylebox_override("normal",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("read_only",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("focus",plate(CLEAR,18,15,11,0,TEAL,2))
    attach(p,e)
    stretch(e)
    return e

static func _editor_colors(c: Control) -> void:
    font_color(c, INK)
    font_color(c,Color(SOFT,.76),&"font_placeholder_color")
    font_color(c,PINE,&"caret_color")
    _bind_appearance(c, ^"theme_override_colors/selection_color", tint.bind(Color("18836e55")))

static func key(p:Node,words:String,bg:=PAPER,fg:=INK)->PanelContainer:
    var c=sheet(p,bg,9,8,2)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.size_flags_vertical=MID
    c.custom_minimum_size=Vector2(27,25)
    txt(c,words,15,fg,950,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func badge(p:Node,text:String,bg:=MINT,fg:=PINE,px:=16)->PanelContainer:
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

