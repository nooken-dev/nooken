extends RefCounted
## A key from each set is also the audition button. No keyboard input is
## captured on this page. The selected project can send anonymous taps from
## the programmable desk keypad.
const U=preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const IDS=["","felt","maple","porcelain","ink"]
const TITLES=["Off","Felt","Maple","Porcelain","Ink"]
const FINISH = [
    [&"typing_switches.off_side", &"typing_switches.off_body", &"typing_switches.off_top"],
    [&"typing_switches.felt_side", &"typing_switches.felt_body", &"typing_switches.felt_top"],
    [&"typing_switches.maple_side", &"typing_switches.maple_body", &"typing_switches.maple_top"],
    [&"typing_switches.porcelain_side", &"typing_switches.porcelain_body", &"typing_switches.porcelain_top"],
    [&"typing_switches.ink_side", &"typing_switches.ink_body", &"typing_switches.ink_top"],
]
const FEEL=["Silent","Soft","Warm","Crisp","Typewriter"]
var app
var corner:=""
var caps:Array[Keycap]=[]
var hint:Label
var audition:=0

class Keycap extends Button:
    var idx:int
    var active:=false
    var depression:=0.
    var fall:Tween

    func _init(i:int):
        idx=i
        name="Switch"+TITLES[idx]
        U.min_width(self,U.TILE_SM)
        U.min_height(self,U.TILE_LG)
        mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        tooltip_text=L10n.text(TITLES[idx])+"  ·  "+L10n.text(FEEL[idx])
        accessibility_description=L10n.text(FEEL[idx])
        focus_mode=Control.FOCUS_ALL
        for state in ["normal","pressed","hover","hover_pressed","focus","disabled"]:
            add_theme_stylebox_override(state,StyleBoxEmpty.new())
        button_down.connect(knock)
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)

    func _ready() -> void:
        U.watch_draw(self)

    func knock():
        if fall:fall.kill()
        depression=1.
        queue_redraw()
        fall=create_tween()
        fall.tween_method(func(v:float):depression=v;queue_redraw(),1.,0.,.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

    func _draw():
        var field:=Rect2(Vector2.ZERO,size)
        var over:=is_hovered()
        var background := &"typing_switches.tile_selected" if active else (&"typing_switches.tile_hover" if over else &"typing_switches.tile")
        draw_style_box(U.plate(background,U.R_CARD,0,0,0,&"typing_switches.tile_selected_border",U.FOCUS if active else 0,false),field)
        var x:=roundf(size.x*.5)
        var c: Array = FINISH[idx]
        var y:=roundf(12.+depression*7.)
        draw_style_box(U.plate(&"typing_switches.key_shadow",U.R_SMALL,0,0,0,U.CLEAR,0,false),Rect2(x-34,26,68,52))
        draw_style_box(U.plate(c[0],U.R_SMALL,0,0,0,U.CLEAR,0,false),Rect2(x-34,y+3.,68,70.-y))
        draw_style_box(U.plate(c[1],U.R_SMALL,0,0,0,U.CLEAR,0,false),Rect2(x-33,y,66,49))
        draw_style_box(U.plate(c[2],U.R_SMALL,0,0,0,U.CLEAR,0,false),Rect2(x-30,y+2,60,41))
        var legend := U.color(&"typing_switches.key_legend_ink" if idx==4 else &"typing_switches.key_legend")
        if idx>0:
            draw_string(U.font(U.HEAVY),Vector2(x-28,y+32),L10n.text(TITLES[idx]).left(1),HORIZONTAL_ALIGNMENT_CENTER,56,U.px(U.HEADING),legend)
        else:
            draw_line(Vector2(x-9,y+23),Vector2(x+9,y+23),legend,3.,true)
        if active:
            draw_circle(Vector2(size.x-16,17),9,U.color(&"typing_switches.selection_marker"),true,-1.,true)
            draw_polyline(PackedVector2Array([Vector2(size.x-20,17),Vector2(size.x-17,20),Vector2(size.x-12,14)]),U.color(&"typing_switches.selection_check"),2.1,true)
        draw_string(U.font(U.HEAVY),Vector2(0,98),L10n.text(TITLES[idx]),HORIZONTAL_ALIGNMENT_CENTER,size.x,U.px(U.BODY),U.foreground(U.PINE if active else U.INK))
        draw_string(U.font(U.REGULAR),Vector2(0,118),L10n.text(FEEL[idx]),HORIZONTAL_ALIGNMENT_CENTER,size.x,U.px(U.CAPTION),U.foreground(U.SOFT))
        if has_focus(): draw_style_box(U.focus_ring(U.R_CARD),field)

func render(parent:Control,controller,project:String):
    app=controller
    corner=project if app.db.projects.has(project) else app.db.active
    caps.clear()
    var top=U.row(parent)
    U.glyph(top,"volume",U.ICON,U.PINE)
    U.txt(top,L10n.text("Desk keypad sounds"),U.LEAD,U.DARK,U.HEAVY)
    var project_name=U.trim(U.txt(top,app.db.projects[corner].name,U.SMALL,U.PINE,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT))
    project_name.tooltip_text=project_name.text
    U.stretch(project_name)
    var row=Layout.flow(parent,U.SM)
    for i in IDS.size():
        var cap=Keycap.new(i)
        row.add_child(cap)
        U.stretch(cap)
        caps.append(cap)
        cap.pressed.connect(select.bind(i))
    hint=U.wrap(U.txt(parent,"",U.SMALL,U.SOFT,U.REGULAR))
    refresh()

func refresh():
    if not is_instance_valid(hint):return
    var chosen:int=IDS.find(app.sound.switches.get(corner,""))
    for cap in caps:
        cap.active=cap.idx==maxi(chosen,0)
        cap.accessibility_name=L10n.text(TITLES[cap.idx])+(L10n.text(", selected") if cap.active else "")
        cap.queue_redraw()
    if chosen<=0:hint.text=L10n.text("Choose a switch to hear it and use it for this corner’s desk keys.")
    elif not app.sound.typing_enabled(corner):hint.text=L10n.text("Raise Sound effects and Desk keys to hear this corner’s keys.")
    elif app.sound.media_ducked:hint.text=L10n.text("Typing sounds pause during browser or media playback.")
    else:hint.text=L10n.text("Press a desk key to hear the selected switch.")

func select(index:int):
    var config:Dictionary=app.sound.switches.duplicate()
    if index==0:config.erase(corner)
    else:config[corner]=IDS[index]
    if config!=app.sound.switches:
        var settings:Dictionary=app.db.settings.duplicate()
        settings.typing_switches=config
        if not app.db.persist("settings",settings):
            app.toast(app.db.warning,"help")
            return
        app.db.settings.typing_switches=config
        app.sound.switches=config
    refresh()
    audition+=1
    if index==0 or not app.sound.typing_enabled(corner):return
    var session:=audition
    var cap=caps[index]
    for delay in [.0,.122,.151,.22]:
        if delay>0.:
            await app.get_tree().create_timer(delay).timeout
            if session!=audition or not is_instance_valid(cap) or not cap.is_visible_in_tree():return
            cap.knock()
        app.sound.keystroke(corner)

