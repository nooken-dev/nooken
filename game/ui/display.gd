extends Node
## Handle the contents of an open display rack at arm's length. Each move
## changes an existing prop in the same transaction as a drop on the island.
const U=preload("res://ui/paint.gd")
const Levels=preload("res://runtime/display_levels.gd")
const View=preload("res://ui/display_view.gd")
const PICK_LIMIT=9.
var app
var db
var rack:=""
var shelves:Dictionary
var view:View
var bag:PanelContainer
var list:GridContainer
var scroll:ScrollContainer
var search:LineEdit
var message:Label
var detail:Label
var portrait:TextureRect
var use_btn:Button
var pack_btn:Button
var turn_btn:Button
var face_btn:Button
var undo_btn:Button
var redo_btn:Button
var controls:Dictionary={}
var selected:=""
var hovered:=""
var item_data:Dictionary={}
var pressed:=""
var press_point:=Vector2.ZERO
var dragging:=false
var pointer:=Vector2.ZERO
var angle:=0.
var depth:=0.
var patch:Dictionary={}
var reason:=""
var destination:=""
var fingerprint:=""
var updating:=false
var limit:=72

func setup(controller):
    app=controller
    db=app.db
    app.pages["display"]=show_rack
    app.screen_change.connect(_leave)
    db.changed.connect(_changed)

func _leave(previous:String,_next:String):
    if previous!="display":return
    rack=""
    view=null
    pressed=""
    dragging=false
    selected=""
    hovered=""
    item_data={}
    controls.clear()
    patch={}
    updating=false

func show_rack(params:Dictionary):
    rack=params.get("id","")
    if not db.spec(rack).has("shelves") or db.objects[rack].holder:
        rack=""
        app.back()
        return
    shelves=db.spec(rack).shelves
    var active:Dictionary=db.objects[rack]
    var content:VBoxContainer=app.ui.window(db.title(rack),1350,878,"Drag a piece between shelves and Pockets, or select it and click a spot.")
    var header:HBoxContainer=content.get_child(0)
    var close_button=header.get_child(-1)
    undo_btn=U.round_btn(header,"undo",L10n.text("Undo move   Ctrl + Z"),history.bind(true),U.ACTION,U.FOG)
    redo_btn=U.round_btn(header,"redo",L10n.text("Redo move   Ctrl + Y"),history.bind(false),U.ACTION,U.FOG)
    face_btn=U.button(header,L10n.text("Turn rack"),turn_view,U.FOG,U.INK,"rotate", U.TOOL)
    face_btn.tooltip_text=L10n.text("See the other side   V")
    U.round_btn(header,"more",L10n.text("Rack options"),app.open.bind("item",{"id":rack}),U.ACTION,U.FOG)
    header.move_child(close_button,-1)
    var body=U.row(content,U.LG)
    U.stretch(body,true)
    var panel=U.col(body)
    U.stretch(panel,true)
    view=View.new()
    panel.add_child(view)
    U.stretch(view,true)
    var from_back:=cos(app.stage.orbit-active.yaw)<0.
    view.setup(db,rack,params.get("rear",from_back))
    var bar=U.row(U.sheet(panel,U.WHITE,U.R_CARD,U.MD,U.GAP))
    portrait=U.texture(bar,null,57,51)
    var copy=U.col(bar,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    message=U.trim(U.txt(copy,"",U.LEAD,U.INK,U.HEAVY))
    detail=U.trim(U.txt(copy,"",U.SMALL,U.SOFT,U.REGULAR))
    turn_btn=U.round_btn(bar,"rotate",L10n.text("Turn the item   R   ·   Shift + R for 15°"),turn_item,U.ACTION,U.FOG)
    pack_btn=U.button(bar,L10n.text("Take"),take,U.MINT,U.PINE,"bag")
    use_btn=U.button(bar,L10n.text("Use"),activate,U.PINE,U.WHITE,"enter")
    bag=U.sheet(body,U.FOG,U.R_GROUP,U.LG,U.LG)
    bag.custom_minimum_size.x=433
    var side=U.col(bag,U.MD)
    var row=U.row(side,U.GAP)
    U.texture(row,U.Art.icon("basket",1),45,39)
    U.trim(U.txt(row,L10n.text("Pockets"),U.HEADING,U.DARK,U.HEAVY))
    U.round_btn(row,"plus",L10n.text("Import files into Pockets   Ctrl + O"),app.import_files,U.TOOL,U.WHITE,U.PINE)
    search=U.input(side,L10n.text("Find a small item"),"",U.ACTION)
    search.text_changed.connect(func(_v):limit=72;scroll.scroll_vertical=0;_fill())
    scroll=U.scroll(side)
    list=U.grid(scroll,3,U.SM)
    U.stretch(list)
    list.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
    U.wrap(U.txt(side,L10n.text("R turns a piece. Scroll over the rack to adjust depth."),U.SMALL,U.SOFT,U.REGULAR))
    _fill()
    _select(params.get("select",db.hand))
    _buttons()

func _fill():
    if not rack or not is_instance_valid(list):return
    U.clear(list)
    controls.clear()
    var query:=search.text.to_lower().strip_edges()
    for item in db.inside("bag"):
        if not db.spec(item.id).get("small",false) or item.group:continue
        var title:String=db.title(item.id)
        if query and not query in (title+" "+db.spec(item.id).name+" "+item.get("filename","")).to_lower():continue
        if controls.size()>=limit:
            U.button(list,L10n.text("More"),_more,U.WHITE,U.PINE,"down",U.ROW_SM)
            break
        var button=U.button(list,"",_select.bind(item.id),U.WHITE,U.INK,"",U.TILE_MD,0,U.R_CARD)
        U.min_width(button, U.NORMAL)
        button.mouse_default_cursor_shape=Control.CURSOR_DRAG
        button.tooltip_text=title
        button.accessibility_name=title
        var col=U.col(button,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.fill(col,U.SNUG)
        U.texture(col,U.Art.item(db,item),86,73).size_flags_horizontal=U.H
        U.trim(U.txt(col,title,U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
        controls[item.id]=button
        U.stretch(button)
    if not controls:
        var note=U.wrap(U.txt(list,L10n.text("No matching items.") if query else L10n.text("Small items in your pockets will appear here."),U.BODY,U.SOFT))
        note.custom_minimum_size.x=376
    _highlight()

func _more():
    limit+=72
    _fill()

func _highlight():
    for id in controls:
        var b:Button=controls[id]
        b.add_theme_stylebox_override("normal",U.plate(U.MINT,U.R_CONTROL,0,0,0,U.PINE,U.FOCUS) if selected==id else U.plate(U.WHITE,U.R_CONTROL))

func _owned(id:String)->bool:
    if not id or not db.objects.has(id):return false
    var item:Dictionary=db.objects[id]
    return not item.group and db.spec(id).get("small",false) and (item.holder=="bag" or item.on==rack)

func _select(id:String):
    selected=id if _owned(id) else ""
    hovered=""
    item_data=db.objects[selected].duplicate(true) if selected else {}
    depth=item_data.get("z",0.)
    angle=item_data.yaw if item_data.get("on")==rack else PI if view.rear else 0.
    _reset_preview()
    _highlight()
    _buttons()

func _reset_preview():
    patch={}
    reason=""
    destination=""
    fingerprint=""
    view.clear(selected)
    _describe(selected)

func _describe(id:String,tip:="",bad:=false):
    portrait.texture=U.Art.item(db,db.objects[id]) if id else U.Art.icon("display_rack",db.objects[rack].style)
    message.text=db.title(id) if id else L10n.text("On display")
    message.tooltip_text=message.text
    if tip:detail.text=tip
    elif id and db.objects[id].on==rack:detail.text=Levels.name_of(shelves,db.objects[id].y)+L10n.text("   ·   Double-click to use")
    elif id:detail.text=L10n.text("Choose a spot on the rack")
    else:detail.text=L10n.text("Select an item to move or use it.")
    U.font_color(detail,&"display.describe_text" if bad else U.SOFT)
    detail.tooltip_text=detail.text

func _available(back:bool)->bool:
    var stack:Array=db.undo_stack if back else db.redo_stack
    var i:int=db.history_index(back,db.area)
    return i>=0 and stack[i][3].get("rack","")==rack

func _buttons():
    turn_btn.visible=selected!=""
    use_btn.visible=selected!=""
    if selected:
        use_btn.text=L10n.text("Insert") if db.hand and db.accepts(selected,db.objects[db.hand]) else L10n.text("Use")
        use_btn.tooltip_text=app.label_for(selected)
    pack_btn.visible=selected!="" and db.objects[selected].on==rack
    undo_btn.disabled=not _available(true)
    redo_btn.disabled=not _available(false)

func turn_view():
    if view.turning():return
    _reset_preview()
    view.flip(not U.Config.preferred(db.settings,"preferences.display","reduced_motion",false))
    if selected and item_data.holder=="bag":angle=wrapf(angle+PI,-PI,PI)
    app.args.rear=view.rear
    app.sound.cue("page")

func turn_item(fine:=false):
    if not selected or not _owned(selected):return
    angle=wrapf(angle-(PI/12. if fine else PI*.5),-PI,PI)
    if item_data.on==rack and not dragging and (not view.get_global_rect().has_point(pointer) or view.hit(pointer-view.global_position)==selected):
        var item=item_data.duplicate(true)
        Levels.position(item,db.spec(selected),shelves,Vector3(item.x,item.y,item.z),angle)
        _propose(item)
        _apply()
    elif view.get_global_rect().has_point(pointer):_aim(pointer)
    else:_describe(selected,L10n.text("Turned to %d°   ·   Choose a shelf")%roundi(rad_to_deg(angle)))

func activate():
    if not _owned(selected):return
    var id=selected
    app.args.select=id
    app.use(id)

func take():
    if not _owned(selected) or db.objects[selected].on!=rack:return
    _propose(db.at_slot(db.objects[selected],"bag"))
    _apply()

func history(back:bool):
    if not _available(back):return
    var err:String=db.undo(back,db.area)
    if err:app.toast(err,"help")
    else:
        db.remember()
        app.sound.cue("pickup" if back else "drop")

func _changed(ids:Array,_tiles:Array):
    if app.mode!="display" or not rack or updating:return
    if not db.objects.has(rack) or db.objects[rack].holder:
        app.close_all.call_deferred()
        return
    # An inventory transfer can arrive while moving an unrelated piece.
    if dragging and not (selected in ids or rack in ids):
        fingerprint=""
        _fill.call_deferred()
        return
    updating=true
    _refresh.call_deferred()

func _refresh():
    if not updating or app.mode!="display" or not rack:return
    updating=false
    pressed=""
    dragging=false
    if not db.objects.has(rack) or db.objects[rack].holder:
        app.close_all()
        return
    var prior=selected
    view.refresh()
    _fill()
    _select(prior if _owned(prior) and db.objects[prior].on==rack else "")

func _propose(item:Dictionary):
    destination=""
    var suggestion:={"put":[item]}
    var signature=str(db.revision)+JSON.stringify(suggestion)
    if fingerprint==signature:return
    fingerprint=signature
    patch=suggestion
    reason=db.change(patch,false,true)

func _receiver(at:Vector2)->String:
    if not selected:return ""
    var id:=view.hit(at-view.global_position)
    return id if id and not db.objects[id].group and db.accepts(id,item_data) else ""

func _insert(receiver:String):
    var next:Dictionary=db.transfer_plan(selected,receiver,true)
    destination=receiver
    var signature=str(db.revision)+JSON.stringify(next)
    if signature==fingerprint:return
    fingerprint=signature
    reason=next.get("error","")
    patch={} if reason else next
    if not reason:reason=db.change(patch,false,true)
    view.clear(receiver)
    var tip:String=L10n.text("Put in ")+db.title(receiver)
    if not reason and next.put.size()>1:tip+=L10n.text("   ·   Old item to Pockets")
    _describe(selected,reason if reason else tip,reason!="")

func _aim(at:Vector2):
    var receiver=_receiver(at)
    if receiver:
        _insert(receiver)
        return
    var point=view.where(at-view.global_position,depth)
    var desc:Dictionary=db.spec(selected)
    point.y-=clampf(desc.size[2]*.45,.035,.26)
    var next=item_data.duplicate(true)
    next.merge({"area":db.objects[rack].area,"holder":"","slot":0,"on":rack},true)
    Levels.position(next,desc,shelves,point,angle)
    _propose(next)
    view.show_prop(next,reason!="")
    var tip=Levels.name_of(shelves,next.y)+"   ·   "+(L10n.text("Release") if dragging else L10n.text("Click"))+" to place"
    _describe(selected,reason if reason else tip,reason!="")

func _apply():
    if not _owned(selected) or item_data!=db.objects[selected] or (not patch and not reason):
        _select("")
        return
    if not reason and patch.put[0]!=item_data:
        reason=db.change(patch,true,false,false,{"direct":true,"rack":rack})
    if reason:
        var why=reason
        _reset_preview()
        _describe(selected,why,true)
        app.sound.cue("error")
    elif destination:
        var receiver=destination
        var id=selected
        _reset_preview()
        app.inserted(id,receiver,true)
    else:
        app.sound.cue("drop" if patch.put[0].on else "satchel")
        db.remember()
        _reset_preview()

func cancel():
    if app.mode!="display" or not rack or not is_instance_valid(view):return
    pressed=""
    dragging=false
    _select("")

func _tile(at:Vector2)->String:
    if not scroll.get_global_rect().has_point(at):return ""
    for id in controls:
        if controls[id].get_global_rect().has_point(at):return id
    return ""

func input(event:InputEvent)->bool:
    if not rack or updating or not is_instance_valid(view) or not view.is_inside_tree():return false
    if event is InputEventKey and event.pressed and not event.echo:
        if search.has_focus():
            if event.keycode==KEY_ESCAPE:search.release_focus();return true
            return false
        if event.ctrl_pressed and event.keycode in [KEY_Y,KEY_Z]:
            history(event.keycode==KEY_Z and not event.shift_pressed)
            return true
        if event.ctrl_pressed or event.alt_pressed:return false
        match event.keycode:
            KEY_ESCAPE:
                if not selected and not pressed:return false
                cancel()
            KEY_V:turn_view()
            KEY_R:turn_item(event.shift_pressed)
            KEY_ENTER,KEY_KP_ENTER:activate()
            _:return false
        return true
    if event is not InputEventMouse:return false
    pointer=event.position
    var inside=view.get_global_rect().has_point(pointer) and not view.turning()
    var over_bag=bag.get_global_rect().has_point(pointer)
    if event is InputEventMouseMotion:
        if pressed:
            if not (event.button_mask&MOUSE_BUTTON_MASK_LEFT):
                cancel()
                return true
            if pointer.distance_to(press_point)>=PICK_LIMIT:dragging=true
        if dragging or (selected and not pressed):
            if inside:_aim(pointer)
            elif patch:_reset_preview()
            if dragging and over_bag and item_data.on==rack:_describe(selected,L10n.text("Release to take to Pockets"))
        elif inside and not pressed:
            var id=view.hit(pointer-view.global_position)
            if hovered!=id:
                hovered=id
                view.clear(hovered)
                _describe(hovered)
                view.mouse_default_cursor_shape=Control.CURSOR_DRAG if id else Control.CURSOR_ARROW
        elif hovered:
            hovered=""
            view.clear(selected)
            _describe(selected)
        return pressed!=""
    if event is not InputEventMouseButton:return false
    if event.pressed:
        if event.button_index==MOUSE_BUTTON_RIGHT and (selected or pressed):
            cancel()
            return true
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and selected and inside:
            depth=clampf(depth+(.025 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -.025)*(-1. if view.rear else 1.),-.31,.31)
            _aim(pointer)
            if patch and not destination:depth=patch.put[0].z
            return true
        if event.button_index!=MOUSE_BUTTON_LEFT:return false
        var id=view.hit(pointer-view.global_position) if inside else _tile(pointer)
        if inside and selected and id and _receiver(pointer) and item_data.holder=="bag":
            _insert(id)
            _apply()
            return true
        if id and _owned(id):
            search.release_focus()
            _select(id)
            if event.double_click:activate();return true
            pressed=id
            press_point=pointer
            dragging=false
            return true
        if inside and selected:
            _aim(pointer)
            _apply()
            return true
    elif event.button_index==MOUSE_BUTTON_LEFT and pressed:
        var move=dragging
        pressed=""
        dragging=false
        if move:
            if inside:
                var before=destination
                _aim(pointer)
                if before==destination:_apply()
                else:cancel()
            elif over_bag and item_data.on==rack:take()
            else:cancel()
        return true
    return false

