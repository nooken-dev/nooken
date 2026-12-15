extends RefCounted
const Ink=preload("res://ui/ink.gd")
const Art=preload("res://ui/art.gd")
const BASE_FONT=preload("res://art/fonts/Nunito.ttf")
const PAPER=Color("fff9e9")
const WHITE=Color("fffffa")
const INK=Color("2c4545")
const SOFT=Color("637875")
const PINE=Color("166e66")
const DARK=Color("154b4a")
const TEAL=Color("12a58d")
const MINT=Color("d8f1dd")
const SEA=Color("cdece9")
const SUN=Color("ffd46d")
const TANGERINE=Color("ff8650")
const CORAL=Color("ee6457")
const FOG=Color("efeada")
const SHADE=Color("152d3544")
const CLEAR=Color(0,0,0,0)
const NIGHT=Color("1c363b")
const GHOST=Color("ffffff1a")
const H=Control.SIZE_EXPAND_FILL
const MID=Control.SIZE_SHRINK_CENTER
static var _fonts:Dictionary={}
static var audio: WeakRef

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
    t.default_font_size=19
    t.set_stylebox("panel","TooltipPanel",plate(DARK,14,13,8,4))
    t.set_color("font_color","TooltipLabel",WHITE)
    t.set_font_size("font_size","TooltipLabel",16)
    for type in ["HScrollBar","VScrollBar"]:
        t.set_stylebox("scroll",type,plate(Color("2447410c"),4,3,3))
        for state in ["grabber","grabber_highlight","grabber_pressed"]:
            t.set_stylebox(state,type,plate(Color("5697838a"),5,4,4))
    for type in ["HSlider","VSlider"]:
        t.set_stylebox("slider",type,plate(Color("75888652"),5,4,4))
        t.set_stylebox("grabber_area",type,plate(TEAL,5,4,4))
        t.set_stylebox("grabber_area_highlight",type,plate(PINE,5,4,4))
    return t

static func plate(color:Color,r:int=22,x:float=0.,y:float=0.,depth:int=0,edge:=CLEAR,width:int=0)->StyleBoxFlat:
    var s=StyleBoxFlat.new()
    s.bg_color=color
    s.set_corner_radius_all(r)
    s.corner_detail=12
    s.content_margin_left=x
    s.content_margin_right=x
    s.content_margin_top=y
    s.content_margin_bottom=y
    if depth:
        s.shadow_color=SHADE
        s.shadow_size=depth
        s.shadow_offset=Vector2(0.,depth*.63)
    if width:
        s.border_color=edge
        s.set_border_width_all(width)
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

static func sheet(p:Node,color:Color=PAPER,r:int=28,x:int=20,y:int=18,depth:=6)->PanelContainer:
    var c=PanelContainer.new()
    c.add_theme_stylebox_override("panel",plate(color,r,x,y,depth))
    attach(p,c)
    return c

static func panel(p:Node,color:Color=PAPER,r:int=28,depth:int=0) -> Panel:
    var c=Panel.new()
    c.add_theme_stylebox_override("panel",plate(color,r,0,0,depth))
    attach(p,c)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    return c

static func pad(p:Node,x:=20,y:=18)->MarginContainer:
    var c=MarginContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    for side in ["left","right"]:c.add_theme_constant_override("margin_"+side,x)
    for side in ["top","bottom"]:c.add_theme_constant_override("margin_"+side,y)
    attach(p,c)
    return c

static func row(p:Node,gap:=12,align:=BoxContainer.ALIGNMENT_BEGIN)->HBoxContainer:
    var c=HBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.add_theme_constant_override("separation",gap)
    c.alignment=align
    attach(p,c)
    return c
static func col(p:Node,gap:=10,align:=BoxContainer.ALIGNMENT_BEGIN)->VBoxContainer:
    var c=VBoxContainer.new()
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.add_theme_constant_override("separation",gap)
    c.alignment=align
    attach(p,c)
    return c
static func grid(p:Node,columns:int,gap:=10)->GridContainer:
    var c=GridContainer.new()
    c.columns=columns
    c.add_theme_constant_override("h_separation",gap)
    c.add_theme_constant_override("v_separation",gap)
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
    c.add_theme_font_size_override("font_size",px)
    c.add_theme_color_override("font_color",color)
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

static func shadow(c:Label,size:int=2):
    c.add_theme_color_override("font_shadow_color",Color("1424236c"))
    c.add_theme_constant_override("shadow_offset_x",0)
    c.add_theme_constant_override("shadow_offset_y",size)
    c.add_theme_constant_override("shadow_outline_size",size+1)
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
    return texture(p,Ink.line(key,colr,filled),size)

static func _cue():
    if audio and audio.get_ref():audio.get_ref().cue("click")

static func connect_click(c:BaseButton,act:Callable):
    c.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    c.focus_mode=Control.FOCUS_CLICK
    c.pressed.connect(_cue)
    if act.is_valid():c.pressed.connect(act)
    c.button_down.connect(func():c.self_modulate=Color(.91,.948,.925))
    c.button_up.connect(func():c.self_modulate=Color.WHITE)

static func button(p:Node,words:String,act:Callable=Callable(),bg:Color=FOG,fg:Color=INK,icon:Variant="",height:int=46,padx:int=17,r:int=17,px:int=18)->Button:
    var c=Button.new()
    c.text=words
    c.custom_minimum_size.y=height
    c.size_flags_vertical=MID
    c.add_theme_font_override("font",font(840))
    c.add_theme_font_size_override("font_size",px)
    c.add_theme_constant_override("h_separation",9)
    c.add_theme_constant_override("icon_max_width",mini(26,height-12))
    if icon is Texture2D:c.icon=icon
    elif icon is String and not icon.is_empty():c.icon=Ink.line(icon,fg)
    c.expand_icon=words.is_empty()
    if words.is_empty():c.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var bright:=bg.get_luminance()>.76
    var hover:=bg.lerp(Color("f5be52"),.24) if bright else bg.lightened(.105)
    if bg.a<.3:hover=Color(fg,.115)
    var down:=bg.darkened(.088) if bg.a>.2 else Color(fg,.175)
    for state in ["normal","hover","pressed","disabled","hover_pressed"]:
        var tint:Color=hover if state=="hover" else (bg if state=="normal" else (Color(bg,bg.a*.57) if state=="disabled" else down))
        c.add_theme_stylebox_override(state,plate(tint,r,padx,0))
    for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:c.add_theme_color_override(key,fg)
    c.add_theme_color_override("font_disabled_color",Color(fg,.45))
    c.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    connect_click(c,act)
    attach(p,c)
    return c

static func round_btn(p:Node,key:String,hint:String,action:Callable=Callable(),size:=44,bg:Color=FOG,fg:Color=INK)->Button:
    var c=button(p,"",action,bg,fg,key,size,0,size/2)
    c.custom_minimum_size.x=size
    c.add_theme_constant_override("icon_max_width",roundi(.517*size))
    c.tooltip_text=hint
    return c

static func input(p:Node,hint:String,initial:="",height:=48)->LineEdit:
    var c:=LineEdit.new()
    c.placeholder_text=hint
    c.text=initial
    c.custom_minimum_size.y=height
    c.size_flags_vertical=MID
    c.clear_button_enabled=true
    c.add_theme_font_size_override("font_size",19)
    c.add_theme_font_override("font",font(680))
    c.add_theme_color_override("font_color",INK)
    c.add_theme_color_override("font_placeholder_color",Color(SOFT,.76))
    c.add_theme_color_override("caret_color",PINE)
    c.add_theme_color_override("selection_color",Color("18836e55"))
    c.add_theme_color_override("clear_button_color",SOFT)
    c.add_theme_stylebox_override("normal",plate(WHITE,16,14,5,0,Color("d9dfd1"),1))
    c.add_theme_stylebox_override("read_only",plate(WHITE,16,14,5,0,Color("d9dfd1"),1))
    c.add_theme_color_override("font_uneditable_color",SOFT)
    c.add_theme_stylebox_override("focus",plate(CLEAR,16,14,5,0,TEAL,2))
    attach(p,c)
    stretch(c)
    return c

static func text_box(p:Node,hint:String,height:=116.)->TextEdit:
    var e=TextEdit.new()
    e.placeholder_text=hint
    e.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    e.custom_minimum_size.y=height
    e.add_theme_font_override("font",font(660))
    e.add_theme_font_size_override("font_size",19)
    e.add_theme_color_override("font_color",INK)
    e.add_theme_color_override("font_readonly_color",INK)
    e.add_theme_color_override("caret_color",PINE)
    e.add_theme_color_override("font_placeholder_color",Color(SOFT,.76))
    e.add_theme_color_override("selection_color",Color("18836e55"))
    e.add_theme_stylebox_override("normal",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("read_only",plate(WHITE,18,15,11,0,FOG,1))
    e.add_theme_stylebox_override("focus",plate(CLEAR,18,15,11,0,TEAL,2))
    attach(p,e)
    stretch(e)
    return e

static func key(p:Node,words:String,bg:=PAPER,fg:=INK)->PanelContainer:
    var c=sheet(p,bg,9,8,2,2)
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    c.size_flags_vertical=MID
    c.custom_minimum_size=Vector2(27,25)
    txt(c,words,15,fg,950,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func badge(p:Node,text:String,bg:=MINT,fg:=PINE,px:=16)->PanelContainer:
    var c=sheet(p,bg,20,12,4,0)
    c.size_flags_vertical=MID
    c.mouse_filter=Control.MOUSE_FILTER_IGNORE
    txt(c,text,px,fg,870,HORIZONTAL_ALIGNMENT_CENTER)
    return c

static func clear(parent:Node):
    for child in parent.get_children():
        parent.remove_child(child)
        child.queue_free()

static func pop(c:Control,shift:=Vector2(0,16),duration:=.21):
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

