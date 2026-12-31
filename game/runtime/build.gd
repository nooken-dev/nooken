extends Node
## A placement preview and a committed action share a single Rust transaction.
## Coordinates are never inferred from the final mouse-up after a drag.
const Props=preload("res://world/props.gd")
const GRID=preload("res://assets/shaders/plan.gdshader")
const Homes=preload("res://runtime/project_home.gd")
const Config=preload("res://config/game_config.gd")
const WallSnap=preload("res://runtime/wall_snap.gd")
const SETS={"project_home":"Project home","station":"Workstation","atelier":"Print shop","screening":"Movie night"}
const STEPS=[.5,.25,.05]
const STYLES=["Harbour","Apricot","Ink","Wisteria","Tide","Sunflower"]
var app
var db
var stage
var lines:=MeshInstance3D.new()
var ghosts:=Node3D.new()
var mode:="select"
var kind:=""
var section:="Homes"
var tint:=0
var angle:=0.
var lift:=0.
var step_index:=1
var _grid_steps:=STEPS.duplicate()
var _guide_spacing:=.25
var _fine_spacing:=.01
var _snap_changed:=false
var _walls:=WallSnap.new()
var _wall_reach:=.45
var _wall_pose:Dictionary={}
var _manual_angle:=false
var selected:Array=[]
var base:Array=[]
var patch:Dictionary={}
var overlays:=[]
var supports:=[]
var cursor:=Vector2.ZERO
var reason:=""
var fingerprint:=""
var _group_base:=[]
var _group_pose:=[]
var dragging:=false
var start:Vector2i
var cells:Dictionary={}
var last_cell:Vector2i
var stroke_pointer:=Vector2.ZERO
var builder_ui
var placing_from_bag:=false
var only_place:=false
var roof_preview:=false
var turning:=false
var past_point:=Vector2.ZERO
var pointer:=""
var brush_radius:=0
var gesture:=""
var grid_enabled:=true
var home_plan:=0
var plot_index:=-1
var plot_count:=0
var plot_angle:=0.0
var plot_mouse:Variant=null
var plot_center:=Vector2.ZERO
var prefab_width:=2
var prefab_depth:=2
var prefab_roof:=true
var seed:=""
var marquee=preload("res://runtime/marquee.gd").new()
var strokes=preload("res://runtime/strokes.gd").new()
var layouts=preload("res://runtime/layouts.gd").new()
var plan:Dictionary={}
var plan_dye:=-1
var hold_candidate:=false
var drag_move:=false
var drag_start:=Vector2.ZERO
var drag_offset:=Vector2.ZERO
signal refresh
signal feedback(text:String,valid:bool)

func setup(controller):
    app=controller
    db=app.db
    layouts.setup(db)
    strokes.setup(controller)
    marquee.setup(controller)
    stage=app.stage
    db.changed.connect(func(_items,_tiles):
        fingerprint=""
        _walls.invalidate())
    stage.regenerated.connect(_walls.invalidate)
    lines.mesh=PlaneMesh.new()
    lines.material_override=ShaderMaterial.new()
    lines.material_override.shader=GRID
    # The transparent floor grid sorts before the placement footprint.
    lines.material_override.render_priority=-2
    lines.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    lines.visible=false
    stage.add_child(lines)
    stage.add_child(ghosts)
    ghosts.visibility_changed.connect(func():
        if not ghosts.visible:stage.bay.grass.clear_preview())
    lines.position.y=.021
    _configure_grid()
    Config.watch(self,["builder.grid"],_configure_grid)

func _configure_grid() -> void:
    _grid_steps = [Config.number("builder.grid","coarse_spacing",.5,.01,2.),
        Config.number("builder.grid","normal_spacing",.25,.01,2.),Config.number("builder.grid","fine_spacing",.05,.01,2.)]
    _guide_spacing = Config.number("builder.grid","minimum_guide_spacing",.25,.05,2.)
    _fine_spacing = Config.number("builder.grid","shift_spacing",.01,.005,2.)
    _wall_reach = Config.number("builder.grid","wall_snap_distance",.45,0.,2.)
    fingerprint = ""
    if stage.editing: set_grid()
    elif lines.visible: set_carry_grid(true)

func reset_camera(selected := false) -> void:
    if selected:
        stage.plan_zoom = stage.clamp_zoom(Config.number("builder.camera","selection_distance",8.2),stage.BUILDER_CAMERA)
        stage.plan_pitch = Config.number("builder.camera","selection_pitch",44.,18.,83.)
    else:
        stage.plan_zoom = stage.clamp_zoom(Config.number("builder.camera","distance",13.8),stage.BUILDER_CAMERA)
        stage.plan_pitch = Config.number("builder.camera","pitch",52.,18.,83.)

func enter(id:="",pick_kind:="",place_only:=false,options:Dictionary={}):
    stage.stand()
    only_place=place_only
    stage.editing=true
    stage.plan_center=db.player
    reset_camera(not id.is_empty())
    stage.hide_roofs=true
    stage.velocity=Vector2.ZERO
    stage.plan_center-=Vector2.DOWN.rotated(-stage.yaw)*.05
    step_index=clampi(Config.preferred(db.settings,"preferences.builder","snap",1),0,STEPS.size()-1)
    _snap_changed=false
    set_grid(false)
    reset(false)
    if id and db.objects.has(id):
        var item:Dictionary=db.objects[id]
        if item.get("packed",false) and not item.holder:stage.plan_center=Vector2(item.x,item.z)
        selected=db.group_ids(id)
        moving()
    elif pick_kind:
        if db.catalog.has(pick_kind):section=db.catalog[pick_kind].get("section",section)
        if pick_kind in SETS:
            section="Homes" if pick_kind=="project_home" else ("Media" if pick_kind=="screening" else "Studio")
            if pick_kind=="project_home":home_plan=clampi(int(options.get("home_plan",0)),0,2)
            tint=int(db.project().get("style",1 if db.active=="paper" else 0))
        if options.has("style"):tint=clampi(int(options.style),0,5)
        choose(pick_kind)
    refresh.emit()

func leave():
    only_place=false
    reset(false)
    _draw_grid(false,grid_spacing())
    stage.hide_roofs=false
    stage.editing=false
    if _snap_changed: db.settings.snap=step_index
    db.remember()

# Pickup immediately hides this same selection again. Share its ordered
# mounts within that call, then query the current save on the next reset.
func _unghost() -> Dictionary:
    ghosts.hide()
    strokes.clear()
    marquee.clear()
    stage.carried_by_builder.clear()
    for child in ghosts.get_children():child.free()
    var mounts: Dictionary = db.mounted_by_support(selected)
    for id in selected:
        if stage.nodes.has(id):stage.nodes[id].visible=true
        for child: Dictionary in mounts[id]:
            if stage.nodes.has(child.id):stage.nodes[child.id].visible=true
    overlays.clear()
    supports.clear()
    patch.clear()
    _wall_pose.clear()
    _group_base.clear()
    _group_pose.clear()
    fingerprint=""
    if dragging or mode in ["room","brush","scrub"]:stage.ground.rebuild(db)
    dragging=false
    reason=""
    cells.clear()
    return mounts

func has_gesture()->bool:
    return hold_candidate or dragging or drag_move or strokes.active or marquee.active

func reset(redraw:=true):
    # A one-item placement has no parent palette. Reset goes back to play.
    if redraw and only_place and app.mode=="build":
        app.close_all()
        return
    _unghost()
    plan={}
    plan_dye=-1
    plot_index=-1
    plot_count=0
    plot_mouse=null
    hold_candidate=false
    drag_move=false
    drag_offset=Vector2.ZERO
    mode="select"
    selected.clear()
    base.clear()
    angle=0.
    _manual_angle=false
    lift=0.
    kind=""
    pointer=""
    placing_from_bag=false
    if redraw:refresh.emit()

func reuse(layout:Dictionary):
    if not layouts.available(layout):
        app.toast(L10n.text("Some pieces in this layout aren’t available here."),"home")
        return
    reset(false)
    kind="layout"
    mode="place"
    seed=db.native.uid()
    plan=layout
    section=layout.get("section","Sets")
    tint=int(plan.style)
    refresh.emit()

func copy_selection(save:=false):
    if mode!="select":return
    if not selected:app.toast(L10n.text("Select the furniture to copy."),"move");return
    var layout:Dictionary=layouts.from_selection(selected)
    if layout.has("error"):app.toast(layout.error,"help");return
    if save:
        app.args={"restore":context()}
        app.open("name_layout",{"plan":layout})
    elif layout.pieces.size()==1:
        # A single item can be copied onto any free surface.
        var part:Dictionary=layout.pieces[0]
        tint=int(part.style)
        choose(part.kind)
        base=layouts.create(layout,seed,Vector2.ZERO,0.).put
        angle=float(base[0].yaw)
        lift=float(base[0].y) if db.catalog[part.kind].get("small",false) else 0.
    else:reuse(layout)

func context()->Dictionary:
    return {"center":stage.plan_center,"zoom":stage.plan_zoom,"pitch":stage.plan_pitch,"selected":selected.duplicate(),"section":section,
        "area":db.area,"orbit":stage.orbit,"cutaway":stage.hide_roofs}

# The map and item inspectors temporarily leave Build. Keep only the intended
# tool and transform. Never apply a saved ghost or an unfinished drag.
func suspended()->Dictionary:
    var data:=context()
    data.tool=mode
    data.kind=kind
    data.angle=angle
    data.manual_angle=_manual_angle
    data.lift=lift
    data.tint=tint
    if kind=="project_home":data.home_plan=home_plan
    if plan:
        data.plan=plan
        data.dye=plan_dye
    return {"restore":data,"only":only_place}

func restore(data:Dictionary):
    if data.get("area",db.area)!=db.area:return
    if data.has("center"):stage.plan_center=data.center
    stage.orbit=data.get("orbit",stage.orbit)
    stage.hide_roofs=data.get("cutaway",stage.hide_roofs)
    stage.plan_zoom=stage.clamp_zoom(data.get("zoom",stage.plan_zoom),stage.BUILDER_CAMERA)
    stage.plan_pitch=data.get("pitch",stage.plan_pitch)
    section=data.get("section",section)
    var selected_tool:String=data.get("tool","select")
    var desired:String=data.get("kind","")
    if data.has("tint"):tint=data.tint
    if data.has("home_plan"):home_plan=int(data.home_plan)
    if data.has("plan") and desired=="layout":
        reuse(data.plan)
        plan_dye=data.dye
    elif selected_tool in ["erase","lift","scrub","paint"]:
        choose(selected_tool)
    elif selected_tool in ["place","room","brush"] and (db.catalog.has(desired) or desired in SETS or desired=="room"):
        choose(desired)
    for id in data.get("selected",[]):
        if db.item_available(id) and not selected.has(id):
            var item:Dictionary=db.objects[id]
            if (item.area==db.area and not item.holder) or (only_place and item.holder):selected.append(id)
    if selected_tool=="move" and selected:moving()
    if data.has("angle"):
        angle=data.angle
        _manual_angle=data.get("manual_angle",false)
        lift=data.lift
        tint=data.tint
    refresh.emit()

func find_plot(automatic:=false):
    if kind!="project_home" or mode!="place":return
    var lots:PackedVector2Array=db.native.home_plots(db.area,db.player,angle)
    if not is_equal_approx(plot_angle,angle):plot_index=-1
    plot_angle=angle
    plot_count=lots.size()
    if lots.is_empty():
        plot_index=-1
        if not automatic:app.toast(L10n.text("No open plots found. Place it by hand or try another island."),"home")
    else:
        plot_index=posmod(plot_index+1,lots.size())
        plot_center=lots[plot_index]
        stage.plan_center=plot_center
        stage.plan_zoom=stage.clamp_zoom(18.3,stage.BUILDER_CAMERA)
        stage.plan_pitch=40.
        plot_mouse=app.get_viewport().get_mouse_position()
    fingerprint=""
    if not automatic:refresh.emit()

func place_center():
    if kind!="project_home" or mode!="place":return
    down(app.get_viewport().get_mouse_position(),true)

func cycle_home(step:int):
    home_plan=posmod(home_plan+step,Homes.LABELS.size())
    fingerprint=""
    refresh.emit()

func choose(which:String):
    if only_place:return
    if which=="project_home" and not db.outdoors(db.area):
        app.toast(L10n.text("Step outside to build a project home."),"home")
        return
    if which not in SETS and which not in ["select","erase","lift","paint","scrub","room"] and not db.build_kind_enabled(which):
        app.toast(L10n.text("This piece isn’t available here."),"build")
        return
    reset(false)
    seed=db.native.uid()
    kind=which
    if kind in ["select","erase","lift","paint","scrub"]:
        mode=kind
        kind=""
    elif kind=="room":
        mode="room"
    elif kind in SETS:
        mode="place"
        if kind=="project_home":find_plot(true)
    elif db.catalog[kind].get("paint",false):
        mode="brush"
    else:
        mode="place"
        var o:Dictionary=db.create(kind,seed,Vector2.ZERO,0.,tint)
        if kind=="computer":
            o.project=db.active
        if kind=="link":o.url="https://duckduckgo.com/"
        base=[o]
    refresh.emit()

func shared_objects_changed(kinds: Array[String]) -> void:
    if mode == "place" and kind in kinds:
        if not db.build_kind_enabled(kind):
            reset()
        elif base.size() == 1:
            base[0].shared_size = db.catalog[kind].size.duplicate()
            base[0].name = db.catalog[kind].name
    elif kind == "layout" and not layouts.available(plan):
        reset()
    ghosts.set_meta("signature", "")
    refresh.emit()

func select_all() -> void:
    if only_place or app.args.get("tutorial_piece",false):return
    reset(false)
    selected=marquee.normalized(stage.nodes.keys())
    refresh.emit()

func selection_finishes() -> Array[Dictionary]:
    var roots := {}
    for id: String in selected: roots[id] = true
    var pieces: Array[Dictionary] = []
    for id: String in stage.nodes:
        var item: Dictionary = db.objects[id]
        # Selecting a support includes the placed pieces mounted on it.
        if not (roots.has(id) or roots.has(item.on)): continue
        if item.get("packed",false) or db.file_or_link(item) or item.kind.begins_with(db.SharedObjects.PREFIX): continue
        pieces.append(item)
    return pieces

func repaint_selection(finish: int) -> void:
    if mode != "select" or only_place or finish < 0 or finish >= STYLES.size(): return
    var edits: Array[Dictionary] = []
    for piece in selection_finishes():
        if int(piece.style) == finish: continue
        var edit := piece.duplicate(true)
        edit.style = finish
        edits.append(edit)
    if not edits.is_empty() and commit({"put":edits}): refresh.emit()

func moving():
    if not selected:return
    selected=marquee.normalized(selected)
    for id in selected:
        if not db.item_available(id) or (db.catalog[db.objects[id].kind].get("yard",false) and not db.outdoors(db.area)):
            reset()
            app.toast(L10n.text("This selection can’t be placed here."),"build")
            return
    var mounts := _unghost()
    base.clear()
    for id in selected:
        if not db.objects.has(id):continue
        var entry:Dictionary=db.objects[id].duplicate(true)
        if entry.on:
            var t:Transform3D=db.world_transform(entry)
            entry.yaw=t.basis.get_euler().y
            entry.x=t.origin.x
            entry.z=t.origin.z
        base.append(entry)
        if stage.nodes.has(id):
            stage.nodes[id].visible=false
            stage.carried_by_builder[id]=true
        for child: Dictionary in mounts[id]:
            if stage.nodes.has(child.id):
                stage.nodes[child.id].visible=false
                stage.carried_by_builder[child.id]=true
    if base.is_empty():reset();return
    mode="move"
    kind=base[0].kind
    tint=int(base[0].style)
    placing_from_bag=not base[0].holder.is_empty()
    angle=float(base[0].yaw)
    _manual_angle=false
    if not base[0].on and not db.catalog[kind].get("roof",false) and not db.catalog[kind].get("wall",false):lift=base[0].y
    refresh.emit()

func placement_angle() -> float:
    return _wall_pose.get("yaw",angle)

func rotate(fine:=false,sign_dir:=1.):
    if not kind:return
    var regular:bool=kind=="room" or (kind=="layout" and plan.get("structure",false)) or db.catalog.get(kind,{}).get("segment",false) or db.catalog.get(kind,{}).get("roof",false)
    var step := Config.number("builder.grid","fine_rotation_degrees",15.,1.,90.) if fine and not regular else 90.
    angle=wrapf(placement_angle()+deg_to_rad(step)*sign_dir,-PI,PI)
    _manual_angle=true
    _wall_pose={}
    fingerprint=""
    refresh.emit()

func tint_to(n:int):
    if kind=="layout":plan_dye=n
    tint=n
    fingerprint=""
    refresh.emit()

func raise_by(step:float):
    if not db.catalog.has(kind):return
    if mode=="move" and base.size()>1:
        app.toast(L10n.text("Adjust the height of one piece at a time."),"up")
        return
    var spec:Dictionary=db.catalog[kind]
    if spec.get("wall",false) or spec.get("small",false):lift=clampf(lift+step,0.,3.)
    else:app.toast(L10n.text("Small props can be raised or placed on a tabletop."),"up")
    fingerprint=""

func cycle_grid():
    step_index=(step_index+1)%STEPS.size()
    _snap_changed=true
    grid_enabled=true
    set_grid()

func snap_spacing() -> float:
    return _grid_steps[step_index]

func fine_spacing() -> float:
    return _fine_spacing

func grid_spacing()->float:
    # Five-centimeter lines shimmer at normal zoom. Keep a quarter-meter
    # guide in fine mode while the actual snap stays at five centimeters.
    return maxf(_guide_spacing,snap_spacing())

func set_grid(redraw:=true):
    _draw_grid(stage.editing and grid_enabled,grid_spacing())
    if redraw:refresh.emit()

func set_carry_grid(active:bool):
    if not stage.editing:_draw_grid(active,_guide_spacing)

func _draw_grid(active:bool,spacing:float):
    if stage.surface:
        stage.surface.grid(active,spacing)
        lines.visible=false
        return
    if active:
        var size:Vector2=db.dimensions(db.area)*2.
        lines.mesh.size=size
        lines.material_override.set_shader_parameter("full_size",size)
        lines.material_override.set_shader_parameter("spacing",spacing)
    lines.visible=active

func cycle_roofs():
    stage.hide_roofs=not stage.hide_roofs
    refresh.emit()

func snap(p:Vector2,k:String,rot:float,fine:bool)->Vector2:
    var descriptor:Dictionary=db.catalog.get(k,{})
    if descriptor.get("segment",false):
        var local=p.rotated(rot)
        local=Vector2(snappedf(local.x-1.,2.)+1.,snappedf(local.y,2.))
        return local.rotated(-rot).snapped(Vector2.ONE*.001)
    if descriptor.get("roof",false) or k=="room":
        var shift:=Vector2.ONE if k!="room" else Vector2(float(prefab_width%2),float(prefab_depth%2)).rotated(-rot).abs().round()
        return (p-shift).snapped(Vector2.ONE*2.)+shift
    return p.snapped(Vector2.ONE*(fine_spacing() if fine else snap_spacing()))

func _surface(mouse:Vector2,desc:Dictionary,entry:Dictionary)->String:
    var wall:bool=desc.get("wall",false)
    if not wall and not desc.get("small",false):return ""
    var id:String=stage.pick(mouse,"mount",selected)
    if not id:
        if wall:return _perimeter(mouse,desc,entry)
        return ""
    var item:Dictionary=db.objects[id]
    if wall and item.kind!="wall":return L10n.text("Aim at a visible wall panel.")
    if not wall and not db.catalog[item.kind].get("surface",false):
        return L10n.text("Choose a clear tabletop, shelf or spot on the ground.")
    var support:Transform3D=stage.nodes[id].global_transform if stage.surface else db.world_transform(item)
    var size:Array=db.catalog[item.kind].size
    entry.on=id
    if wall:
        var camera:Camera3D=stage.camera
        var pivot=support.affine_inverse()
        var eye=pivot*camera.project_ray_origin(mouse)
        var side=signf(eye.z)
        var hit=Plane(Vector3.BACK,side*.131).intersects_ray(eye,pivot.basis*camera.project_ray_normal(mouse))
        if hit==null:return L10n.text("Choose a wall face.")
        var freedom:float=(size[0]-desc.size[0])*.5
        entry.x=clampf(snappedf(hit.x,.05),-freedom,freedom)
        entry.z=.131*side
        entry.y=clampf(snappedf(hit.y-desc.size[2]*.5,.05)+lift,.44,size[2]-desc.size[2]-.05)
        entry.yaw=0. if side>0 else PI
    else:
        return preload("res://runtime/tabletop.gd").locate(stage,mouse,desc,support,size,item.yaw,angle,entry)
    return ""

func _perimeter(mouse:Vector2,desc:Dictionary,entry:Dictionary)->String:
    if db.outdoors(db.area):return L10n.text("Move the pointer over a wall panel.")
    var camera:Camera3D=stage.camera
    var origin:=camera.project_ray_origin(mouse)
    var ray:=camera.project_ray_normal(mouse)
    var limit:float=2.64
    var closest:=INF
    var target:Node3D
    var spot:Vector3
    for part:Node3D in stage.room_shell.get_children():
        if not part.has_meta("section") or not part.visible:continue
        var local=part.transform.orthonormalized().affine_inverse()
        var eye:Vector3=local*origin
        if eye.z<.13:continue
        var hit=Plane(Vector3.BACK,.131).intersects_ray(eye,local.basis*ray)
        if hit==null or absf(hit.x)>absf(part.scale.x)+.015 or hit.y<-.05 or hit.y>limit+.03:continue
        var depth=eye.distance_to(hit)
        if depth<closest:
            closest=depth
            spot=hit
            target=part
    if not target:return L10n.text("Aim at a room wall. Orbit to see the other side.")
    if target.get_meta("section")!="wall":return L10n.text("Leave the windows and entrance clear.")
    var free:float=absf(target.scale.x)-desc.size[0]*.5-.027
    if free<0.:return L10n.text("This piece needs a wider wall.")
    spot.x=clampf(snappedf(spot.x,.05),-free,free)
    spot.y=clampf(snappedf(spot.y-desc.size[2]*.5,.05)+lift,.44,limit-desc.size[2]-.05)
    var dest:Vector3=target.transform.orthonormalized()*spot
    entry.merge({"on":"","x":dest.x,"z":dest.z,"y":dest.y,"yaw":target.rotation.y},true)
    return ""

func tabletop_set()->bool:
    if mode!="move" or base.size()<2:return false
    for part:Dictionary in base:
        if not db.catalog[part.kind].get("small",false) or part.on!=base[0].on or not is_equal_approx(part.y,base[0].y):return false
    return true

# Project one anchor onto the table. The rest follow in the support's
# coordinate system so rotation and spacing survive even on a turned rack.
# Validate the arrangement together, without clamping pieces onto each other.
func _set_on_surface(mouse:Vector2,items:Array):
    var anchor:Dictionary=items[0]
    reason=_surface(mouse,db.catalog[anchor.kind],anchor)
    if reason or not anchor.on:return
    var turn:float=anchor.yaw-base[0].yaw
    var origin:=Vector2(base[0].x,base[0].z)
    for i in range(1,items.size()):
        var part:Dictionary=base[i]
        var offset:=(Vector2(part.x,part.z)-origin).rotated(-turn)
        items[i].merge({"on":anchor.on,"x":anchor.x+offset.x,"z":anchor.z+offset.y,
            "y":anchor.y,"yaw":part.yaw+turn},true)

func placement(p:Vector2,mouse:Variant=null,fine:=false) -> Dictionary:
    _wall_pose={}
    var primary=snap(p,kind,angle,fine)
    if mode=="room":return room_plan(primary)
    if mode=="place" and (kind=="roof" or db.catalog.get(kind,{}).get("segment",false)):
        return strokes.candidate(self,p,mouse)
    if kind=="project_home":return {"put":[Homes.outside(db,seed,primary,angle,tint,home_plan)]}
    if kind in SETS:return station_plan(primary)
    if kind=="layout":return layouts.create(plan,seed,primary,angle,plan_dye)
    var items:=[]
    if not base:return {}
    var free:=Input.is_key_pressed(KEY_ALT)
    var original:Vector2=Vector2(base[0].x,base[0].z)
    var turn:float=angle-base[0].yaw
    for initial:Dictionary in base:
        var o:=initial.duplicate(true)
        o.erase("packed")
        var desc:Dictionary=db.catalog[o.kind]
        var world=primary+(Vector2(o.x,o.z)-original).rotated(-turn)
        o.merge({"area":db.area,"on":"","holder":"","slot":0,"yaw":o.yaw+turn,"x":world.x,"z":world.y},true)
        if base.size()==1:
            o.y=2.64 if desc.get("roof",false) else lift
            if mouse!=null and (not free or desc.get("wall",false)):
                reason=_surface(mouse,desc,o)
                if not _manual_angle and is_zero_approx(o.y) and WallSnap.eligible(desc):
                    _wall_pose=_walls.pose(stage,p,db.item_spec(o).size,fine_spacing() if fine else snap_spacing(),_wall_reach)
                    o.merge(_wall_pose,true)
            o.style=tint
        elif initial.on and desc.get("small",false):
            # A shelf's local elevation no longer applies off its support.
            o.y=0.
        items.append(o)
    if mouse!=null and tabletop_set() and not free:
        _set_on_surface(mouse,items)
    return {"put":items}

func station_plan(at:Vector2)->Dictionary:
    var set_up=preload("res://runtime/seed.gd").new()
    set_up.db=db
    set_up.where=db.area
    match kind:
        "station":set_up.station(seed,at.x,at.y,angle,tint,db.active)
        "atelier":
            var table=set_up.add(seed,"desk",at.x,at.y,angle,tint)
            var side_pos=at+Vector2(2.2,0.).rotated(-angle)
            var side=set_up.add(seed+"_table","table",side_pos.x,side_pos.y,angle,tint)
            set_up.top(seed+"_tray","sorter",table,-.61,0.,0.,tint,{"routes":{"photo":seed+"_press","code":seed+"_nas","model":seed+"_nas","paper":seed+"_nas"},"automatic":true})
            set_up.top(seed+"_press","plotter",table,.58,0.,0.,tint)
            set_up.top(seed+"_nas","nas",side,0.,0.,0.,tint)
        "screening":
            set_up.add(seed,"tv",at.x,at.y,angle,tint)
            for entry in [["_sofa","sofa",0.,2.73,PI],["_table","table",-1.98,.38,.16],["_rug","rug",0.,1.58,0.],["_box","case",1.76,.17,-.12]]:
                var pos=at+Vector2(entry[2],entry[3]).rotated(-angle)
                var obj=set_up.add(seed+entry[0],entry[1],pos.x,pos.y,angle+entry[4],tint)
                if entry[1]=="table":set_up.top(seed+"_record","radio",obj,0.,0.,.18,tint)
    # Each set moves as a group. Accessories stay mounted and individually usable.
    for item in set_up.items:
        if not item.on:item.group=seed
    return {"put":set_up.items}

func room_plan(at:Vector2)->Dictionary:
    var items:=[]
    var paths:={}
    var n:=0
    var width=prefab_width
    var depth=prefab_depth
    for i in range(width):
        var x=1-width+i*2
        for sign_dir in [-1,1]:
            var pos=at+Vector2(x,depth*sign_dir).rotated(-angle)
            var name:="door" if sign_dir>0 and i==width/2 else ("wall" if i%2==0 and sign_dir<0 else "window")
            var o:Dictionary=db.create(name,seed+"_"+str(n),pos,angle+(PI if sign_dir<0 else 0.),tint)
            items.append(o);n+=1
        for j in range(depth):
            var z=1-depth+j*2
            var pos=at+Vector2(x,z).rotated(-angle)
            if db.outdoors(db.area) and prefab_roof:
                items.append(db.create("roof",seed+"_"+str(n),pos,angle,tint))
                n+=1
            for dx in [-1,0]:
                for dz in [-1,0]:paths["%s:%d:%d"%[db.area,roundi(pos.x)+dx,roundi(pos.y)+dz]]={"kind":"floor","style":tint}
    for j in range(depth):
        var z=1-depth+j*2
        for sign_dir in [-1,1]:
            var pos=at+Vector2(width*sign_dir,z).rotated(-angle)
            var side:="wall" if j%2==1 else "window"
            items.append(db.create(side,seed+"_"+str(n),pos,angle+PI*.5*sign_dir,tint));n+=1
    return {"put":items,"tiles":paths}

func _ghost_meshes(objects:Array,opaque:bool):
    for c in ghosts.get_children():c.free()
    overlays.clear()
    supports.clear()
    var surfaces := []
    var contents := Props.PreviewContents.new()
    for item: Dictionary in objects:
        if item.get("packed", false): continue
        contents.ids.append(item.id)
        if db.catalog[item.kind].get("surface", false) or item.kind == "wall": surfaces.append(item.id)
    var mounts: Dictionary = db.mounted_by_support(surfaces)
    for children: Array in mounts.values():
        for child: Dictionary in children: contents.ids.append(child.id)
    for o:Dictionary in objects:
        var holder=Node3D.new()
        ghosts.add_child(holder)
        var packed:bool=o.get("packed",false)
        var dims:Array=db.PACKED_PROP.size if packed else db.item_spec(o).size
        var node:=Props.parcel(dims) if packed else Props.make_item(db,o)
        holder.add_child(node)
        if not packed and o.kind!="roof":Props.update_model(db,node,o,contents)
        if mounts.has(o.id):
            for child:Dictionary in mounts[o.id]:
                var sub:=Props.make_item(db,child)
                sub.transform=Transform3D(Basis(Vector3.UP,child.yaw),Vector3(child.x,child.y,child.z))
                Props.update_model(db,sub,child,contents)
                holder.add_child(sub)
        var footprint:=MeshInstance3D.new()
        footprint.mesh=PlaneMesh.new()
        footprint.mesh.size=Vector2(dims[0],dims[1])+Vector2.ONE*.091
        footprint.material_override=ShaderMaterial.new()
        footprint.material_override.shader=GRID
        footprint.material_override.set_shader_parameter("stamp",true)
        footprint.material_override.set_shader_parameter("full_size",footprint.mesh.size)
        footprint.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        holder.add_child(footprint)
        footprint.position.y=.021
        if not opaque:Props.alpha(node,.22 if o.kind!="roof" else .44)
        overlays.append(footprint)
        supports.append(holder)

func _set_ghost(items:Array,valid:bool,opaque:=false):
    var signature:=str(opaque)
    for o in items:signature+=o.id+"-"+o.kind+"-"+str(o.style)+"-"+str(o.get("packed",false))+";"
    if supports.size()!=items.size() or signature!=ghosts.get_meta("signature",""):
        _ghost_meshes(items,opaque)
        ghosts.set_meta("signature",signature)
    var poses:Dictionary={}
    var grounded:Array[MeshInstance3D]=[]
    for i in items.size():
        var o:Dictionary=items[i]
        var t:Transform3D
        if o.on and poses.has(o.on):
            t=poses[o.on]*Transform3D(Basis(Vector3.UP,o.yaw),Vector3(o.x,o.y,o.z))
        else:t=db.world_transform(o)
        poses[o.id]=t
        if stage.bay.visible and not o.on and is_zero_approx(t.origin.y):
            grounded.append(overlays[i])
        t.origin.y+=.023
        if stage.surface:
            var anchor:Transform3D=poses.get(o.on,t)
            if o.on and not poses.has(o.on):anchor=db.world_transform(db.objects[o.on])
            t=stage.table.transform*stage.surface.frame(anchor.origin)*t
        supports[i].transform=t
        overlays[i].material_override.set_shader_parameter("ink",Color("73ffce") if valid else Color("ff4238"))
    stage.bay.grass.preview(grounded)

func motion(mouse:Vector2,over_ui:=false):
    if marquee.active:
        marquee.drag(mouse)
        return
    # A pointer beyond the window can still project onto an invisible plot.
    if not dragging and not get_viewport().get_visible_rect().has_point(mouse):
        over_ui=true
    if plot_mouse!=null and not over_ui and mouse.distance_to(plot_mouse)>5.:
        plot_mouse=null
    # Keep the preview in view while picking a finish or choosing a different
    # plan. The card's build button always places the centered preview.
    var centered:bool=kind=="project_home" and (over_ui or plot_mouse!=null)
    var hit=Vector3(stage.plan_center.x,0.,stage.plan_center.y) if centered else stage.point(mouse)
    if centered:over_ui=false
    ghosts.visible=hit!=null and not over_ui
    if not ghosts.visible:
        pointer=""
        if strokes.hidden:strokes.restore()
        # Restore the floor and neutral tool instructions once on leaving
        # the canvas. Re-entering the same snap point must revalidate it.
        if patch or reason:
            if patch.has("tiles"):stage.ground.rebuild(db)
            patch={}
            fingerprint=""
            reason=""
            feedback.emit("",true)
        return
    cursor=Vector2(hit.x,hit.z)+drag_offset
    if mode in ["select","paint","erase","lift"]:
        pointer=stage.pick(mouse)
        return
    if mode in ["brush","scrub"]:
        var cell=Vector2i(floori(cursor.x),floori(cursor.y))
        if dragging:
            stroke_pointer=mouse
            _paint_line(cell)
        else:
            var tile={"kind":kind if kind else "path","style":tint}
            var next:Dictionary={"tiles":{}}
            var extent=Vector2i(db.dimensions(db.area))
            for x in range(maxi(cell.x-brush_radius,-extent.x),mini(cell.x+brush_radius+1,extent.x)):
                for y in range(maxi(cell.y-brush_radius,-extent.y),mini(cell.y+brush_radius+1,extent.y)):
                    next.tiles[key(Vector2i(x,y))]=null if mode=="scrub" else tile
            if next!=patch or fingerprint!=str(db.revision):
                patch=next
                fingerprint=str(db.revision)
                _preview_tiles(patch.tiles,"Drag to paint · Hold Shift for a rectangle")
        return
    var fine:=Input.is_key_pressed(KEY_SHIFT)
    var group:=mode=="move" and base.size()>1 and not tabletop_set()
    var code:=""
    if group:
        # Only tabletop groups need a second, mouse-dependent surface hit.
        # Compare the entire held selection, including edits to nested records.
        code="move:"+str(db.revision)
        var pose:=[db.area,kind,angle,snap(cursor,kind,angle,fine)]
        if _group_base!=base:
            _group_base=base.duplicate(true)
        elif fingerprint==code and _group_pose==pose:
            return
        _group_pose=pose
    var saved_reason:=reason
    reason=""
    var candidate=placement(cursor,mouse,fine)
    if not group:
        code=str(db.revision)+reason+("center" if centered else "")+str(not _wall_pose.is_empty())+JSON.stringify(candidate)
    if fingerprint==code and (not group or candidate==patch):
        reason=saved_reason
        return
    fingerprint=code
    patch=candidate
    if not reason:reason=db.change(patch,false,true)
    strokes.cover()
    _set_ghost(patch.get("put",[]),reason.is_empty())
    if kind=="room":stage.ground.rebuild(db,patch.tiles)
    var note:="Click to place"
    if kind in SETS:note=(Homes.LABELS[home_plan] if kind=="project_home" else SETS[kind])+"   ·   "+db.project().name.left(31)
    if kind=="project_home":
        note="Click to place"
        if centered:
            note="Center of view"
            if plot_index>=0 and stage.plan_center.is_equal_approx(plot_center) and is_equal_approx(plot_angle,angle):
                note="Plot %d of %d"%[plot_index+1,plot_count]
    if kind=="layout":note=plan.name+"   ·   "+str(plan.pieces.size())+" pieces"
    if strokes.instruction:note=strokes.instruction
    elif _wall_pose:note=L10n.text("Snapped to wall   ·   Hold Alt for free placement")
    elif patch.get("put",[]) and (patch.put.size()==1 or (mode=="move" and patch.put[0].on)):
        var first=patch.put[0]
        if first.on:
            note="On "+db.title(first.on)
            if db.spec(first.on).has("shelves"):note=preload("res://runtime/display_levels.gd").name_of(db.spec(first.on).shelves,first.y)
        else:note="%s   ·   %.2f, %.2f, %.2f m"%[note,first.x,first.y,first.z]
    feedback.emit(reason if reason else note,reason.is_empty())

func key(cell:Vector2i)->String:
    return "%s:%d:%d"%[db.area,cell.x,cell.y]

func _preview_tiles(tiles:Dictionary,note:String):
    reason=db.change({"tiles":tiles},false,true) if tiles else ""
    stage.ground.rebuild(db,{} if reason else tiles)
    feedback.emit(reason if reason else note,reason.is_empty())

func _brush(at:Vector2i):
    var bounds=Vector2i(db.dimensions(db.area))
    for dx in range(-brush_radius,brush_radius+1):
        for dz in range(-brush_radius,brush_radius+1):
            var cell=at+Vector2i(dx,dz)
            if cell.x< -bounds.x or cell.y< -bounds.y or cell.x>=bounds.x or cell.y>=bounds.y:continue
            cells[key(cell)]=null if mode=="scrub" else {"kind":kind,"style":tint}

func _paint_line(cell:Vector2i):
    if cell==last_cell and cells:return
    if Input.is_key_pressed(KEY_SHIFT):
        cells.clear()
        var size=Vector2i(db.dimensions(db.area))
        var lo=start.min(cell).max(-size)
        var hi=start.max(cell).min(size)
        for x in range(lo.x,hi.x+1):
            for y in range(lo.y,hi.y+1):_brush(Vector2i(x,y))
    else:
        var steps:=mini(80,ceili(Vector2(last_cell-cell).length()))
        for i in range(steps+1):_brush(Vector2i(Vector2(last_cell).lerp(Vector2(cell),float(i)/maxi(1,steps)).round()))
    last_cell=cell
    _preview_tiles(cells,"%d tiles · Release to finish"%cells.size())

func commit(candidate:Dictionary,context:Dictionary={})->bool:
    var issue:String=db.change(candidate,true,false,false,context)
    if issue:
        app.toast(issue,"help")
        app.sound.cue("error")
        return false
    if context.get("despawn",false):
        app.sound.cue("pickup")
        return true
    match kind:
        "fir","bush","cherry_tree","pear_tree","flowers","meadow","sunflowers","rose_arch","tulips","hedge","plant","floor_plant","hanging_vines":
            app.sound.cue("plant")
        "wall","window","arch","door","floor","roof","fence","gate","workbench","desk","table","chair","garden_bench","shelf","display_rack","book_divider":
            app.sound.cue("hammer")
        "stone_lantern","rock","stepping_stones","path","koi_pond":app.sound.cue("masonry")
        _:app.sound.cue("build")
    _gesture_for(candidate.get("put",[]))
    return true

func _gesture_for(changes:Array):
    if not changes or mode not in ["place","move","room","paint"]:return
    # Stroke tools can lay down dozens of panels in one transaction. Give
    # the avatar one nearby target and let faraway placements stay instant.
    var target:=Vector3.INF
    var gesture:=""
    var best:=INF
    for entry:Dictionary in changes:
        if not stage.boxes.has(entry.id):continue
        var box:Dictionary=stage.boxes[entry.id]
        var dist:float=stage.player.position.distance_squared_to(box.center)
        if dist>=best:continue
        best=dist
        target=box.center
        if db.spec(entry.id).get("wall",false):gesture="hang"
        elif only_place:gesture="place"
        elif mode=="move":gesture="move"
        elif entry.kind in ["wall","window","door","arch","fence","gate","hedge"]:gesture="build"
        else:gesture="place"
    if gesture:stage.player.gesture(gesture,target)

func down(mouse:Vector2,centered:=false,modifiers:=0):
    motion(mouse,centered)
    if not ghosts.visible:return
    match mode:
        "brush","scrub":
            dragging=true
            stroke_pointer=mouse
            cells={}
            start=Vector2i(floori(cursor.x),floori(cursor.y))
            last_cell=start
            _paint_line(start)
        "select":
            var id:String=stage.pick(mouse)
            var shift:=bool(modifiers & KEY_MASK_SHIFT)
            var force_box:=bool(modifiers & KEY_MASK_CTRL)
            if not id or shift or force_box:
                marquee.begin(mouse,shift,id if not force_box else "")
                return
            if id not in selected:selected=db.group_ids(id)
            if selected:
                hold_candidate=true
                drag_start=mouse
            selected=marquee.normalized(selected)
            refresh.emit()
        "paint":
            if db.objects.has(pointer):
                var entry:Dictionary=db.objects[pointer].duplicate(true)
                entry.style=tint
                commit({"put":[entry]})
        "erase","lift":
            if pointer:
                selected=db.group_ids(pointer)
                if mode=="lift":store_selected()
                else:erase_selected()
        _:
            if mode=="place" and strokes.accepts(kind):
                strokes.active=true
                strokes.start=cursor
                return
            if not patch or not patch.get("put",[]):return
            if reason:
                app.toast(reason,"help")
                return
            var transaction=Homes.new().furnish(db,patch.put[0],home_plan) if kind=="project_home" else patch
            # The practice parcel uses the normal validated placement preview
            # without inserting temporary furniture into the player's save.
            if app.args.get("practice_chair",false) and app.ui.teaching():
                app.ui.tutorial.placed(patch.put[0])
                app.close_all()
                return
            if not commit(transaction):return
            if app.args.get("tutorial_piece",false):
                app.ui.tutorial.placed(transaction.put[0])
                app.close_all()
            elif kind in SETS or kind=="layout":
                app.toast((plan.name if plan else SETS[kind])+L10n.text(" built for ")+db.project().name,"work")
                reset()
            elif mode=="move":
                if only_place:
                    app.close_all()
                else:reset()
            else:
                var what:=kind
                var prev:=angle
                var level:=lift
                if mode=="room":stage.ground.rebuild(db)
                choose(what)
                angle=prev
                lift=level

func drag(pos:Vector2):
    if not hold_candidate or drag_start.distance_to(pos)<8. or mode!="select" or not selected:return
    hold_candidate=false
    var anchor=stage.point(drag_start)
    if not anchor:return
    moving()
    if not base:return
    drag_move=true
    if not base[0].on and not db.catalog[kind].get("wall",false):
        drag_offset=Vector2(base[0].x-anchor.x,base[0].z-anchor.z)
    motion(pos)

func release(pos:Vector2,blocked:bool):
    hold_candidate=false
    if marquee.active:
        marquee.drag(pos)
        marquee.finish()
        return
    if strokes.active:
        if not blocked:
            motion(pos)
            if reason:app.toast(reason,"help")
            elif patch.get("put",[]):
                strokes.restore()
                if commit(patch):
                    seed=db.native.uid()
                    base=[db.create(kind,seed,Vector2.ZERO,0.,tint)]
                    refresh.emit()
        _unghost()
        return
    if drag_move:
        if not blocked:
            motion(pos)
            if reason:app.toast(reason,"help")
            elif patch.get("put",[]):commit(patch)
        reset()
    elif dragging:
        if not blocked:motion(pos)
        up(blocked)

func up(cancelled:=false):
    if not dragging:return
    dragging=false
    if cancelled:
        ghosts.visible=false
        feedback.emit("",true)
    elif cells:commit({"tiles":cells.duplicate(true)})
    cells.clear()
    patch.clear()
    stage.ground.rebuild(db)

func can_pack()->bool:
    for id in selected:
        var spec:Dictionary=db.spec(id)
        for field in ["room","wall","segment","roof"]:
            if spec.get(field,false):return false
    return true

# Remove can keep tabletop items without a number. The Pocket tool requires
# free numbered slots for the items it packs.
func _pack(roots:Array,include_roots:bool,unnumbered_slot:=-1)->Array:
    var pack=roots.duplicate() if include_roots else []
    for child:Dictionary in db.objects.values():
        if child.on in roots and not child.id in pack:pack.append(child.id)
    var items:=[]
    var slots:Array=db.pocket_bar()
    var n:=0
    for id in pack:
        if not db.objects.has(id):continue
        while n<slots.size() and slots[n]:n+=1
        if unnumbered_slot>=0 and n>=slots.size():
            items.append(db.at_slot(db.objects[id],db.UNNUMBERED_POCKETS,unnumbered_slot))
            unnumbered_slot+=1
            continue
        items.append(db.at_slot(db.objects[id],"bag",n))
        n+=1
    return items

func _unnumbered_end()->int:
    var slot:=0
    for item:Dictionary in db.inside(db.UNNUMBERED_POCKETS):slot=maxi(slot,int(item.slot)+1)
    return slot

func _finish_removal():
    # A Delete can arrive in the middle of a drag or a marquee. Retire
    # the whole gesture so a late release cannot place the old selection.
    if mode in ["move","select"]:
        reset()
    else:
        # Keep the repeatable Pocket and Remove tools active.
        selected.clear()
        refresh.emit()

func store_selected():
    if not can_pack():
        app.toast(L10n.text("Leave walls, roof pieces and buildings in the world."),"home")
        return
    var changes:=_pack(selected,true)
    if changes and commit({"put":changes}):
        if changes.size()>1:app.toast(L10n.text("%d pieces packed, including tabletop items.")%changes.size(),"bag")
        _finish_removal()

func erase_selected():
    if only_place or not selected:return
    if _remove(selected,false):_finish_removal()

func despawn(id:String):
    var item:Dictionary=db.objects.get(id,{})
    if not item or item.holder or db.objects.get(item.on,item).area!=db.area or db.file_or_link(item):return
    _remove([id],true)

func _store_room_contents(rooms:Dictionary,slot:int)->Array:
    if not rooms:return []
    var stored:=[]
    for item:Dictionary in db.objects.values():
        # Keep files and other stored items in their containers. Use the
        # support's area for older mounted pieces with a stale area field.
        if item.holder or not rooms.has(db.objects.get(item.on,item).area):continue
        stored.append(db.at_slot(item,db.UNNUMBERED_POCKETS,slot))
        slot+=1
    return stored

func _remove(ids:Array,direct:bool)->bool:
    var tables:=[]
    var rooms:={}
    for id in ids:
        if not db.objects.has(id):return false
        var spec:Dictionary=db.spec(id)
        if spec.get("file",false):
            app.toast(L10n.text("Put files in your pockets or archive them."),"bag")
            return false
        # Keep Build's existing pack-to-pockets behaviour for plain desks.
        # The object menu removes only the selected piece, never its children.
        if not direct and spec.get("surface",false) and not spec.get("capacity",0) and not spec.has("shelves"):
            tables.append(id)
        if spec.get("room",false):rooms[id]=true
    var flooring:={}
    if rooms:
        for key:String in db.tiles:
            if rooms.has(key.get_slice(":",0)):flooring[key]=null
    # Tabletop items fill free numbered slots first. Append the rest and
    # any room contents after existing unnumbered items.
    var unnumbered_slot:=_unnumbered_end()
    var accessories:=_pack(tables,false,unnumbered_slot) if tables else []
    var overflow:=accessories.filter(func(item):return item.holder==db.UNNUMBERED_POCKETS).size()
    var stored:=_store_room_contents(rooms,unnumbered_slot+overflow)
    var title:String=db.title(ids[0]) if direct else ""
    var edit:={"remove":ids.duplicate(),"put":accessories+stored,"tiles":flooring,"spill":true}
    if not commit(edit,{"direct":true,"despawn":true} if direct else {}):return false
    if direct:
        app.close_all()
        db.remember()
        var contents:=L10n.text("   ·   Contents moved to Pockets") if stored else ""
        app.toast(L10n.text("Despawned ")+title+contents+L10n.text("   ·   Ctrl + Z to undo"),"check")
    elif stored:app.toast(L10n.text("Room contents moved to Pockets."),"bag")
    elif accessories:app.toast(L10n.text("Moved tabletop items to your pockets."),"bag")
    return true

func make_group(group:bool):
    if group and selected.size()<2:
        app.toast(L10n.text("Shift-click another prop to add it to your selection."),"group")
        return
    var id:String=db.native.uid() if group else ""
    var edits:=[]
    for k in selected:
        if not db.objects.has(k):continue
        var o:Dictionary=db.objects[k].duplicate(true)
        o.group=id
        edits.append(o)
    if commit({"put":edits}):refresh.emit()

func history(back:bool):
    if only_place:return
    reset(false)
    var issue:String=db.undo(back,db.area)
    if issue:app.toast(issue,"history")
    else:app.sound.cue("drop")
    refresh.emit()

