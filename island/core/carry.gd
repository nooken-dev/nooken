extends RefCounted
## Direct manipulation in play. A press is a normal click until it travels.
## No intermediate pickup, disk change or device action during a gesture.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
const Top=preload("res://core/tabletop.gd")
const TRAVEL:=9.
const MODES=["","bag","storage"]
var app
var ui
var db
var stage
var source:=""
var origin:Dictionary={}
var area:=""
var pressed:=Vector2.ZERO
var pointer:=Vector2.ZERO
var button:Button
var from_menu:=false
var dragging:=false
var angle:=0.
var receiver:Control
var card:PanelContainer
var caption:Label
var hint:Label
var preview:Dictionary={}
var checked:=""
var reason:=""
var revision:=-1
var previous_legend:=false
var last_pose:=Transform3D()
var last_point:=Vector2.INF
var last_angle:=0.

func setup(controller):
    app=controller
    db=app.db
    stage=app.stage
    ui=app.ui

func portable(id:String)->bool:
    return db.objects.has(id) and (db.spec(id).get("small",false) or db.objects[id].kind in ["case","basket"]) and not db.objects[id].group

func arm_world(id:String,at:Vector2)->bool:
    # Holding a file keeps the familiar one-click insertion action.
    if db.hand or not portable(id) or app.moving_view:return false
    return _arm(id,at,null)

func _arm(id:String,at:Vector2,control:Button)->bool:
    stage.footpath.cancel()
    source=id
    origin=db.objects[id].duplicate(true)
    area=db.area
    from_menu=app.mode!=""
    pressed=at
    pointer=at
    button=control
    return true

func _current()->bool:
    return area==db.area and db.objects.get(source,{})==origin and app.mode in MODES

func input(e:InputEvent)->bool:
    if source and not _current():cancel()
    if not source:
        if app.mode not in MODES:return false
        if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed and not app.moving_view:
            var hovered:Control=app.get_viewport().gui_get_hovered_control()
            while hovered:
                if hovered is Button and not hovered.disabled and hovered.has_meta("carry_id") and hovered.get_global_rect().has_point(e.position):
                    var id:String=hovered.get_meta("carry_id")
                    if portable(id):return _arm(id,e.position,hovered)
                hovered=hovered.get_parent_control()
        if app.mode=="" and e is InputEventKey and e.pressed and not e.echo and e.ctrl_pressed and not e.alt_pressed:
            if e.keycode in [KEY_Z,KEY_Y]:return _history(e.keycode==KEY_Z and not e.shift_pressed)
        return false
    if e is InputEventMouseMotion:
        pointer=e.position
        if not (e.button_mask&MOUSE_BUTTON_MASK_LEFT):
            cancel()
        elif not dragging and pointer.distance_to(pressed)>=TRAVEL:_begin()
        return true
    if e is InputEventKey and e.pressed:
        if e.keycode==KEY_ESCAPE:cancel()
        elif e.keycode==KEY_R and dragging and not e.echo:
            angle=wrapf(angle-(PI/12. if e.shift_pressed else PI*.5),-PI,PI)
        return true
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_RIGHT and e.pressed:
            cancel()
        elif e.button_index==MOUSE_BUTTON_LEFT and not e.pressed:
            if dragging:_release(e.position)
            else:_click(e.position)
        return true
    return false

func _click(at:Vector2):
    var id:=source
    var tile:=button
    var close:=at.distance_to(pressed)<TRAVEL
    cancel()
    if not close:return
    if is_instance_valid(tile):
        if tile.is_visible_in_tree() and tile.get_global_rect().has_point(at):tile.pressed.emit()
    elif stage.pick(at)==id:app.use_world(id)

func _begin():
    if not _current():cancel();return
    dragging=true
    stage.footpath.cancel()
    # A drag previews the destination. Distant objects stay in the
    # scene until the courier actually reaches them.
    var local:bool=db.outermost(source)=="bag" or db.native.in_reach(area,db.player,source,Vector2.ZERO)
    if local:app.sound.cue("pickup")
    var basis:Basis=db.world_transform(origin).basis
    angle=basis.get_euler().y if not origin.holder else stage.orbit
    if local and stage.nodes.has(source):
        stage.carried_by_builder[source]=true
        stage.nodes[source].visible=false
    previous_legend=ui.legend.visible
    ui.legend.visible=false
    if is_instance_valid(ui.toast_node):ui.toast_node.hide()
    ui.info.visible=false
    ui.overlay.visible=false
    ui.play.visible=true
    receiver=preload("res://ui/drop_target.gd").new()
    ui.notices.add_child(receiver)
    U.fill(receiver)
    card=U.sheet(ui.notices,U.DARK,22,13,9,4)
    card.name="Carrying"
    card.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var row:=U.row(card,10)
    var portrait:=U.sheet(row,U.PAPER,14,5,5,0)
    portrait.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.texture(portrait,U.Art.item(db,origin),46.)
    var copy:=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.trim(U.txt(copy,db.title(source),15,Color("b8e6dc"),780),218.)
    caption=U.trim(U.txt(copy,"",19,U.WHITE,920),246.)
    hint=U.trim(U.txt(copy,"",14,U.SUN,770),246.)
    revision=-1
    last_point=Vector2.INF
    follow()

func cancel():
    if dragging:
        if is_instance_valid(card):card.queue_free()
        if is_instance_valid(receiver):receiver.queue_free()
        ui.overlay.visible=true
        ui.play.visible=app.mode==""
        ui.legend.visible=previous_legend and not db.settings.get("intro",false)
        if stage.carried_by_builder.has(source) and stage.nodes.has(source):stage.nodes[source].visible=true
        stage.carried_by_builder.erase(source)
        app.builder._unghost()
        ui.current=""
        stage.interest=""
        dragging=false
    button=null
    source=""
    origin={}
    preview={}
    reason=""
    checked=""

func follow():
    if not _current() or app.busy:
        cancel()
        return
    # Avoid rebuilding geometry or asking Rust to validate the same pose
    # every frame while the cursor is stationary.
    var pose:Transform3D=stage.camera.global_transform
    if last_point==pointer and last_angle==angle and revision==db.revision and last_pose.is_equal_approx(pose):return
    last_point=pointer
    last_angle=angle
    last_pose=pose
    revision=db.revision
    preview=_aim(pointer)
    _validate(preview)
    _paint()

func _quick_at(p:Vector2)->int:
    for slot in ui.quickbar.get_children():
        if slot.get_global_rect().has_point(p):return slot.get_index()
    return -1

func _into(target:String)->Dictionary:
    if origin.holder==target:return {"error":"Already in "+db.title(target)}
    var patch:Dictionary=db.transfer_plan(source,target,true)
    if patch.has("error"):return patch
    var title:String=db.title(target)
    var text:="Store in "+title
    if target=="bag":text="Take to Pockets"
    else:
        match db.objects[target].kind:
            "tv","wall_cinema","radio":
                text=("Display in " if origin.kind=="photo" else "Play on ")+title
            "frame","wall_frame":text="Frame photo"
            "plotter":text="Prepare a print"
            "computer":text="Plug in USB drive"
            "sorter":text="Deliver to "+title
    var note:="Release to move   ·   Esc cancels"
    if patch.put.size()>1:note="Old item goes to Pockets"
    return {"kind":"store","target":target,"title":text,"note":note,"patch":patch}

func _aim(p:Vector2)->Dictionary:
    if not Rect2(Vector2.ZERO,ui.screen.size).has_point(p):return {"error":"Outside the island view"}
    if ui.pocket_rect(7.).has_point(p):return _into("bag")
    var slot:=_quick_at(p)
    if slot!=-1:
        if slot<ui.quick.size():
            var swap:String=ui.quick[slot]
            if swap==source:return {"error":"Already in this slot"}
            if db.objects[swap].kind in ["usb","frame","case","basket"] and db.accepts(swap,origin):
                return _into(swap)
        var take:Dictionary={} if origin.holder=="bag" else db.transfer_plan(source,"bag")
        if take.has("error"):return take
        var n:=mini(slot,ui.quick.size()-(1 if source in ui.quick else 0))
        return {"kind":"slot","target":"bag","index":n,"title":"Pin to slot "+str(n+1),"patch":take}
    if app.blocks_pointer():return {"error":"Choose a spot on the island"}
    # Residents are transient and have no storage. A passer-by must not
    # steal a destination between preview and release. Scenery still blocks.
    var id:String=stage.pick(p,"drop",[source])
    var table:=false
    if db.objects.has(id):
        var item:Dictionary=db.objects[id]
        var spec:Dictionary=db.spec(id)
        if item.kind=="board" and (origin.kind=="link" or db.spec(source).get("file",false)):
            return {"kind":"board","target":id,"title":"Pin to research board","note":"The original stays here"}
        if spec.get("surface",false) and db.spec(source).get("small",false):
            table=true
        elif db.accepts(id,origin):return _into(id)
        elif item.kind not in ["rug","crest_rug","stepping_stones"]:
            return {"error":"Doesn’t fit here","note":db.title(id)}
    var next:=origin.duplicate(true)
    next.merge({"on":"","area":area,"x":0.,"y":0.,"z":0.,"yaw":angle,"holder":"","slot":0},true)
    var title:="Place on ground" if db.outdoors(area) else "Place on floor"
    if table:
        var desk:Dictionary=db.objects[id]
        next.on=id
        var problem:=Top.locate(stage,p,db.spec(source),db.world_transform(desk),db.spec(id).size,desk.yaw,angle,next)
        if problem:return {"error":problem}
        if db.spec(id).has("shelves"):title=preload("res://core/display_levels.gd").name_of(db.spec(id).shelves,next.y)
        else:title="Place on "+db.title(id)
    else:
        var hit=stage.point(p)
        if hit==null:return {"error":"Aim at the ground"}
        next.x=snappedf(hit.x,.05)
        next.z=snappedf(hit.z,.05)
    return {"kind":"place","target":next.on,"title":title,"note":"R rotates   ·   Esc cancels","patch":{"put":[next]}}

func _validate(plan:Dictionary):
    var patch:Dictionary=plan.get("patch",{})
    if patch:
        var fingerprint:=str(db.revision)+JSON.stringify(patch)
        if fingerprint!=checked:
            checked=fingerprint
            reason=db.change(patch,false,true)
        if reason:plan.error=reason

func _paint():
    var bad:bool=preview.has("error")
    var message:String=preview.get("error",preview.get("title","Choose a spot"))
    caption.text=message
    caption.add_theme_color_override("font_color",Color("ffba92") if bad else U.WHITE)
    hint.text="Release to cancel" if bad and not preview.has("note") else preview.get("note","Release to move   ·   Esc cancels")
    var ghost:bool=preview.get("kind","")=="place"
    if ghost:app.builder._set_ghost(preview.patch.put,not bad)
    app.builder.ghosts.visible=ghost
    stage.interest=preview.get("target","")
    var bounds:=_receiver(preview.get("target",""))
    receiver.track(bounds if not bad and not ghost else Rect2())
    _position_card(bounds)

func _receiver(target:String)->Rect2:
    var slot:=_quick_at(pointer)
    if slot>=0:return ui.quickbar.get_child(slot).get_global_rect().grow(5.)
    if target=="bag":return ui.pocket_rect()
    if not stage.boxes.has(target):return Rect2()
    var entry:Dictionary=stage.boxes[target]
    var local:AABB=entry.box
    var world:Transform3D=entry.inv.affine_inverse()
    var bounds:=Rect2()
    for i in 8:
        var p:Vector3=world*local.get_endpoint(i)
        if stage.camera.is_position_behind(p):return Rect2()
        var pt:Vector2=stage.camera.unproject_position(p)
        bounds=Rect2(pt,Vector2.ZERO) if not i else bounds.expand(pt)
    return bounds.grow(10.)

func _position_card(bounds:Rect2):
    card.reset_size()
    var edge:Vector2=ui.screen.size-card.size-Vector2(12,12)
    var cushion:=Vector2(28.,26.)
    var anchor:Vector2=pointer+cushion
    var cost:=INF
    for dir in [Vector2(1,-1),Vector2(-1,-1),Vector2(1,1),Vector2(-1,1)]:
        var offset:Vector2=cushion*dir+card.size*(dir-Vector2.ONE)*.5
        var preferred:Vector2=pointer+offset
        var candidate:Vector2=preferred
        if bounds.has_area() and Rect2(candidate,card.size).intersects(bounds.grow(6.)):
            var x:=bounds.end.x+7. if dir.x>0 else bounds.position.x-7.-card.size.x
            var y:=bounds.end.y+7. if dir.y>0 else bounds.position.y-7.-card.size.y
            if absf(x-candidate.x)<=absf(y-candidate.y):candidate.x=x
            else:candidate.y=y
        candidate=candidate.clamp(Vector2(12,12),edge)
        var box:=Rect2(candidate,card.size)
        var penalty:=candidate.distance_to(preferred)+box.intersection(bounds).get_area()
        if candidate.y<110. or box.end.y>ui.screen.size.y-115.:penalty+=50.
        if box.grow(16.).has_point(pointer):penalty+=5000.
        if penalty<cost:
            anchor=candidate
            cost=penalty
    card.position=anchor.round()

func _same_drop(at:Vector2,check:Dictionary)->bool:
    if check.get("kind","")!=preview.get("kind",""):return false
    if check.get("target","")!=preview.get("target",""):return false
    if check.get("index",-1)!=preview.get("index",-1):return false
    if check.get("patch",{})==preview.get("patch",{}):return true
    # A tiny drift on one support can cross a snap boundary while the OS
    # queues the release. Commit the pose we already displayed and validated.
    # Never extend this tolerance to item swaps, slots or a stale preview.
    return preview.get("kind","")=="place" and at.distance_to(last_point)<=TRAVEL and is_equal_approx(check.patch.put[0].y,preview.patch.put[0].y)

func _release(at:Vector2):
    if not _current() or at.distance_to(pointer)>TRAVEL:
        cancel()
        return
    var plan:=preview
    var id:=source
    var had_overlay:=from_menu
    var before:int=db.revision
    var check=_aim(at)
    # Never substitute a new destination at mouse-up. The user may be
    # releasing just as a download arrives or device contents change.
    if before!=revision or not _same_drop(at,check):
        cancel()
        app.toast("Drop cancelled. The destination changed.","help")
        return
    cancel()
    if plan.has("error"):
        app.toast(plan.error,"help")
        return
    var into:String=plan.target
    var point:=Vector2.INF
    if plan.kind=="place":
        var where:Vector3=db.world_transform(plan.patch.put[0]).origin
        into="@drop:"+into if into else "@drop"
        point=Vector2(where.x,where.z)
    app.deliver(id,into,_commit.bind(id,plan,had_overlay),point)

func _commit(id:String,plan:Dictionary,had_overlay:bool):
    var action:String=plan.kind
    var target:String=plan.target
    if action=="board":
        if had_overlay and app.mode:app.close_all()
        if app.modules.board.pin_item(id,Props.Boards.project_for(db,db.objects[target])):
            stage.player.gesture("place")
        return
    var order:Array=[]
    if action=="slot":
        order=ui.quick.duplicate()
        order.erase(id)
        if order.size()>=6:
            # A held item must stay reachable. Make room for both shortcuts.
            order.remove_at(4 if order[5]==db.hand else 5)
        order.insert(mini(int(plan.index),order.size()),id)
    var error:String=db.direct_move(plan.patch,order)
    if error:
        app.toast(error,"help")
        return
    if had_overlay and app.mode:app.close_all()
    if action=="store" and target!="bag":
        app.inserted(id,target,true)
        return
    db.remember()
    if target=="bag":
        app.sound.cue("satchel")
        stage.player.gesture("pickup")
    else:
        app.sound.cue("drop")
        var gesture:="hang" if db.spec(id).get("wall",false) else "move"
        stage.player.gesture(gesture,stage.boxes.get(id,{}).get("center",Vector3.INF))
    var where:String="Pockets" if target=="bag" else (db.title(target) if target else db.title(db.area))
    if action=="slot":where="Slot "+str(int(plan.index)+1)
    app.toast(db.title(id)+"   ·   "+where+"   ·   Ctrl + Z","check")

func _history(back:bool)->bool:
    var stack:Array=db.undo_stack if back else db.redo_stack
    var i:int=db.history_index(back,db.area)
    if i<0 or not stack[i][3].get("direct",false):return false
    var error:String=db.undo(back,db.area)
    if error:app.toast(error,"help")
    else:
        db.remember()
        app.sound.cue("drop" if back else "pickup")
        app.toast("Move undone   ·   Ctrl + Y to redo" if back else "Move restored","check")
    return true

