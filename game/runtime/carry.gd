extends RefCounted
## Direct manipulation in play. A press is a normal click until it travels.
## No intermediate pickup, disk change or device action during a gesture.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
const Top=preload("res://runtime/tabletop.gd")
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
var last_pose:=Transform3D()
var last_point:=Vector2.INF
var last_angle:=0.
var _practice_drop: Callable

func setup(controller):
    app=controller
    db=app.db
    stage=app.stage
    ui=app.ui

func portable(id:String)->bool:
    var item:Dictionary=db.objects.get(id,{})
    return not item.is_empty() and not item.group and db.item_available(id) and (item.holder or db.spec(id).get("small",false) or item.kind in ["case","basket"])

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
    if _practice_drop.is_valid():return area==db.area and not app.mode and ui.teaching()
    return area==db.area and db.objects.get(source,{})==origin and app.mode in MODES

# Use the real drag, grid, placement validation and preview for a sample from
# the tutorial tray. It has no storage slot, file or persistent object.
func practice(item:Dictionary,at:Vector2,dropped:Callable):
    if source:return
    source=item.id
    origin=item
    origin.holder="bag"
    area=db.area
    from_menu=false
    pressed=at
    pointer=at
    _practice_drop=dropped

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
    if _practice_drop.is_valid():
        cancel()
        app.toast(L10n.text("Keep holding the left mouse button and drag onto open ground."),"help")
        return
    var id:=source
    var tile:=button
    var close:=at.distance_to(pressed)<TRAVEL
    cancel()
    if not close:return
    if is_instance_valid(tile):
        if tile.is_visible_in_tree() and tile.get_global_rect().has_point(at):tile.pressed.emit()
    elif stage.pick(at)==id:app.click_world(id,at)

func _begin():
    if not _current():cancel();return
    dragging=true
    stage.footpath.cancel()
    if origin.holder in ["bag",db.UNNUMBERED_POCKETS]:app.builder.set_carry_grid(true)
    # A drag previews the destination. Distant objects stay in the
    # scene until the courier actually reaches them.
    var local:bool=_practice_drop.is_valid() or db.stored(source) or db.native.in_reach(area,db.player,source,Vector2.ZERO)
    if local:app.sound.cue("pickup")
    var basis:Basis=db.world_transform(origin).basis
    angle=basis.get_euler().y if not origin.holder else stage.orbit
    if local and stage.nodes.has(source):
        stage.carried_by_builder[source]=true
        stage.nodes[source].visible=false
    ui.dismiss_toast()
    ui.info.visible=false
    ui.overlay.visible=false
    ui.set_play_visible(true)
    receiver=preload("res://ui/drop_target.gd").new()
    ui.notices.add_child(receiver)
    U.fill(receiver)
    card=U.sheet(ui.notices,U.DARK,U.R_CARD,U.MD,U.SM)
    card.name="Carrying"
    card.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var row:=U.row(card,U.GAP)
    var portrait:=U.sheet(row,U.PAPER,U.R_SMALL,U.XS,U.XS)
    portrait.mouse_filter=Control.MOUSE_FILTER_IGNORE
    U.texture(portrait,U.Art.item(db,origin),U.ICON_HERO)
    var copy:=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.trim(U.txt(copy,origin.name if _practice_drop.is_valid() else db.title(source),U.CAPTION,&"carry.item_title"),218.)
    caption=U.trim(U.txt(copy,"",U.BODY,U.WHITE,U.HEAVY),246.)
    hint=U.trim(U.txt(copy,"",U.CAPTION,U.SUN),246.)
    revision=-1
    last_point=Vector2.INF
    follow()

func cancel():
    _practice_drop=Callable()
    if dragging:
        if is_instance_valid(card):card.queue_free()
        if is_instance_valid(receiver):receiver.queue_free()
        ui.overlay.visible=true
        ui.set_play_visible(app.mode=="")
        if stage.carried_by_builder.has(source) and stage.nodes.has(source):stage.nodes[source].visible=true
        stage.carried_by_builder.erase(source)
        app.builder._unghost()
        if origin.holder in ["bag",db.UNNUMBERED_POCKETS]:app.builder.set_carry_grid(false)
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
    for index in ui.quickbar.get_child_count():
        if ui.quick_slot(index).get_global_rect().has_point(p):return index
    return -1

func _into(target:String)->Dictionary:
    if origin.holder==target:return {"error":"Already in "+db.title(target)}
    var patch:Dictionary=db.transfer_to_pockets_plan(source) if target=="bag" else db.transfer_plan(source,target,true)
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
            "sorter":text="Deliver to "+title
    var note:="Release to move   ·   Esc cancels"
    if patch.put.size()>1:note="Old item goes to Pockets"
    return {"kind":"store","target":target,"title":text,"note":note,"patch":patch}

func _aim(p:Vector2)->Dictionary:
    if not Rect2(Vector2.ZERO,ui.screen.size).has_point(p):return {"error":L10n.text("Outside the island view")}
    if _practice_drop.is_valid():
        if ui.tutorial._card.get_global_rect().has_point(p) or stage.pick(p,"drop"):
            return {"error":L10n.text("Move to open ground")}
        return _ground_plan(p)
    if ui.pocket_rect(7.).has_point(p):return _into("bag")
    var slot:=_quick_at(p)
    if slot!=-1:
        if slot<ui.quick.size() and ui.quick[slot]:
            var swap:String=ui.quick[slot]
            if not db.item_available(swap):return {"error":L10n.text("Reserved in another location")}
            if swap==source:return {"error":L10n.text("Already in this slot")}
            if db.objects[swap].kind in ["usb","frame","case","basket"] and db.accepts(swap,origin):
                return _into(swap)
        var take:Dictionary=db.pocket_move(source,slot)
        if take.has("error"):return take
        var verb:="Swap with pocket " if take.put.size()>1 else "Move to pocket "
        return {"kind":"slot","target":"bag","index":slot,"title":verb+str(slot+1),"patch":take}
    if app.blocks_pointer():return {"error":L10n.text("Choose a spot on the island")}
    var screen:Dictionary=app.screen_drop(p,{"item":source},false)
    if screen:return {"kind":"screen","target":"","title":screen.get("title",L10n.text("Show here")),
        "note":screen.get("note",L10n.text("Release to show it   ·   Esc cancels"))}
    # Residents are transient and have no storage. A passer-by must not
    # steal a destination between preview and release. Scenery still blocks.
    var id:String=stage.pick(p,"drop",[source])
    var table:=false
    if db.objects.has(id):
        var item:Dictionary=db.objects[id]
        var spec:Dictionary=db.spec(id)
        if db.role(item)=="board" and (origin.kind=="link" or db.spec(source).get("file",false)):
            return {"kind":"board","target":id,"title":L10n.text("Pin to research board"),"note":"The original stays here"}
        if spec.get("surface",false) and not origin.get("packed",false) and db.spec(source).get("small",false):
            table=true
        elif db.accepts(id,origin):return _into(id)
        elif not spec.get("under",false):
            return {"error":L10n.text("Doesn’t fit here"),"note":db.title(id)}
    return _ground_plan(p,id if table else "")

func _ground_plan(p:Vector2,id:="")->Dictionary:
    var next:=origin.duplicate(true)
    next.merge({"on":"","area":area,"x":0.,"y":0.,"z":0.,"yaw":angle,"holder":"","slot":0},true)
    var title:=L10n.text("Place on ground") if db.outdoors(area) else L10n.text("Place on floor")
    if id:
        var desk:Dictionary=db.objects[id]
        next.on=id
        var pose:Transform3D=stage.nodes[id].global_transform if stage.surface else db.world_transform(desk)
        var problem:=Top.locate(stage,p,db.spec(source),pose,db.tabletop_size(id),desk.yaw,angle,next)
        if problem:return {"error":problem}
        if db.spec(id).has("shelves"):title=preload("res://runtime/display_levels.gd").name_of(db.spec(id).shelves,next.y)
        else:title=L10n.text("Place on ")+db.title(id)
    else:
        var hit=stage.point(p)
        if hit==null:return {"error":L10n.text("Aim at the ground")}
        next.x=snappedf(hit.x,.05)
        next.z=snappedf(hit.z,.05)
        if origin.holder and not db.file_or_link(origin) and origin.kind not in ["case","basket","usb"]:
            next.packed=true
        if next.get("packed",false):
            title=L10n.text("Drop packed item")
    var note:="Release to drop   ·   Esc cancels" if _practice_drop.is_valid() else "R rotates   ·   Esc cancels"
    return {"kind":"place","target":next.on,"title":title,"note":note,"patch":{"put":[next]}}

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
    var message:String=preview.get("error",preview.get("title",L10n.text("Choose a spot")))
    caption.text=message
    U.font_color(caption,&"carry.unavailable" if bad else U.WHITE)
    hint.text=L10n.text("Release to cancel") if bad and not preview.has("note") else preview.get("note","Release to move   ·   Esc cancels")
    var ghost:bool=preview.get("kind","")=="place"
    # Pocket previews write depth so the floor grid stops behind their surfaces.
    if ghost:app.builder._set_ghost(preview.patch.put,not bad,origin.holder in ["bag",db.UNNUMBERED_POCKETS])
    app.builder.ghosts.visible=ghost
    stage.interest=preview.get("target","")
    var bounds:=_receiver(preview.get("target",""))
    receiver.track(bounds if not bad and not ghost else Rect2())
    _position_card(bounds)

func _receiver(target:String)->Rect2:
    var slot:=_quick_at(pointer)
    if slot>=0:return ui.quick_slot(slot).get_global_rect().grow(5.)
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
        app.toast(L10n.text("Drop cancelled. The destination changed."),"help")
        return
    var practice_drop:=_practice_drop
    cancel()
    if plan.has("error"):
        app.toast(plan.error,"help")
        return
    if plan.kind=="screen":
        # The item stays where it is; the screen only shows it.
        var shown:Dictionary=app.screen_drop(at,{"item":id},true)
        if shown.has("error"):app.toast(shown.error,"help")
        else:app.sound.cue("drop")
        return
    if practice_drop.is_valid():
        practice_drop.call(plan.patch.put[0])
        app.sound.cue("drop")
        return
    var into:String=plan.target
    var point:=Vector2.INF
    if plan.kind=="place":
        # Items already carried can land on the previewed floor at release.
        # Walking to the spot could put the player inside a valid footprint.
        if not into and db.stored(id):
            _commit(id,plan,had_overlay)
            return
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
    var error:String=db.change(plan.patch,true,false,false,{"direct":true})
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
        if db.native.in_reach(db.area,db.player,id,Vector2.ZERO):
            stage.player.gesture(gesture,stage.boxes.get(id,{}).get("center",Vector3.INF))
    var where:String="Pockets" if target=="bag" else (db.title(target) if target else db.title(db.area))
    if action=="slot":where="Slot "+str(int(plan.index)+1)
    if action=="place" and db.objects[id].get("packed",false):where="Click to build"
    app.toast(db.title(id)+"   ·   "+where+L10n.text("   ·   Ctrl + Z"),"check")

func _history(back:bool)->bool:
    var stack:Array=db.undo_stack if back else db.redo_stack
    var i:int=db.history_index(back,db.area)
    if i<0 or not stack[i][3].get("direct",false):return false
    var despawn:bool=stack[i][3].get("despawn",false)
    var error:String=db.undo(back,db.area)
    if error:app.toast(error,"help")
    else:
        db.remember()
        app.sound.cue("drop" if back else "pickup")
        if despawn:app.toast(L10n.text("Restored   ·   Ctrl + Y to redo") if back else L10n.text("Despawned"),"check")
        else:app.toast(L10n.text("Move undone   ·   Ctrl + Y to redo") if back else L10n.text("Move restored"),"check")
    return true

