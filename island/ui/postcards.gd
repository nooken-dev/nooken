extends Node
## A project postcard is a normal island photograph. The link is held only
## on the island object, so a PNG export never carries a live project path.
const U = preload("res://ui/paint.gd")
const Props = preload("res://world/props.gd")
const Print = preload("res://postcards/print.gd")
const SIZE = Vector2i(1500, 1000)
const INKS = [&"postcards.inks", &"postcards.inks_2", &"postcards.inks_3"]
const STOCK = [&"postcards.stock", &"postcards.stock_2", &"postcards.stock_3"]
const NAMES = ["Sea glass", "Sunset", "Indigo"]
const MONTHS = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]

var app
var db
var ui
var saving := false
var latest := ""
var stamp: Print
var surface: SubViewport
var source: Texture2D
var preview: TextureRect
var caption: LineEdit
var show_name: Button
var finish_buttons: Array[Button] = []
var save_btn: Button
var _drag := false
var _start := Vector2.ZERO
var _origin := Vector2.ZERO
var _current: Dictionary = {}
var _pending: Dictionary = {}
var _shown: Dictionary = {}
var _album: Array[Dictionary] = []
var _at := 0


func setup(game) -> void:
    app=game
    db=app.db
    ui=app.ui
    app.pages.postcard=compose
    app.pages.postcards=gallery
    app.screen_change.connect(_leave)
    app.get_window().focus_exited.connect(func():_drag=false)


func _leave(previous: String, next: String):
    if previous=="postcards":
        _album.clear()
        _shown={}
    if previous=="postcard":
        _drag=false
        caption=null
        save_btn=null
        show_name=null
        surface=null
        preview=null
        source=null
        stamp=null
        finish_buttons.clear()
        if next!="confirm_quit":_current={}
    elif previous=="confirm_quit" and next!="postcard":
        _current={}


func pending() -> bool:
    return saving or _current.get("changed",false)


func _corner(item: Dictionary) -> String:
    var mark: Variant=item.get("postcard")
    if item.get("kind","")!="photo" or not mark is Dictionary:return ""
    var key: String=mark.get("corner","")
    return key if db.projects.has(key) else ""


func photo_actions(row: Control, item: Dictionary):
    var key:=_corner(item)
    if key:
        var go:=U.button(row,"Resume corner",app.modules.studio.resume.bind(key),U.SUN,U.INK,"work",51)
        go.name="ResumePostcard"
        go.tooltip_text="Resume the latest work in "+db.projects[key].name
        U.button(row,"Postcards",app.open.bind("postcards",{"key":key,"show":item.id}),U.PAPER,U.INK,"camera",51).name="AllPostcards"
    else:
        var make:=U.button(row,"Make postcard",app.open.bind("postcard",{"key":db.active,"id":item.id}),U.SUN,U.INK,"camera",51)
        make.name="MakePostcard"
        make.tooltip_text="Mark a milestone in "+db.projects[db.active].name


func _date() -> String:
    var d:=Time.get_date_dict_from_system()
    return "%d %s %d"%[d.day,MONTHS[d.month-1],d.year]


func _invalid():
    app.toast("This picture or corner is no longer available.", "help")
    app.back.call_deferred()


func compose(params: Dictionary):
    var item: Dictionary=db.objects.get(params.get("id",""),{})
    var key: String=params.get("key","")
    if not db.projects.has(key) or item.get("kind")!="photo":
        _invalid()
        return
    source=Props.image(db.image_path(item,false))
    if not source:
        _invalid()
        return
    _current=params
    _current.merge({"caption":"","dated":_date(),"signed":false,"focus":Vector2(.5,.5),"finish":0,"changed":false})
    var box=ui.window("Make a postcard",1176,719,"Print a milestone for "+db.projects[key].name+". Your original photo stays where it is.")
    var row:=U.row(box,24)
    U.stretch(row,true)
    var left:=U.col(row,12)
    U.stretch(left,true)
    var mat:=U.sheet(left,U.FOG,21,15,15,0)
    U.stretch(mat,true)
    surface=SubViewport.new()
    surface.disable_3d=true
    surface.size=SIZE
    surface.render_target_update_mode=SubViewport.UPDATE_ONCE
    box.add_child(surface)
    stamp=Print.new()
    surface.add_child(stamp)
    stamp.size=Vector2(SIZE)
    preview=U.texture(mat,surface.get_texture(),0.)
    preview.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    U.stretch(preview,true)
    preview.name="Proof"
    preview.mouse_filter=Control.MOUSE_FILTER_STOP
    preview.mouse_default_cursor_shape=Control.CURSOR_DRAG
    preview.gui_input.connect(_pan)
    var hint:=U.row(left,9)
    U.glyph(hint,"move",22,U.SOFT)
    U.trim(U.txt(hint,"Drag the picture to adjust the crop.",17,U.SOFT,760))
    U.button(hint,"Center",_center,U.FOG,U.PINE,"undo",40,13,16,16).name="CenterPostcard"
    var side:=U.col(row,13)
    side.custom_minimum_size.x=337
    U.txt(side,"Caption",20,U.INK,920)
    caption=U.input(side,"A good day at the pier",_current.caption,51)
    caption.name="PostcardCaption"
    caption.max_length=48
    caption.text_changed.connect(_label)
    U.txt(side,"Stamp & ink",20,U.INK,920)
    var inks:=U.row(side,9)
    finish_buttons.clear()
    for i in INKS.size():
        var button:=U.button(inks,NAMES[i],_choose.bind(i),STOCK[i],INKS[i],"",44,8,16,16)
        U.stretch(button)
        button.name="Ink"+str(i)
        finish_buttons.append(button)
    U.gap(side,1.,4.)
    var settings:=U.col(U.sheet(side,U.WHITE,18,15,13,0),9)
    var name_line:=U.row(settings,7)
    U.trim(U.txt(name_line,"Print corner name",18,U.INK,860))
    show_name=U.button(name_line,"Off",_sign,U.MINT,U.PINE,"",38,13,14,16)
    show_name.custom_minimum_size.x=67
    show_name.name="IncludeCorner"
    U.trim(U.txt(settings,db.projects[key].name,17,U.SOFT,750)).tooltip_text=db.projects[key].name
    U.gap(side)
    U.wrap(U.txt(side,"Open the print on your island to resume this corner. An exported PNG contains just the picture you see.",17,U.SOFT,760))
    var format_row=U.row(side,7)
    U.badge(format_row,"1500 × 1000",U.FOG,U.INK)
    U.badge(format_row,"PNG",U.FOG,U.INK)
    U.gap(format_row)
    U.txt(format_row,_current.dated,16,U.SOFT,820)
    save_btn=U.button(side,"Print to Pockets",_print,U.PINE,U.WHITE,"camera",54,14,19,19)
    save_btn.name="PrintPostcard"
    save_btn.tooltip_text="Save this print    Ctrl + S"
    _paint()
    if not saving:caption.grab_focus.call_deferred()


func _label(value: String):
    if not _current or saving:return
    _current.caption=value
    _current.changed=true
    _paint()


func _sign():
    if saving:return
    _current.signed=not _current.signed
    _current.changed=true
    _paint()


func _choose(i: int):
    if saving:return
    _current.finish=i
    _current.changed=true
    _paint()


func _center():
    if saving:return
    _current.focus=Vector2(.5,.5)
    _paint()


func _paint():
    if not is_instance_valid(stamp) or not _current:return
    _proof()
    var signed: bool=_current.signed
    for i in finish_buttons.size():
        var b:=finish_buttons[i]
        var active: bool=i==_current.finish
        var bg: Variant=INKS[i] if active else STOCK[i]
        for state in ["normal","hover","focus"]:
            b.add_theme_stylebox_override(state,U.plate(U.blend(bg,&"postcards.finish_hover_tint",.10) if state=="hover" else bg,16,8,0))
        for color in ["font_color","font_focus_color","font_hover_color"]:
            U.font_color(b,U.WHITE if active else INKS[i],color)
        b.disabled=saving
    show_name.text="On" if signed else "Off"
    show_name.add_theme_stylebox_override("normal",U.plate(U.MINT if signed else U.FOG,14,13,0))
    show_name.disabled=saving
    caption.editable=not saving
    save_btn.disabled=saving
    save_btn.text="Printing…" if saving else "Print to Pockets"


func _pan(event: InputEvent):
    if saving:return
    var scale_px:=minf(preview.size.x / SIZE.x,preview.size.y / SIZE.y)
    if scale_px<=0.:return
    var area:=stamp.photo_area()
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        var inside: Vector2=((event.position-preview.size*.5)/scale_px+Vector2(SIZE)*.5)
        _drag=event.pressed and area.has_point(inside)
        _start=event.position
        _origin=_current.focus
        if _drag:caption.release_focus()
    elif event is InputEventMouseMotion and _drag:
        if not event.button_mask&MOUSE_BUTTON_MASK_LEFT:
            _drag=false
            return
        var pixels:=source.get_size()
        var factor:=maxf(area.size.x/pixels.x,area.size.y/pixels.y)
        var free:Vector2=(pixels*factor-area.size)*scale_px
        var delta:Vector2=event.position-_start
        var moved:=Vector2(delta.x/free.x if free.x>1. else 0.,delta.y/free.y if free.y>1. else 0.)
        _current.focus=(_origin-moved).clampf(0.,1.)
        _current.changed=true
        _proof()


func _proof():
    var corner: String=db.projects[_current.key].name if _current.signed else ""
    stamp.design(source,_current.caption.strip_edges(),corner,_current.dated,_current.finish,_current.focus)
    surface.render_target_update_mode=SubViewport.UPDATE_ONCE


func shortcut(event: InputEventKey) -> bool:
    if app.mode=="postcard":
        if event.ctrl_pressed and event.keycode==KEY_S and not event.alt_pressed:
            if not event.echo:_print()
            return true
        if event.keycode==KEY_ESCAPE and _drag:
            _drag=false
            _current.focus=_origin
            _paint()
            return true
    elif app.mode=="postcards" and _album.size()>1 and event.keycode in [KEY_LEFT,KEY_RIGHT]:
        _turn(-1 if event.keycode==KEY_LEFT else 1)
        return true
    return false


func _print():
    if saving or not _current or _drag:return
    _pending=_current
    saving=true
    _paint()
    # Read only the dedicated print canvas. Never sample the entire screen,
    # player UI, desktop, open browser, or camera outside the picture area.
    await RenderingServer.frame_post_draw
    if not is_same(_current,_pending) or not is_instance_valid(surface):
        _complete()
        return
    var image:=surface.get_texture().get_image()
    if not image or image.is_empty() or image.get_size()!=SIZE:
        _complete("Couldn’t capture this print.")
        return
    image.convert(Image.FORMAT_RGB8)
    var title:String=_pending.caption.strip_edges()
    var stem:String=title.left(30).validate_filename().strip_edges() if title else _pending.dated
    var result:Dictionary=JSON.parse_string(db.native.print_photo("Postcard - "+stem+".png",SIZE,image.get_data()))
    if result.has("error"):
        _complete(result.error)
        return
    app.service.callbacks[int(result.id)]=[_printed,Callable()]
    app.sound.cue("print")


func _complete(problem:=""):
    saving=false
    _pending={}
    if app.mode=="postcard":_paint()
    if problem:app.toast(problem,"help")


func _printed(meta: Dictionary):
    if meta.has("error"):
        _complete(meta.error)
        return
    var item:Dictionary=db.file_item(meta)
    item.postcard={"corner":_pending.key,"dated":_pending.dated,"at":Time.get_unix_time_from_system(),"finish":_pending.finish}
    if _pending.caption.strip_edges():item.name=_pending.caption.strip_edges()
    item=db.incoming(item)
    var problem: String=db.change({"put":[item]})
    if problem:
        _complete(problem)
        return
    latest=item.id
    _pending.changed=false
    var here:=is_same(_current,_pending)
    _complete()
    app.service.inventory_changed.emit()
    if here and app.mode=="postcard":
        if app.trail and app.trail.back()[0]=="album" and app.trail.back()[1].has("print_for"):
            app.trail.pop_back()
        app._navigate("photo",{"id":latest})
    app.toast("Postcard saved in "+db.title(item.holder)+".", "bag")


func gallery(params: Dictionary):
    var key: String=params.get("key",db.active)
    if not db.projects.has(key):
        _invalid()
        return
    _album.clear()
    for item:Dictionary in db.objects.values():
        if _corner(item)==key:_album.append(item)
    _album.sort_custom(func(a,b):return a.postcard.get("at",0.)>b.postcard.get("at",0.))
    _at=0
    for i in _album.size():
        if _album[i].id==params.get("show",""):_at=i
    _shown={}
    var subject:String=db.projects[key].name
    var make: Callable=app.open.bind("album",{"print_for":key})
    var box=ui.window("Project postcards",1114 if _album else 694,717 if _album else 546,subject)
    if not _album:
        var empty:=U.col(box,10,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(empty,true)
        var icon:=U.texture(empty,U.Art.icon("photo"),150.)
        icon.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
        U.txt(empty,"What would you like to remember?",25,U.INK,930,HORIZONTAL_ALIGNMENT_CENTER)
        var text=U.txt(empty,"Use an island photo, a page capture or a film still. You can put the print in a frame and resume this project from the picture.",18,U.SOFT,750,HORIZONTAL_ALIGNMENT_CENTER)
        U.wrap(text)
        var add:=U.button(box,"Choose a picture",make,U.PINE,U.WHITE,"camera",54,20,18,19)
        add.name="NewPostcard"
        add.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
        return
    var item: Dictionary=_album[_at]
    params.show=item.id
    _shown=item
    var row=U.row(box,22)
    U.stretch(row,true)
    var art:=U.sheet(row,STOCK[clampi(int(item.postcard.get("finish",0)),0,2)],24,18,17,0)
    U.stretch(art,true)
    var full:=Props.image(db.image_path(item,false))
    if full:
        var view:=U.texture(art,full,0)
        U.stretch(view,true)
        view.name="CardPreview"
        view.mouse_filter=Control.MOUSE_FILTER_STOP
        view.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        view.gui_input.connect(_view)
    else:U.txt(art,"Picture unavailable",20,U.SOFT)
    var side:=U.col(row,9)
    side.custom_minimum_size.x=288
    var turns=U.row(side,10)
    U.round_btn(turns,"left","Newer print",_turn.bind(-1),42).name="NewerPostcard"
    U.stretch(U.txt(turns,"%d  /  %d"%[_at+1,_album.size()],18,U.INK,920,HORIZONTAL_ALIGNMENT_CENTER))
    U.round_btn(turns,"right","Older print",_turn.bind(1),42).name="OlderPostcard"
    for child in turns.get_children():
        if child is Button:child.disabled=_album.size()<=1
    U.gap(side,2.,10.)
    var title=U.wrap(U.txt(side,db.title(item.id),22,U.INK,920))
    title.max_lines_visible=2
    title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    title.mouse_filter=Control.MOUSE_FILTER_PASS
    title.tooltip_text=db.title(item.id)
    U.trim(U.txt(side,item.postcard.get("dated",""),17,U.SOFT,810))
    var place=U.row(side,6)
    U.glyph(place,"location",19,U.PINE)
    var location=U.wrap(U.txt(place,db.location(item.id),17,U.PINE,830))
    location.max_lines_visible=3
    location.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    location.mouse_filter=Control.MOUSE_FILTER_PASS
    location.tooltip_text=db.location(item.id)
    U.gap(side)
    U.button(side,"View print",app.open.bind("photo",{"id":item.id}),U.PINE,U.WHITE,"eye",47).name="ViewPostcard"
    var find_label:String="Find in "+db.title(db.outermost(item.id)) if db.stored(item.id) else app.modules.travel.label(item.id)
    if find_label:
        U.button(side,find_label,_find.bind(item.id),U.MINT,U.PINE,"location",47).name="FindPostcard"
    U.button(side,"Item details",app.open.bind("item",{"id":item.id}),U.FOG,U.INK,"more",46).name="PostcardItem"
    var bottom=U.row(box,14)
    U.button(bottom,"New postcard",make,U.MINT,U.PINE,"plus",52).name="NewPostcard"
    U.gap(bottom)
    var first:=clampi(_at-2,0,maxi(0,_album.size()-5))
    for i in range(first,mini(_album.size(),first+5)):
        var chip:=U.button(bottom,"",_turn.bind(i-_at),U.PINE if _at==i else U.FOG,U.INK,"",63,0,12)
        chip.custom_minimum_size.x=87
        chip.tooltip_text=db.title(_album[i].id)
        var small:=U.texture(chip,U.Art.item(db,_album[i]),0)
        U.fill(small,5)
    U.gap(bottom)
    U.button(bottom,"Resume corner",app.modules.studio.resume.bind(key),U.PINE,U.WHITE,"work",52).name="ResumePostcard"


func _turn(by: int):
    if _album.size()<2 or app.mode!="postcards" or not by:return
    app.args.show=_album[posmod(_at+by,_album.size())].id
    app.sound.cue("paper")
    app.redraw()


func _view(event: InputEvent):
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and _shown:
        app.consume()
        app.open("photo",{"id":_shown.id})


func _find(id: String):
    if not db.objects.has(id):return
    if db.stored(id):app.open("item",{"id":id})
    else:app.modules.pockets.visit(id)

