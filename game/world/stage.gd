extends Node3D
## The rendered room is a view of the Rust-validated save. Absolute X/Z are
## window-independent. All picking, carrying and assembly use the same poses.
const Config=preload("res://config/game_config.gd")
const Props=preload("res://world/props.gd")
const Cutaway=preload("res://world/cutaway.gd")
const Actor=preload("res://world/people/actor.gd")
const Seating=preload("res://world/seating.gd")
const RADIUS=.366
const Courtesy=preload("res://world/courtesy.gd")
const Passage=preload("res://world/passage.gd")
const Floor=preload("res://world/floor.gd")
const WALKING_CAMERA := "world.camera"
const BUILDER_CAMERA := "builder.camera"
const SNAPSHOT_CAMERA := "photo.camera"
const MIN_ORBIT_ZOOM := 1.
const MAX_ORBIT_ZOOM := 80.
const PROP_QUERY_CELL := 4.
const FURNISHING_WORK_US := 1400
const ORBIT_ZOOM_DEFAULTS := {
    WALKING_CAMERA: Vector2(3.31,21.),
    BUILDER_CAMERA: Vector2(3.4,43.),
    SNAPSHOT_CAMERA: Vector2(3.31,21.),
}

class PropQueryBin:
    var pick_bounds: AABB
    var pick_ids: Array[String] = []
    var nearby_bounds: Rect2
    var nearby_ids: Array[String] = []

class Furnishings:
    var root := Node3D.new()
    var nodes := {}
    var boxes := {}
    var blocks := {}
    var hidden := {}
    var rotating := {}

class ArrivalModels:
    var area: String
    var furnishings := Furnishings.new()
    var root := furnishings.root
    var pending: Array
    var ready: Dictionary[String, Node3D] = {}
    var place_furnishings := false
    var prepare_floor := false
    var floor: Floor
    var prepare_shell: Callable
    var shell: Node3D

var db
var footpath:=preload("res://world/footpath.gd").new()
var flight:=preload("res://world/gust_trip.gd").new()
var vanish:=preload("res://world/vanish.gd").new()
var work_view:Dictionary={}
var screen_view:Dictionary={}
var ecology:=preload("res://world/ecology/ecology.gd").new()
var weather:=preload("res://world/weather/weather.gd").new()
var bay:=preload("res://world/scenery/bay.gd").new()
var light:=preload("res://world/light.gd").new()
var ground:=Floor.new()
var camera:=Camera3D.new()
var player:=Actor.new()
var _furnishings := Furnishings.new()
var table := _furnishings.root
var _arrival_models: ArrivalModels
var _retired_tables: Array[Node3D] = []
# Optional location projection. Saves, walking and interaction distances stay
# in map metres. Render geometry and rays meet in the surface's local frame.
var surface
var travel_director
var ride
var room_shell:=Node3D.new()
## The time of day on show, and whether the current place is lit like the open air.
var shown:=0.
var open_air:=false
var visitors:Dictionary={}
var interactive_characters: Dictionary[String, Dictionary] = {}
var _walking_crowd:=Courtesy.Crowd.new()
var _searches:Dictionary={}
var _lid_tweens:Dictionary={}
var nodes := _furnishings.nodes
var boxes := _furnishings.boxes
var blocks := _furnishings.blocks
var _prop_query_bins: Array[PropQueryBin] = []
var _prop_queries_dirty := true
var hidden := _furnishings.hidden
var _masked_actors:Dictionary={}
var _near_pear:Mesh
var rotating := _furnishings.rotating
var sliding:Dictionary={}
var carried_by_builder:Dictionary={}
var canopies:Array=[]
var cut_faces:Dictionary={}
var hands:Node3D
var held:=""
var velocity:=Vector2.ZERO
var _walk_speed:=2.94
var _run_speed:=5.45
var _acceleration:=28.
var _braking:=39.
var _turn_response:=19.
var _orbit_response:=14.
var _follow_response:=13.
var _focus_height:=1.21
var _focus_lead:=.67
var _distance_blur := true
var _scenery_fade:=.84
var _clear_response:=21.
var _restore_response:=15.
var current_pitch:=31.
var pitch:=31.
var yaw:=0.
var orbit:=0.
# Keep the requested walking distance for persistence. File limits only
# constrain the drawn view until the player explicitly changes the zoom.
var zoom:=10.72
var _zoom_limits:=ORBIT_ZOOM_DEFAULTS.duplicate()
var distance:=10.72
var look:=Vector3.ZERO
var editing:=false
var plan_center:=Vector2.ZERO
var plan_zoom:=13.
var plan_pitch:=54.
var player_action:=""
var sit:=""
# Keep the spot occupied until the standing animation ends.
var _seat_id:=""
var _seat_slot:=0
var _seating:=Seating.new()
## A vehicle the player is driving. Idle unless the player gets into one.
var driving:=preload("res://world/driving.gd").new()
var lid:=""
var clock:=0.
var night:=0.
var hide_roofs:=false
var free_cam:=false
var screen_source:Dictionary={}
var interest:=""
var desk_keyboard:=""
var sound
var underfoot:=preload("res://audio/underfoot.gd").new()
signal regenerated
signal area_changed(previous: String, current: String)
## The walking character changed body. Accessories on the old body are gone.
signal player_changed(actor)

func setup(database) -> void:
    db=database
    regenerated.connect(underfoot.rebuild.bind(self))
    physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
    add_child(camera)
    camera.current=true
    _configure_camera()
    _configure_zoom_limits()
    _configure_movement()
    camera.near=.06
    camera.far=170.
    add_child(light)
    light.setup(camera)
    apply_graphics()
    add_child(bay)
    bay.setup()
    regenerated.connect(_meadow_layout)
    add_child(ground)
    add_child(room_shell)
    add_child(table)
    add_child(vanish)
    add_child(player)
    player.setup()
    player.watch_walls(self)
    player.floor_height=altitude
    player.flat_floor_height=shared_altitude
    Props.shade(player,1.04,.85,.025)
    for name:String in ["otter","auk"]:
        var start:=Vector2(-9.7,3.89) if name=="otter" else Vector2(8.32,-1.47)
        add_visitor(name,name,start)
    db.changed.connect(_update)
    db.contents_dropped.connect(vanish.release_items.bind(nodes))
    orbit=float(db.settings.get("view",0.))
    Props.Garden.configure()
    pitch=float(db.settings.get("pitch",walking_pitch(true)))
    zoom=float(db.settings.get("zoom",walking_zoom(true)))
    if db.outdoors(db.area) and not bay.can_walk(db.player):db.player=Vector2(.16,4.95)
    rebuild()
    add_child(weather)
    weather.setup(self)
    add_child(ecology)
    ecology.setup(self)
    add_child(footpath)
    footpath.setup(self)
    add_child(flight)
    flight.prepare(player)
    snap_view()
    Config.watch(self,["world.movement"],_configure_movement)
    Config.watch(self,[WALKING_CAMERA],_configure_camera)
    Config.watch(self,[WALKING_CAMERA,BUILDER_CAMERA,SNAPSHOT_CAMERA],_configure_zoom_limits)
    Config.watch(self,["world.lighting"],_configure_lighting)
    Config.watch(self,["world.garden"],Props.Garden.configure)

func _meadow_layout() -> void:
    if bay.visible:
        bay.layout(ground.grass_mask,boxes)
        bay.grass.step_at(db.player)

func _configure_movement() -> void:
    _walk_speed=Config.number("world.movement","walk_speed",2.94,1.5,4.)
    _run_speed=Config.number("world.movement","run_speed",5.45,_walk_speed,8.)
    _acceleration=Config.number("world.movement","acceleration",28.,12.,100.)
    _braking=Config.number("world.movement","braking",39.,24.,100.)
    _turn_response=Config.number("world.movement","turn_response",19.,1.,100.)

func walking_speed(running:bool) -> float:
    return _run_speed if running else _walk_speed

func _configure_camera() -> void:
    camera.fov=Config.number("world.camera","field_of_view",39.8,20.,85.)
    _orbit_response=Config.number("world.camera","orbit_response",14.,1.,80.)
    _follow_response=Config.number("world.camera","follow_response",13.,1.,80.)
    _focus_height=Config.number("world.camera","follow_height",1.21,.3,3.)
    _focus_lead=Config.number("world.camera","follow_lead",.67,0.,3.)
    _scenery_fade=Config.number("world.camera","occluder_fade",.84,0.,.98)
    _clear_response=Config.number("world.camera","occluder_clear_response",21.,1.,80.)
    _restore_response=Config.number("world.camera","occluder_restore_response",15.,1.,80.)

func walking_pitch(outdoors:bool) -> float:
    return Config.number("world.camera","outdoor_pitch",31.,7.,64.) if outdoors else Config.number("world.camera","indoor_pitch",36.,7.,64.)

func _configure_zoom_limits() -> void:
    for section: String in ORBIT_ZOOM_DEFAULTS:
        var defaults: Vector2 = ORBIT_ZOOM_DEFAULTS[section]
        var minimum := Config.number(section,"min_zoom_distance",defaults.x,MIN_ORBIT_ZOOM,MAX_ORBIT_ZOOM)
        var maximum := Config.number(section,"max_zoom_distance",defaults.y,MIN_ORBIT_ZOOM,MAX_ORBIT_ZOOM)
        _zoom_limits[section] = Vector2(minimum,maxf(minimum,maximum))
    if not flight.active and not work_view and not screen_view:
        distance = clamp_zoom(distance)

func clamp_zoom(value:float,section := "") -> float:
    if section.is_empty():
        section = BUILDER_CAMERA if editing else (SNAPSHOT_CAMERA if free_cam else WALKING_CAMERA)
    var limits: Vector2 = _zoom_limits[section]
    return clampf(value,limits.x,limits.y)

func walking_zoom(outdoors:bool) -> float:
    var target := Config.number(WALKING_CAMERA,"outdoor_distance",10.72) if outdoors else Config.number(WALKING_CAMERA,"indoor_distance",9.45)
    return clamp_zoom(target,WALKING_CAMERA)

func reset_walking_view() -> void:
    var outdoors:bool=db.outdoors(db.area)
    pitch=walking_pitch(outdoors)
    zoom=walking_zoom(outdoors)
    if surface:surface.reset_view()

func _configure_lighting() -> void:
    light.configure()
    lighting(night)
    _update_focus()

func render_percent() -> int:
    return clampi(int(Config.preferred(db.settings,"preferences.display","render_percent",100)),50,100)

func apply_graphics() -> void:
    const DISPLAY := "preferences.display"
    var quality := int(db.graphics_quality()) if db.has_method("graphics_quality") else int(db.settings.get("quality",2))
    _distance_blur = Config.preferred(db.settings,DISPLAY,"focus",true)
    light.set_quality(quality,Config.preferred(db.settings,DISPLAY,"cinematic",true),render_percent())
    _update_focus()

func _update_focus() -> void:
    light.focus(distance,_distance_blur and not editing,work_view.is_empty() and screen_view.is_empty() and not flight.active)
    if surface:surface.focus_lens(light)

func prepare_travel() -> Node3D:
    # On the first render of a room, the driver can synchronously compile
    # several new pipelines. Submit one sample of each missing furnishing
    # under the opaque startup curtain. Do not open files or alter the save.
    var here := {}
    for id in nodes:here[db.objects[id].kind]=true
    var samples := {}
    for obj:Dictionary in db.objects.values():
        if not db.area_available(obj.area) or not db.item_available(obj.id):continue
        if obj.holder or here.has(obj.kind) or samples.has(obj.kind):continue
        samples[obj.kind]=int(obj.style)
    if db.outdoors(db.area):
        for kind in ["window","wall","arch"]:samples[kind]=0
    var rack:=Node3D.new()
    rack.name = "StartupSamples"
    camera.add_child(rack)
    rack.position.z=-1.
    for kind in samples:
        var preview:=Props.make(kind,samples[kind])
        var slot:=rack.get_child_count()
        rack.add_child(preview)
        preview.scale*=.008
        preview.position=Vector3(slot%10-5,slot/10-3,0)*.037
        if kind=="window":preview.set_meta("section",kind)
    if samples.has("window"):preload("res://views/windows.gd").fit(self,rack)
    # Compile both passes of each cutaway before walking behind scenery.
    for kind in ["fir","cherry_tree","wall"]:
        var sample:=Props.make(kind)
        sample.scale*=.008
        sample.position=Vector3(-.27+.035*(rack.get_child_count()%3),.16,0.)
        Cutaway.apply(sample,_scenery_fade,0.)
        rack.add_child(sample)
    # Keep the cutaway samples intact. The spell uses its own overlay pass.
    var piece:=Props.make("chair")
    piece.scale*=.008
    piece.position=Vector3(.24,.16,0.)
    rack.add_child(piece)
    vanish.warmup(rack,piece)
    return rack

func add_visitor(id:String,kind:String,start:Vector2,outfit:=0,actor:Actor=null) -> Dictionary:
    if not actor: actor=Actor.new()
    var anchor := Node3D.new()
    add_child(anchor)
    anchor.add_child(actor)
    actor.setup(kind,outfit)
    actor.watch_walls(self)
    _set_visitor_floor(actor)
    Props.shade(actor,.98,.83,.025)
    actor.position=Vector3(start.x,.012,start.y)
    actor.rotation.y=.52 if kind=="otter" else -.68
    var guest:={"actor":actor,"home":start,"target":start,"timer":6. if kind=="otter" else 8.,"vel":Vector2.ZERO,"wave":0.,"passing":Courtesy.new()}
    visitors[id]=guest
    return guest

func remove_visitor(id:String) -> void:
    var actor: Actor=visitors[id].actor
    _masked_actors.erase(actor)
    visitors.erase(id)
    actor.hide()
    actor.get_parent().queue_free()

func interactive_character(id: String) -> Dictionary:
    var entry: Dictionary = interactive_characters.get(id, {})
    return entry if entry and entry.actor.is_visible_in_tree() else {}

## Walk as the saved character, or as Kitt while its plugin is off. The saved choice
## stays, so enabling the plugin again restores the character.
func apply_character() -> void:
    var saved := str(Config.preferred(db.settings,"preferences.appearance","character","player"))
    play_as(saved if Actor.has_kind(saved) else "player")

## Switch the walking character. Kitt is "player"; plugin characters use "plugin.id:character".
func play_as(which:String) -> void:
    if which==player.kind or not Actor.has_kind(which) or flight.active:return
    player.setup(which)
    player_changed.emit(player)

func lighting(value:float):
    night=value
    # A plugin place may hold daylight and light itself like the open air.
    var place=db.location_areas.get(db.area,{}).get("provider")
    shown=place.shown_time(night) if place and place.has_method("shown_time") else night
    open_air=place!=null and place.has_method("open_air") and place.open_air()
    var christmas := Props.christmas()
    if christmas: christmas.set_time(shown)
    Props.Garden.set_time(shown)
    Props.Interiors.set_time(shown)
    light.apply(shown,surface == null and not db.outdoors(db.area) and not open_air)
    bay.set_time(shown,light.daylight.basis.z)
    if surface:surface.relight()
    weather.relight()
    ecology.relight(shown)
    if place and place.has_method("relight"):place.relight(light)
    ground.streams.set_time(shown)
    ground.material.set_shader_parameter("evening",shown)
    if sound:sound.set_night(shown)

func prepare_arrival(where: String) -> void:
    cancel_arrival()
    if where == db.area: return
    # Furnish the destination a few models per frame during the departure.
    # These models stay hidden and out of the active room's picking index.
    var incoming := ArrivalModels.new()
    incoming.area = where
    incoming.pending = db.objects.values().filter(func(o): return _prop_in_area(o, where))
    incoming.pending.reverse()
    incoming.root.hide()
    incoming.root.process_mode = Node.PROCESS_MODE_DISABLED
    add_child(incoming.root)
    var room: Dictionary = db.location_areas.get(where, {})
    var provider = room.get("provider")
    incoming.prepare_floor = db.outdoors(where)
    incoming.place_furnishings = incoming.prepare_floor or room.get("prepare_furnishings", false)
    if provider and provider.has_method("prepare_interior"):
        incoming.prepare_shell = provider.prepare_interior.bind(where, light)
    _arrival_models = incoming

func arrival_prepared() -> bool:
    return not _arrival_models or (_arrival_models.pending.is_empty() and
        (not _arrival_models.prepare_floor or _arrival_models.floor != null) and
        (_arrival_models.shell != null or not _arrival_models.prepare_shell.is_valid()))

func cancel_arrival() -> void:
    if not _arrival_models: return
    _retire_table(_arrival_models.root)
    if _arrival_models.shell: _retire_table(_arrival_models.shell)
    if _arrival_models.floor: _retire_table(_arrival_models.floor)
    _arrival_models = null

func _retire_table(outgoing: Node3D) -> void:
    outgoing.hide()
    outgoing.process_mode = Node.PROCESS_MODE_DISABLED
    _retired_tables.append(outgoing)

func _furnishing_work() -> void:
    var until := Time.get_ticks_usec() + FURNISHING_WORK_US
    var incoming := _arrival_models
    if incoming:
        if incoming.prepare_floor and not incoming.floor:
            incoming.floor = Floor.new()
            incoming.floor.hide()
            incoming.floor.process_mode = Node.PROCESS_MODE_DISABLED
            add_child(incoming.floor)
            incoming.floor.rebuild(db, {}, incoming.area)
        while _arrival_models == incoming and incoming.pending and Time.get_ticks_usec() < until:
            var item: Dictionary = incoming.pending.pop_back()
            if incoming.place_furnishings:
                _add(item, null, incoming)
            else:
                var model := _make_prop(item, db.spec(item.id).size)
                incoming.root.add_child(model)
                incoming.ready[item.id] = model
        if _arrival_models == incoming and not incoming.shell and incoming.prepare_shell.is_valid() and Time.get_ticks_usec() < until:
            var shell := Node3D.new()
            shell.hide()
            shell.process_mode = Node.PROCESS_MODE_DISABLED
            incoming.shell = shell
            add_child(shell)
            incoming.prepare_shell.call(shell)
    while _retired_tables and Time.get_ticks_usec() < until:
        var outgoing := _retired_tables.front() as Node3D
        if outgoing.get_child_count():
            outgoing.get_child(-1).free()
        else:
            _retired_tables.pop_front()
            outgoing.free()

func _arrival_table() -> Dictionary:
    if not _arrival_models or _arrival_models.area != db.area:
        cancel_arrival()
        for child in table.get_children(): child.free()
        nodes.clear()
        boxes.clear()
        blocks.clear()
        hidden.clear()
        rotating.clear()
        return {}
    var shown := table.visible
    _retire_table(table)
    _furnishings = _arrival_models.furnishings
    table = _furnishings.root
    nodes = _furnishings.nodes
    boxes = _furnishings.boxes
    blocks = _furnishings.blocks
    hidden = _furnishings.hidden
    rotating = _furnishings.rotating
    table.process_mode = Node.PROCESS_MODE_INHERIT
    table.visible = shown
    if _arrival_models.floor:
        _retire_table(ground)
        ground = _arrival_models.floor
        ground.process_mode = Node.PROCESS_MODE_INHERIT
        ground.show()
    if _arrival_models.shell:
        var shell_visible := room_shell.visible
        room_shell.free()
        room_shell = _arrival_models.shell
        room_shell.process_mode = Node.PROCESS_MODE_INHERIT
        room_shell.visible = shell_visible
    var prepared := _arrival_models.ready
    _arrival_models = null
    return prepared

func rebuild():
    dismount()
    if driving.active:driving.abort(self)
    stand(true)
    vanish.clear()
    _lid_tweens.clear()
    var outside:bool=db.outdoors(db.area)
    bay.visible=outside
    bay.set_region(db.region_style())
    for entry in visitors.values():
        # A room edit can rebuild the scene without changing areas.
        if entry.has("work"): entry.work.props.leave_island_seat()
        entry.actor.visible=(entry.work.area==db.area and not entry.get("parked",false)) if entry.has("work") else outside
    for child in room_shell.get_children():child.free()
    var incoming := _arrival_models if _arrival_models and _arrival_models.area == db.area else null
    var furnished := incoming != null and incoming.place_furnishings and incoming.pending.is_empty()
    var floored := incoming != null and incoming.floor != null
    var prepared := _arrival_table()
    _prop_queries_dirty=true
    sliding.clear()
    carried_by_builder.clear()
    surface=null
    table.transform=Transform3D.IDENTITY
    ground.transform=Transform3D.IDENTITY
    footpath.transform=Transform3D.IDENTITY
    if not outside:_interior()
    for entry: Dictionary in visitors.values():
        _set_visitor_floor(entry.actor)
    ground.surface=surface
    if not floored: ground.rebuild(db)
    if furnished:
        for id: String in nodes:
            var o: Dictionary = db.objects[id]
            if not o.get("packed", false): _connect_live_prop(o, nodes[id])
    else:
        for o: Dictionary in db.objects.values():
            if nodes.has(o.id):
                if not o.get("packed", false): _connect_live_prop(o, nodes[o.id])
            else:
                _add(o,prepared.get(o.id))
    _connect_roofs()
    lighting(night)
    _hold(true)
    _resolve_pose()
    _locate_visitors()
    regenerated.emit()

func _locate_visitors():
    var outside:bool=db.outdoors(db.area)
    for v in visitors.values():
        if not outside and not v.has("work"):continue
        if v.has("work") and v.work.area!=db.area:continue
        if v.has("work") and v.work.props.island_seat:continue
        var at=Vector2(v.actor.position.x,v.actor.position.z)
        if db.native.can_stand(db.area,at,.315):continue
        if v.has("work"):
            v.work.area=""
            v.parked=true
            v.place_in=0.
            v.actor.hide()
        else:v.passing.place(self,v,free_spot(db.area,at))

func _foundation(size:Vector3) -> MeshInstance3D:
    var outside:=MeshInstance3D.new()
    outside.mesh=Props.Kit.shared_mesh(preload("res://world/props/foundation.glb"))
    outside.scale=size
    return outside

func _interior():
    if db.location_areas.has(db.area):
        db.location_areas[db.area].provider.build_interior(self)
        return
    var provider=db.location_areas.get(db.region_of(db.area),{}).get("provider")
    if provider and provider.has_method("build_room"):
        provider.build_room(self)
        return
    var obj: Dictionary = db.objects[db.area]
    _build_standard_room(int(obj.get("wall_style", obj.style)))


func build_package_room() -> void:
    _build_standard_room(0)


func _build_standard_room(style: int) -> void:
    var ext: Vector2 = db.dimensions(db.area)
    var outside:=_foundation(Vector3(ext.x*2.+.29,.38,ext.y*2.+.24))
    outside.position.y=-.19
    room_shell.add_child(outside)
    for sign_dir in [1,-1]:
        var sx:=int(sign_dir)
        for x in range(-int(ext.x)+1,int(ext.x),2):
            var window:bool=abs(x)==3 and sx<0
            if sx==1 and abs(x)==1:continue
            _panel("window" if window else "wall",style,Vector2(x,(ext.y+.08)*sx),PI if sx>0 else 0.)
        for z in range(-int(ext.y)+1,int(ext.y),2):
            _panel("window" if abs(z)<=1 else "wall",style,Vector2(sx*(ext.x+.08),z),-sx*PI/2.)
    _panel("arch",style,Vector2(0,ext.y+.08),PI)
    for x in [-1.5,1.5]:
        _panel("wall",style,Vector2(x,ext.y+.08),PI,.5)
    preload("res://views/windows.gd").fit(self)

func open_door(amount:float,model:Node3D,id:String) -> void:
    var provider=db.location_areas.get(db.region_of(id),{}).get("provider")
    if provider and provider.has_method("open_door"):provider.open_door(model,amount)
    else:Props.Pieces.set_open(model,amount)

func project_pose(pose:Transform3D,on:="")->Transform3D:
    if not surface:return pose
    var anchor:Vector3=db.world_transform(db.objects[on]).origin if on else pose.origin
    return surface.frame(anchor)*pose

func surface_frame(at: Vector3) -> Transform3D:
    return table.transform * surface.frame(at) if surface else Transform3D.IDENTITY

func surface_hides(view: Camera3D, point: Vector3) -> bool:
    if not surface: return false
    var origin := view.project_ray_origin(view.unproject_position(point))
    var ray := origin.direction_to(point)
    var local := table.transform.affine_inverse()
    return surface.ground_distance(local * origin, local.basis * ray) < origin.distance_to(point)

func _set_visitor_floor(actor: Actor) -> void:
    actor.floor_in_parent_space = surface != null
    actor.floor_height = _visitor_floor.bind(actor) if surface else altitude
    if not surface:
        actor.flat_floor_height = shared_altitude
        actor.get_parent_node_3d().transform = Transform3D.IDENTITY

func _visitor_floor(at: Vector2, actor: Actor) -> float:
    var sample := Vector3(at.x, 0., at.y)
    var anchor := actor.get_parent_node_3d().transform
    return anchor.basis.y.dot(surface_frame(sample) * sample - anchor.origin)

func _panel(kind:String,style:int,where:Vector2,rot:float,wide:=1.):
    var obj=Props.make(kind,style)
    obj.position=Vector3(where.x,0.,where.y)
    obj.rotation.y=rot
    obj.scale.x=wide
    obj.set_meta("normal",Vector2.DOWN.rotated(-rot))
    obj.set_meta("section",kind)
    room_shell.add_child(obj)

func _resolve_pose():
    var p:Vector2=db.native.walk(db.area,db.player,Vector2.ZERO,RADIUS)
    if not db.native.can_stand(db.area,p,RADIUS):p=free_spot(db.area,p)
    db.player=p
    player.position=Vector3(p.x,altitude(p),p.y)
    player.rotation.y=db.heading

func _hold(force:=false):
    var item_id:String=footpath.carried if footpath.carried else db.hand
    if not force and item_id==held:return
    held=item_id
    if hands:
        hands.free()
        hands=null
    if not db.objects.has(held):return
    var item:Dictionary=db.objects[held]
    var packed:bool=item.get("packed",false)
    var size:Array=db.spec(held).size
    hands=Props.parcel(size) if packed else Props.make_item(db,item)
    var factor:=minf(1.,.49/maxf(size[0],maxf(size[1],size[2])))
    hands.scale=Vector3.ONE*factor
    player.held_size=Vector3(size[0],size[2],size[1])*factor
    hands.position=Vector3(0.,-.5*player.held_size.y,0.)
    if not packed:Props.update_model(db,hands,item)
    player.hand_socket.add_child(hands)
    if _masked_actors.has(player):_masked_actors[player]=-1.

func _prop_in_area(o: Dictionary, where: String) -> bool:
    return not o.holder and (db.objects[o.on].area if o.on else o.area) == where

func _make_prop(o: Dictionary, dim: Array) -> Node3D:
    return Props.parcel(dim) if o.get("packed", false) else Props.make_item(db, o)

func _add(o:Dictionary, obj:Node3D=null, incoming:ArrivalModels=null) -> void:
    var where: String = incoming.area if incoming else db.area
    if not _prop_in_area(o,where):return
    var fittings := incoming.furnishings if incoming else _furnishings
    var projected: bool = not incoming and surface != null
    var packed:bool=o.get("packed",false)
    var spec:Dictionary=db.spec(o.id)
    var dim:Array=spec.size
    var ready := obj != null
    if not ready:obj=_make_prop(o,dim)
    fittings.nodes[o.id]=obj
    if not ready:fittings.root.add_child(obj)
    obj.name="Prop_"+o.id
    obj.transform=db.world_transform(o)
    obj.position.y+=.011
    var extent=Vector3(dim[0],dim[2],dim[1])
    if not packed and o.kind in ["pear_tree","fir","cherry_tree","parasol"]:extent.x=2.2;extent.z=2.2
    if not packed and o.kind=="lamp":extent.y=2.59
    var box:=AABB(Vector3(-extent.x*.5,0.,-extent.z*.5),extent)
    if not packed and (o.kind in Props.Interiors.WALL_IDS or o.kind in Props.Holiday.WALL):box.position.z=-.076
    var bounds := {"inv":obj.transform.affine_inverse(),"box":box,"center":obj.transform*box.get_center(),"kind":o.kind,"packed":packed}
    fittings.boxes[o.id]=bounds
    if projected:position_surface_prop(o.id,obj.transform,o.on)
    if not incoming:_prop_queries_dirty=true
    if packed:
        Props.shade(obj,dim[0]+.11,dim[1]+.1,.006)
        return
    if spec.has("shelves"):
        bounds.sections=preload("res://runtime/display_levels.gd").sections(box,spec.shelves)
    if spec.get("wall",false):
        if o.on:bounds.panel=o.on
        else:bounds.facing=Vector2.DOWN.rotated(-o.yaw)
    # Editing a single tile regenerates the trim of every roof. Stay in
    # cutaway during that rebuild instead of flashing the roofs back on.
    if spec.get("roof",false) and hide_roofs:
        fittings.hidden[o.id]=1.
        obj.visible=false
    # Vehicles never X-ray: a ghosted car or helicopter reads as unavailable and loses its E.
    if not spec.has("vehicle") and (projected or extent.y+obj.position.y>=1.13 or spec.get("roof",false) or spec.get("wall",false)):
        fittings.blocks[o.id]=bounds
        bounds.occluder=box.grow(.138)
    if o.kind not in Props.OUTDOOR and not o.on and not spec.get("wall",false) and not spec.get("segment",false) and not spec.get("roof",false) and not spec.get("under",false):
        Props.shade(obj,dim[0]+.11,dim[1]+.1,.006)
    Props.update_model(db,obj,o)
    if db.location_areas.has(where):
        db.location_areas[where].provider.decorate(obj,o)
    # A closed gate acts as one panel, including the gaps between slats.
    # Opening rebuilds this box with live geometry for the moving leaves.
    if o.kind in ["arch","rose_arch"] or (o.kind in ["gate","door"] and o.open):
        bounds.passage=Passage.new(obj)
    if o.kind=="fan" and o.get("lit",false):fittings.rotating[o.id]=obj.get_node("Rotor")
    if o.kind=="lamp_desk":
        var bulb:=OmniLight3D.new()
        obj.add_child(bulb)
        bulb.omni_range=1.83
        bulb.light_color=Color("ffb75a")
        bulb.position=Vector3(0.,.43,.184)
        bulb.light_energy=.47 if o.get("lit",true) else 0.
    if not incoming:_connect_live_prop(o,obj)

func position_surface_prop(id: String, pose: Transform3D, on := "") -> void:
    var node: Node3D = nodes[id]
    var data: Dictionary = boxes[id]
    var center: Vector3 = data.box.get_center()
    data.inv = pose.affine_inverse()
    data.center = pose*center
    node.transform = project_pose(pose,on)
    if on.is_empty() and not data.packed and surface.has_method("fit_ground_prop"):
        surface.fit_ground_prop(node,data.kind,pose)
    data.draw = {"inv":node.transform.affine_inverse(),"center":node.transform*center}
    _prop_queries_dirty = true

func _connect_live_prop(o:Dictionary,obj:Node3D) -> void:
    # These can change during departure without altering a saved object.
    var opened:bool=lid==o.id or _searches.has(o.id)
    if o.kind=="case" and opened:obj.get_node("Lid").rotation.x=-1.41
    if o.kind in Props.Interiors.DRAWERS and opened:Props.Interiors.set_open(obj,1.)
    if screen_source.has(o.id):Props.screen(obj,screen_source[o.id],true)

func _update(ids:Array,tile_keys:Array):
    # A committed edit can change a prepared model or its containing room.
    cancel_arrival()
    if db.area in ids:rebuild();return
    var refresh:={}
    var roofing:=false
    for id in ids:
        refresh[id]=true
        if boxes.has(id) and boxes[id].kind=="roof":roofing=true
        if db.objects.has(id):
            var o:Dictionary=db.objects[id]
            if o.kind=="roof":roofing=true
            if o.holder and o.holder!="bag":refresh[o.holder]=true
    for other:Dictionary in db.objects.values():
        if other.on and refresh.has(other.on):refresh[other.id]=true
        if roofing and other.kind=="roof":refresh[other.id]=true
    var occupied=sit if sit and (refresh.has(sit) or refresh.has(desk_keyboard)) else ""
    var slot:=_seat_slot
    if occupied:stand(true)
    for guest:Dictionary in visitors.values():
        if guest.has("work") and refresh.has(guest.work.props.island_seat):
            guest.work.reset_route()
            guest.work.props.leave_island_seat()
    for key in refresh:
        # Undo during the spell must replace the ghost immediately.
        vanish.cancel(key)
        if nodes.has(key):
            rotating.erase(key)
            sliding.erase(key)
            if db.objects.has(key) or not vanish.take(key,nodes[key],boxes[key],camera):
                nodes[key].free()
            nodes.erase(key)
            boxes.erase(key)
            _prop_queries_dirty=true
            blocks.erase(key)
            hidden.erase(key)
        if db.objects.has(key):_add(db.objects[key])
    if occupied and nodes.has(occupied):settle(occupied,false,slot)
    if roofing:_connect_roofs()
    if tile_keys:ground.rebuild(db)
    _hold(true)
    _locate_visitors()
    regenerated.emit()

func set_screen(id:String,texture:Texture2D):
    if texture:screen_source[id]=texture
    else:screen_source.erase(id)
    if nodes.has(id):
        Props.screen(nodes[id],texture,true)
        # Swapping a playing tape for a photo also stops the video decoder.
        # Restore the new picture if this callback runs after the node rebuild.
        if texture==null and db.objects.get(id,{}).get("kind")=="wall_cinema":
            Props.update_model(db,nodes[id],db.objects[id])

func altitude(at:Vector2) -> float:
    if not db.outdoors(db.area):return .014
    if absf(at.x)<19 and absf(at.y)<15:
        return ground.painted_height(at)
    return bay.ground_height(at)+.003

# The three probes share a height on one ordinary tile. Stream banks and the
# natural shore still need independent samples for toe and heel support.
func shared_altitude(at: Vector2, side: Vector2, toe: Vector2) -> float:
    if not db.outdoors(db.area): return .014
    return ground.shared_height(at, side, toe)

func _try_move(at:Vector2,step:Vector2,radius:float) -> Vector2:
    if sliding:
        for entry in sliding.values():
            # The committed portal is open, but the animated leaf still occupies
            # its footprint. Stop forward travel until the panels are clear.
            var wall:Vector2=entry.at
            var local:Vector2=(at+step-wall).rotated(entry.yaw)
            if absf(local.x)<1.+radius and absf(local.y)<radius+entry.half:return at
    var dest:Vector2=db.native.walk(db.area,at,step,radius)
    # In a place, someone already standing on blocked ground (an old save) may walk off it.
    if not db.outdoors(db.area) and not walkable(db.area,at,radius):return dest
    if walkable(db.area,dest,radius):return dest
    var x:Vector2=db.native.walk(db.area,at,Vector2(step.x,0),radius)
    if walkable(db.area,x,radius):return x
    var z:Vector2=db.native.walk(db.area,at,Vector2(0,step.y),radius)
    return z if walkable(db.area,z,radius) else at

## Ground feet may use: the island's shore, or a plugin place's walk map. Rooms are bounded by their walls.
func walkable(where:String,at:Vector2,radius:=0.)->bool:
    if db.outdoors(where):return bay.can_walk(at)
    var place=db.location_areas.get(where,{}).get("provider")
    return not place or not place.has_method("walkable") or place.walkable(at,radius)

func _walk_on_ground(dt:float,move:Vector2,running:bool) -> float:
    if not move and footpath.approaching():running=true
    move=footpath.steer(dt,move,running)
    var input_vector:=move.rotated(-yaw).limit_length()
    var rate:=walking_speed(running)
    velocity=velocity.move_toward(input_vector*rate,(_acceleration if input_vector else _braking)*dt)
    var speed:=0.
    var start:Vector2=Vector2(player.position.x,player.position.z) if sit else db.player
    var dest:=start
    if not sit:
        if surface and (not footpath.active or footpath.crossing) and not velocity.is_zero_approx():
            dest=surface.advance(start,velocity*dt,RADIUS)
        else:
            dest=_try_move(start,velocity*dt,RADIUS)
    var intended:=dest
    var outside:bool=db.outdoors(db.area)
    var guests:=visitors.values()
    _walking_crowd.begin(guests)
    for index in guests.size():
        var guest:Dictionary=guests[index]
        # The real seat already occupies the ground beneath this visitor.
        if guest.has("work") and guest.work.props.island_seat:
            guest.wave=maxf(guest.wave-dt,.0)
            continue
        if (outside or guest.has("work")) and not guest.get("parked",false):
            _walking_crowd.current=index
            dest=guest.passing.advance(self,guest,start,intended,dest,dt,_walking_crowd)
            _walking_crowd.moved(guest.actor)
    if not sit:
        var travel:Vector2=dest-db.player
        speed=minf(rate,travel.length()/maxf(dt,.00001)) if surface else travel.length()/maxf(dt,.00001)
        if velocity.length()>.06:db.heading=lerp_angle(db.heading,atan2(velocity.x,velocity.y),1.-exp(-_turn_response*dt))
        db.player=dest
        player.position=Vector3(dest.x,altitude(dest),dest.y)
        player.rotation.y=db.heading
    return speed

func walk(delta:float,move:Vector2,running:bool) -> void:
    var dt:=minf(delta,.066)
    if move and sit:stand()
    var speed:=0.
    if _seating.moving:
        if move and footpath.active:footpath.cancel()
        speed=_seating.advance(player,dt)
        if not _seating.moving:
            if sit:_fit_desk()
            else:_seat_id=""
    else:
        speed=_walk_on_ground(dt,move,running)
    if bay.visible:bay.grass.step_at(db.player)
    _hold()
    var action:String=player_action
    var gaze:=Vector3.INF
    if action in Actor.PHOTO_POSES:gaze=camera.global_position
    elif sit and not action:
        action="sit"
        if not _seating.moving and boxes.has(desk_keyboard):
            var key_center:Vector3=boxes[desk_keyboard].center
            var local=player.to_local(key_center)
            if local.z>0. and local.z<.85 and absf(local.x)<.6:
                action="work"
                gaze=key_center
    elif not editing and not action and interest:
        if boxes.has(interest):
            var center:Vector3=boxes[interest].center
            if center.distance_squared_to(player.position)<11.:gaze=center
        elif interest.begins_with("@") and visitors.has(interest.substr(1)):
            var guest:Node3D=visitors[interest.substr(1)].actor
            if guest.visible:gaze=guest.position+Vector3.UP*.93
    if hands:hands.visible=not action
    if not action and hands:action="carry"
    player.set_interest(gaze)
    # Off a desk chair, a "sit" action (piano bench, WC) eases the body down by itself.
    var seat_weight:float=_seating.weight if not sit.is_empty() or _seating.moving else -1.
    player.pose(speed,action,dt,not sit.is_empty(),seat_weight)
    if surface and player.footfall and not sit:surface.footfall(speed)
    if sound and player.footfall and not sit:
        sound.step(underfoot.sample(self,db.player),speed)
    if sound:sound.set_coast(clampf((maxf(absf(db.player.x)-15.,absf(db.player.y)-11.))*.12,0.,1.) if db.outdoors(db.area) else 0.)

func _look_target() -> Vector3:
    if editing:return Vector3(plan_center.x,.16,plan_center.y)
    if work_view:return player.position+Vector3.UP*.89+player.basis.z*(.385 if sit else .0)
    if screen_view:return screen_view.look
    # Aim below a flying vehicle so a climb shows on screen instead of carrying the view along.
    var below:=Vector3.DOWN*minf(driving.altitude*.6,4.) if driving.active else Vector3.ZERO
    return player.position+below+Vector3.UP*_focus_height*framing()+Vector3.FORWARD.rotated(Vector3.UP,yaw)*_focus_lead

## Kitt's standing height, which the walking camera is tuned for.
const KITT_HEIGHT := 1.74

## How tall the played body is next to Kitt. The game, not the character's package, decides the
## camera: a plugin character only changes how high it aims and how close it sits, within safe limits.
func framing() -> float:
    if player.kind=="player" or player.frame_height<=0.:return 1.
    return clampf(player.frame_height/KITT_HEIGHT,.3,1.4)

func frame_screens(angle:float,focus:Vector3,range_to_desk:float,tilt:float):
    orbit=angle
    screen_view={"look":focus,"distance":range_to_desk,"pitch":tilt,"orbit":orbit,"at":player.position}
    snap_view()

func snap_view():
    yaw=work_view.get("yaw",orbit)
    current_pitch=plan_pitch if editing else work_view.get("pitch",screen_view.get("pitch",pitch))
    distance=_camera_zoom_target()
    look=_look_target()
    update_view(1.)

func update_view(dt:float):
    if screen_view and (editing or work_view or orbit!=screen_view.orbit or not player.position.is_equal_approx(screen_view.at)):
        screen_view.clear()
    var ease:=1.-exp(-_orbit_response*dt)
    yaw=lerp_angle(yaw,work_view.get("yaw",orbit),ease)
    current_pitch=lerpf(current_pitch,plan_pitch if editing else work_view.get("pitch",screen_view.get("pitch",pitch)),ease)
    distance=lerpf(distance,_camera_zoom_target(),ease)
    look=look.lerp(_look_target(),1.-exp(-_follow_response*dt))
    place_camera(dt)

func _camera_zoom_target() -> float:
    if editing: return clamp_zoom(plan_zoom,BUILDER_CAMERA)
    return work_view.get("distance",screen_view.get("distance",clamp_zoom(zoom)*clampf(sqrt(framing()),.7,1.15)*driving.zoom_factor()))

func view_at_rest(outdoors: bool) -> bool:
    if editing or free_cam or work_view or flight.active or footpath.held or footpath.active:
        return false
    if player_action or _seating.moving or not velocity.is_zero_approx() or driving.active: return false
    if not is_zero_approx(angle_difference(yaw, orbit)) or not is_equal_approx(current_pitch, screen_view.get("pitch",pitch)):
        return false
    if not is_equal_approx(distance,_camera_zoom_target()) or not look.is_equal_approx(_look_target()):
        return false
    # Outdoor scenery and residents keep moving at the higher outdoor idle rate.
    if not outdoors:
        for guest: Dictionary in visitors.values():
            if guest.actor.visible and guest.passing.speed > .02: return false
    return true

func place_camera(dt:float):
    var arm=Vector3(0.,sin(deg_to_rad(current_pitch)),cos(deg_to_rad(current_pitch))).rotated(Vector3.UP,yaw)
    camera.position=_under_roof(look,look+arm*distance)
    camera.look_at(look)
    if surface:
        surface.focus()
        # Walking uses map coordinates. Render the visitor, their pose and
        # carried gear in the local frame of the ground beneath them.
        for guest: Dictionary in visitors.values():
            var actor: Actor = guest.actor
            if actor.visible:
                actor.get_parent_node_3d().transform = surface_frame(actor.position)
    _update_focus()
    cut_faces.clear()
    if not db.outdoors(db.area) and not surface:
        # A shallow orbit near a corner can put the camera outside two sides
        # at once. Remove those faces even at grazing angles, including trim.
        var direction=Vector2(arm.x,arm.z).normalized()
        var eye=Vector2(camera.position.x,camera.position.z)
        var half:Vector2=db.dimensions(db.area)
        for normal:Vector2 in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
            var gap:float=normal.dot(eye)+normal.abs().dot(half)
            if gap<.14 or normal.dot(direction)<-.42:cut_faces[normal]=true
        for part in room_shell.get_children():
            if part.has_meta("normal"):
                var inward:Vector2=part.get_meta("normal")
                part.visible=not cut_faces.has(inward.round())
    _occlusion(dt)

## The walking camera stays under a place's roofs and canopies: where one is between the
## player and the camera, the camera pulls in beneath it instead of sitting inside it.
func _under_roof(from:Vector3,to:Vector3)->Vector3:
    if editing or free_cam or work_view or screen_view or not db.location_areas.has(db.area):return to
    var provider=db.location_areas[db.area].get("provider")
    if not provider or not provider.has_method("ceilings"):return to
    var roofs:TriangleMesh=provider.ceilings()
    if not roofs:return to
    var inverse:=room_shell.global_transform.affine_inverse() if room_shell.is_inside_tree() else Transform3D.IDENTITY
    var hit:Dictionary=roofs.intersect_segment(inverse*from,inverse*to)
    if hit.is_empty():return to
    var reach:=maxf(.6,(inverse*from).distance_to(hit.position)-.3)
    return from+(to-from).normalized()*minf(reach,from.distance_to(to))

# Roof tiles are 2 m wide. A 1 m cell holds at most one centre. Test actual
# neighbour positions using the same 5 cm tolerance as the model's trim.
func _roof_neighbor(cells:Dictionary,pending:Array,at:Vector3):
    for x in range(floori(at.x-.05),floori(at.x+.05)+1):
        for z in range(floori(at.z-.05),floori(at.z+.05)+1):
            var key:=Vector2i(x,z)
            if cells.has(key) and at.distance_squared_to(blocks[cells[key]].center)<.0025:
                pending.append(key)
                return

func _connect_roofs():
    canopies.clear()
    var cells:Dictionary={}
    # Include committed tiles even during a move. The database publishes
    # the new layout before the builder retires its temporary preview.
    for id in blocks:
        var data:Dictionary=blocks[id]
        if data.kind=="roof":
            var c:Vector3=data.center
            cells[Vector2i(floori(c.x),floori(c.z))]=id
    while not cells.is_empty():
        var pending:=[cells.keys().front()]
        var cluster:Array=[]
        while not pending.is_empty():
            var xy:Vector2i=pending.pop_back()
            if not cells.has(xy):continue
            var id:String=cells[xy]
            cluster.append(id)
            cells.erase(xy)
            var pose:Basis=nodes[id].basis
            var center:Vector3=blocks[id].center
            for axis:Vector3 in [pose.x,-pose.x,pose.z,-pose.z]:
                _roof_neighbor(cells,pending,center+axis*2.)
        canopies.append(cluster)

func _in_sightline(data:Dictionary,eye:Vector3,heart:Vector3,shoulder:Vector3)->bool:
    var draw:Dictionary=data.get("draw",data)
    if eye.distance_squared_to(draw.center)>(distance+4.)*(distance+4.):return false
    var inv:Transform3D=draw.inv
    var origin:=inv*eye
    var middle:=inv*heart
    var box:AABB=data.occluder
    if box.intersects_segment(origin,middle)!=null:return true
    # Give broad scenery a head start as the edge reaches Kitt's shoulder.
    # Widen the ray across the image, never toward a doorway in front of him.
    if box.size.x<1.8 or box.size.z<1.8:return false
    var edge:=inv.basis*shoulder
    return box.intersects_segment(origin,middle+edge)!=null or box.intersects_segment(origin,middle-edge)!=null

# The builder pans freely through structures. Clear only the immediate
# foreground so ordinary walls and roof panels stay available for picking.
func _lens_mask(data:Dictionary,eye:Vector3)->float:
    var local:Vector3=data.get("draw",data).inv*eye
    var box:AABB=data.box
    var closest:=local.clamp(box.position,box.end)
    return 1.-smoothstep(.27,.77,local.distance_to(closest))

# Leave actor visibility and picking state intact. In particular, residents
# still walk and yield normally while the builder pans through the village.
func _actor_mask(actor:Node3D,eye:Vector3,base:=0.):
    var amount:=.0
    if editing and actor.visible:
        amount=1.-smoothstep(1.52,2.16,eye.distance_to(actor.position+Vector3.UP*1.1))
    if amount<=0.:
        if _masked_actors.erase(actor):Props.alpha(actor,base)
    elif _masked_actors.get(actor,-1.)!=amount or base>0.:
        _masked_actors[actor]=amount if base<=0. else -1.
        Props.alpha(actor,maxf(base,amount))

# Critically damped response in seconds. Keep velocity when the camera turns
# back mid-fade, and let the scenery return more slowly than it clears.
func _fade_blocker(id:String,data:Dictionary,goal:float,lens:float,dt:float):
    var initial:=float(hidden.get(id,0.))
    var speed:=float(data.get("fade_speed",0.))
    if initial==goal and speed==0. and lens<=initial:return
    var rate:=_clear_response if goal>initial else _restore_response
    # Make room for the dive quickly, but bring the scenery back gently.
    if flight.active and goal>initial:rate=130.
    var change:=speed+rate*(initial-goal)
    var decay:=exp(-rate*dt)
    var value:=goal+(initial-goal+change*dt)*decay
    speed=(speed-rate*change*dt)*decay
    if value>maxf(initial,_scenery_fade) and goal<=_scenery_fade:
        # A camera cut can release a much faster portal fade mid-flight.
        value=maxf(initial,_scenery_fade)
        speed=0.
    if value<lens:
        value=lens
        speed=0.
    elif absf(value-goal)<.001 and absf(speed)<.03:
        value=goal
        speed=0.
    data.fade_speed=speed
    if value==initial:return
    var target:Node3D=nodes[id]
    if value>0.:hidden[id]=value
    else:hidden.erase(id)
    target.visible=value<.995
    var overlap:bool=flight.active and goal>_scenery_fade and data.kind in ["fir","pear_tree","cherry_tree","palm"]
    # Compensate for several translucent leaf layers on the same sightline.
    # Restore the depth pass as soon as a crown starts filling back in.
    var fade:=lerpf(value,1.,.56*value) if overlap else value
    Cutaway.apply(target,fade if target.visible else 0.,initial if initial<.995 else 0.,overlap)

func _occlusion(dt:float):
    # Arrange can pull the lens back and to the side of the regular orbit.
    var lens_camera:=get_viewport().get_camera_3d()
    if not lens_camera:lens_camera=camera
    var eye:=lens_camera.global_position
    # Warm one shared mesh when Ultra is selected, before approaching a tree.
    var ultra := light.quality==3
    if ultra and not _near_pear:_near_pear=Props.Pieces.mesh_for("pear_tree_near")
    var shoulder:=lens_camera.global_basis.x*.32
    if editing or _masked_actors:
        _actor_mask(player,eye)
        for guest:Dictionary in visitors.values():
            _actor_mask(guest.actor,eye,smoothstep(0.,1.,guest.passing._fade))
    var heart=flight.focus if flight.active else player.position+Vector3.UP*.88
    if surface:
        var local:=table.transform.affine_inverse()
        eye=local*eye
        heart=local*heart
        shoulder=local.basis*shoulder
    var open:={}
    var ghost:=_scenery_fade
    if flight.active:
        # Match the normal X-ray opacity before the last frame of the trip.
        ghost=lerpf(.953,_scenery_fade,smoothstep(.87,.967,flight.elapsed/flight.duration))
    if not editing:
        for cluster in canopies:
            var reveal:=false
            for id in cluster:
                var object:Dictionary=blocks[id]
                var local:Vector3=object.inv*heart
                var footprint:bool=maxf(absf(local.x),absf(local.z))<1.1
                if footprint or object.occluder.intersects_segment(object.inv*eye,local)!=null or (flight.active and flight.obscured(object,eye)):
                    reveal=true
                    break
            if reveal:
                for key in cluster:open[key]=true
    var ridden: String = ride.id if ride else ""
    for id in blocks:
        var data:Dictionary=blocks[id]
        if _near_pear and data.kind=="pear_tree":
            # Keep the node, animated paint, shadow caster and cutaway pass.
            # Separate entry/exit distances prevent toggling at the boundary.
            var tree:MeshInstance3D=nodes[id]
            var detailed:=tree.mesh==_near_pear
            var radius:=6.25 if detailed else 5.35
            var near_lens:=ultra and eye.distance_squared_to(data.center)<radius*radius
            if near_lens!=detailed:
                tree.mesh=_near_pear if near_lens else Props.Pieces.mesh_for("pear_tree")
        if carried_by_builder.has(id):continue
        var roof:bool=data.kind=="roof"
        # Deliberate builder and interior shell cuts still clear completely.
        var removed:bool=(roof and hide_roofs) or (data.has("facing") and cut_faces.has(data.facing.round()))
        var cut:bool=removed or (roof and open.has(id))
        if not editing and not roof and id!=sit and id!=ridden and not cut:
            cut=_in_sightline(data,eye,heart,shoulder)
            if flight.active and not cut:cut=flight.obscured(data,eye)
            # A fitting can also hide on its own, but must never float
            # above a cutaway wall. Resolve independently of load order.
            if not cut and data.has("panel") and blocks.has(data.panel):
                cut=_in_sightline(blocks[data.panel],eye,heart,shoulder)
        var lens:=.0
        if editing and not cut:
            lens=_lens_mask(data,eye)
            if data.has("panel") and blocks.has(data.panel):
                lens=maxf(lens,_lens_mask(blocks[data.panel],eye))
        if cut or lens>.0 or hidden.has(id):
            _fade_blocker(id,data,1. if removed else (ghost if cut else 0.),lens,dt)
    if not ultra:_near_pear=null

func walking_travel() -> bool:
    return travel_director != null and travel_director.has_method("travel_input")

func tick(dt:float,move:Vector2,running:bool):
    clock+=dt
    if _arrival_models or _retired_tables: _furnishing_work()
    if travel_director:
        if walking_travel(): travel_director.advance(dt,move)
        else: travel_director.advance(dt)
        return
    if floori(clock-dt)!=floori(clock):Props.Interiors.tick()
    for k in rotating:
        rotating[k].rotate_z(dt*10.6)
    if flight.active:
        flight.advance(dt)
        for id in visitors:_visit(id,dt)
        return
    if driving.active and editing:
        driving.notice=driving.leave(self)
        if driving.active:driving.abort(self)
    if driving.active:
        driving.advance(self,dt,move,running)
        for id in visitors:_visit(id,dt)
        update_view(dt)
        return
    if editing:
        var rate:=Config.number("world.camera","builder_fast_pan_rate",1.27,.05,4.) if running else Config.number("world.camera","builder_pan_rate",.647,.05,4.)
        var pan=move.rotated(-yaw).limit_length()*dt*clamp_zoom(plan_zoom,BUILDER_CAMERA)*rate
        var size:Vector2=db.dimensions(db.area)
        plan_center=(plan_center+pan).clamp(-size,size)
        move=Vector2.ZERO
    if ride: ride.advance(dt,move)
    else: walk(dt,move,running)
    update_view(dt)
    for id in visitors:_visit(id,dt)

func _visit(id:String,dt:float):
    var v:Dictionary=visitors[id]
    var a=v.actor
    if not a.visible:return
    # A passenger is seated and posed by the vehicle it rides in.
    if driving.carries(a):return
    var work = v.get("work")
    var toward:=Vector2(player.position.x-a.position.x,player.position.z-a.position.z)
    var interact:bool=toward.length()<1.73 and (not work or work.seeking)
    var facing:Vector2=toward if interact and v.passing.speed<.81 else v.vel
    var gaze:Vector3=player.position+Vector3.UP*1.06 if interact else Vector3.INF
    var actor_frame: Transform3D = a.get_parent_node_3d().transform
    if work and v.passing.speed<.46 and work.look_at.is_finite():
        var aim: Vector3 = actor_frame.affine_inverse()*work.look_at if work.window_attention else work.look_at
        facing=Vector2(aim.x-a.position.x,aim.z-a.position.z)
        gaze=work.look_at if work.window_attention else surface_frame(aim)*aim
    if work and work.outing.wildlife and work.outing.wildlife.is_visible_in_tree():
        gaze=work.outing.wildlife.position
        if v.passing.speed<.46: facing=Vector2(gaze.x-a.position.x,gaze.z-a.position.z)
    if a.assignment=="confirm" and v.passing.speed<.46:
        # Present the request buttons to the viewer while keeping an eye on Kitt.
        var view := actor_frame.basis.inverse()*camera.global_basis.z
        facing=Vector2(view.x,view.z).normalized()+.18*toward.normalized()
    if facing.length()>.08 and (not work or not work.props.island_seat):
        a.rotation.y=lerp_angle(a.rotation.y,atan2(facing.x,facing.y),1.-exp(-10.*dt))
    a.set_interest(gaze)
    a.pose(v.passing.speed,"wave" if v.wave>0. else "",dt,work!=null and work.props.seated,-1.,
        work!=null and work.live=="failed")


func point(mouse:Vector2,y:=0.) -> Variant:
    var ray=camera.project_ray_normal(mouse)
    if surface:return surface.point(camera.project_ray_origin(mouse),ray,y)
    return Plane(Vector3.UP,y).intersects_ray(camera.project_ray_origin(mouse),ray)

func _refresh_prop_queries() -> void:
    if not _prop_queries_dirty: return
    _prop_queries_dirty=false
    var cells: Dictionary[Vector2i, PropQueryBin] = {}
    var order := 0
    for id: String in boxes:
        var data: Dictionary = boxes[id]
        var kind: String = data.kind
        var center: Vector3 = data.center
        var local: AABB = data.box
        var inverse: Transform3D = data.inv
        var pose:Transform3D = data.get("draw",data).inv.affine_inverse() if surface else inverse.affine_inverse()
        data.pick_box = local.grow(.032 if data.packed or db.catalog[kind].get("small",false) else .004)
        data.pick_order = order
        order += 1
        var key := Vector2i(floori(center.x / PROP_QUERY_CELL), floori(center.z / PROP_QUERY_CELL))
        var cell: PropQueryBin = cells.get(key)
        var world_bounds: AABB = pose * data.pick_box
        # A margin keeps the coarse ray test conservative around rotated faces.
        world_bounds = world_bounds.grow(.001)
        if cell == null:
            cell = PropQueryBin.new()
            cells[key] = cell
            cell.pick_bounds = world_bounds
        else:
            cell.pick_bounds = cell.pick_bounds.merge(world_bounds)
        cell.pick_ids.append(id)

        if not data.packed and kind in ["wall","window","fence","arch","roof","rug","snowflake_rug","pear_tree","fir","bush","rock","flowers"]:
            continue
        var entry: bool = db.catalog[kind].get("room",false)
        var aim:Vector3 = inverse.affine_inverse() * Vector3(0.,0.,2.36) if entry else center
        # Furniture has a squared center cutoff of 8 m². For a room,
        # the 1.84 m use radius is measured from its doorway instead.
        var margin := Vector2.ONE * (1.85 if entry else 2.84)
        # A vehicle is reached at its footprint, which can be far wider than 2.8 m.
        if db.catalog[kind].has("vehicle"): margin += Vector2.ONE * maxf(local.size.x, local.size.z) * .5
        var reach := Rect2(Vector2(aim.x,aim.z)-margin,2.*margin)
        cell.nearby_bounds = cell.nearby_bounds.merge(reach) if cell.nearby_ids else reach
        cell.nearby_ids.append(id)

    _prop_query_bins.assign(cells.values())

func pick(mouse:Vector2,for_kind:="",skip:Array=[],view:Camera3D=null) -> String:
    var lens:=camera if view==null else view
    var origin:=lens.project_ray_origin(mouse)
    var dir:=lens.project_ray_normal(mouse)
    var mounting:=for_kind=="mount"
    var closest:=1e10
    if surface:
        var local:=table.transform.affine_inverse()
        origin=local*origin
        dir=local.basis*dir
        closest=surface.ground_distance(origin,dir)
    var best_order := -1
    var found:=""
    var falling:=vanish.falling
    _refresh_prop_queries()
    for cell in _prop_query_bins:
        if cell.pick_bounds.intersects_ray(origin,dir)==null:continue
        for id in cell.pick_ids:
            if id==footpath.carried or id in skip or float(hidden.get(id,0.))>.48 or (falling and id in falling):continue
            var data:Dictionary=boxes[id]
            if data.kind=="roof" and hide_roofs:continue
            # Mounting needs the nearest solid, even when it cannot accept
            # the piece. Ignore low ground cover and the entire moving set.
            if mounting and (carried_by_builder.has(id) or (not data.packed and db.catalog[data.kind].get("walk",false))):continue
            if for_kind=="segment" and (data.packed or not db.catalog[data.kind].get("segment",false)):continue
            if for_kind=="brush" and not data.packed and data.kind in ["rug","snowflake_rug","roof","wall_frame","wall_cinema"]:continue
            if for_kind=="solid" and not data.packed and data.kind in ["rug","snowflake_rug","roof","flowers"]:continue
            var inv:Transform3D=data.get("draw",data).inv
            var bounds:AABB=data.pick_box
            var start:Vector3=inv*origin
            var ray := inv.basis*dir
            var hit=bounds.intersects_ray(start,ray)
            if hit==null:continue
            var depth=start.distance_to(hit)
            if data.has("sections") and not mounting:
                depth=preload("res://runtime/display_levels.gd").depth(start,ray,data)
                if is_inf(depth):continue
            # A selectable opening still lets us place through its clear part.
            if (not editing or mounting) and data.has("passage"):
                depth=data.passage.distance(origin,origin+dir*lens.far)
                if is_inf(depth):continue
            if db.objects[id].on:depth-=.045
            var order: int = data.pick_order
            if depth<closest or (depth==closest and order<best_order):
                closest=depth
                best_order=order
                found=id
    if not editing and not for_kind:
        if surface:
            origin=lens.project_ray_origin(mouse)
            dir=lens.project_ray_normal(mouse)
        var furniture:=found
        for id in visitors:
            var guest:Dictionary=visitors[id]
            var a=guest.actor
            if not a.visible or not guest.passing.selectable():continue
            if guest.has("work") and not guest.work.selectable():continue
            var guide=a.pick_bounds().intersects_ray(origin,dir)
            if guide==null:continue
            var depth:float=origin.distance_to(guide)
            var limit:=closest
            # A seated visitor's standing-sized outline covers part of the
            # furniture. Compare the actual surfaces where those two overlap.
            if furniture and guest.has("work") and guest.work.props.island_seat==furniture:
                var visitor_hit:=Seating.click_hit(a,origin,dir)
                if not visitor_hit.is_finite():continue
                depth=origin.distance_to(a.to_global(visitor_hit))
                if found==furniture:
                    var seat:Node3D=nodes[furniture]
                    var furniture_hit:=Seating.click_hit(seat,origin,dir)
                    limit=origin.distance_to(seat.to_global(furniture_hit)) if furniture_hit.is_finite() else INF
            if depth<limit:
                found="@"+id
                closest=depth
        for id: String in interactive_characters:
            var character := interactive_character(id)
            if character.is_empty() or id in skip: continue
            var bounds: AABB = character.actor.global_transform * character.bounds
            var hit: Variant = bounds.intersects_ray(origin,dir)
            if hit != null and origin.distance_to(hit) < closest:
                found = id
                closest = origin.distance_to(hit)
        # The near wall is cut away. Its invisible exit volume must not
        # intercept a click on a visitor walking in through the arch.
        if not found.begins_with("@") and not db.outdoors(db.area) and not surface:
            var end:Vector2=db.dimensions(db.area)
            var exit_hit=AABB(Vector3(-1,0,end.y-.49),Vector3(2,2.32,.62)).intersects_ray(origin,dir)
            if exit_hit!=null and origin.distance_to(exit_hit)<closest:found="@exit"
    return found

func screen_anchor(id:String)->Vector2:
    var at:=Vector3.ZERO
    if id.begins_with("@"):
        if id=="@exit":at=Vector3(0.,1.1,db.dimensions(db.area).y)
        elif visitors.has(id.substr(1)):
            var visitor:Actor=visitors[id.substr(1)].actor
            at=visitor.caption_anchor()
        else:
            var character := interactive_character(id)
            if character.is_empty(): return Vector2(-1000,-1000)
            var bounds: AABB = character.bounds
            var crown := Vector3(bounds.get_center().x, bounds.end.y, bounds.get_center().z)
            at = character.actor.to_global(crown)
    elif boxes.has(id):
        var data=boxes[id]
        at=data.center if db.catalog[data.kind].get("room",false) else data.center+Vector3.UP*data.box.size.y*.5
        if db.catalog[data.kind].get("room",false):at=nodes[id].transform*Vector3(0.,2.,2.2)
        if surface:at=nodes[id].to_global(Vector3(0.,2.,2.2) if db.catalog[data.kind].get("room",false) else Vector3.UP*data.box.size.y)
    else:return Vector2(-1000,-1000)
    if ride and id==ride.id:at=player.caption_anchor()
    elif sit==id and sit:at=player.position+Vector3.UP*1.79
    if camera.is_position_behind(at):return Vector2(-1000,-1000)
    return camera.unproject_position(at)

func nearby()->String:
    if driving.active and db.objects.has(driving.id):return driving.id
    if sit and db.objects.has(sit):return sit
    if surface and surface.has_method("nearby_prop"):
        var local: String = surface.nearby_prop(db.player)
        if local:return local
    var best=1.84
    var found:=""
    var at:Vector2=db.player
    if not surface and not db.outdoors(db.area) and at.distance_to(Vector2(0,db.dimensions(db.area).y))<1.68:return "@exit"
    for name in visitors:
        var guest:Dictionary=visitors[name]
        if not guest.actor.visible or not guest.passing.selectable():continue
        if guest.has("work") and not guest.work.selectable():continue
        var loc:Vector3=guest.actor.position
        var d:=at.distance_to(Vector2(loc.x,loc.z))
        if d<1.66 and d<best:
            if guest.has("work") and not guest.passing._same_side(self,at,Vector2(loc.x,loc.z)):continue
            if guest.has("work") and guest.work.seeking and not db.hand:
                return "@"+name
            found="@"+name
            best=d
    for id: String in interactive_characters:
        var character := interactive_character(id)
        if character.is_empty(): continue
        var loc: Vector3 = character.actor.position
        var distance := at.distance_to(Vector2(loc.x, loc.z))
        if distance < 1.66 and character.get("seeking", false) and not db.hand \
                and db.native.in_reach(db.area, at, id, Vector2(loc.x, loc.z)):
            return id
        if distance < 1.66 and distance < best:
            found = id
            best = distance
    var ahead=Vector2.DOWN.rotated(-db.heading)
    var falling:=vanish.falling
    var hand: Dictionary = db.objects.get(db.hand,{})
    var player_at := Vector3(at.x,.65,at.y)
    var best_order := -1
    _refresh_prop_queries()
    for cell in _prop_query_bins:
        if not cell.nearby_bounds.has_point(at):continue
        for id in cell.nearby_ids:
            if falling and id in falling:continue
            var data:Dictionary=boxes[id]
            var k:String=data.kind
            var vehicle:bool=db.catalog[k].has("vehicle")
            if hidden.get(id,0.)>.58 and k not in ["door","gate"] and not vehicle:continue
            var score: float
            if db.catalog[k].get("room",false):
                var local: Vector3 = data.inv * player_at
                score = (Vector2(local.x,local.z)-Vector2(0,2.36)).length()
            else:
                var center: Vector3 = data.center
                var toward := Vector2(center.x,center.z)-at
                if toward.length_squared()>8. and not vehicle:continue
                var box: AABB = data.box
                var local: Vector3 = data.inv * player_at
                var pt := Vector2(local.x,local.z)-Vector2(box.get_center().x,box.get_center().z)
                var ext := Vector2(box.size.x,box.size.z)*.5
                var dist := pt.distance_to(pt.clamp(-ext,ext))
                score=dist+.23*(1.-toward.normalized().dot(ahead))
                if k in ["desk","table","chair","desk_chair","plant","floor_plant","keyboard"]:score+=.53
                if k in ["computer","tv","wall_cinema","printer","case","usb","frame","radio"]:score-=.21
                if hand and db.accepts(id,hand):score-=.48
            var order: int = data.pick_order
            if score<best or (score==best and order<best_order):
                best=score
                best_order=order
                found=id
    return found

func seat_slot_at(id:String,mouse:Vector2,view:Camera3D=null) -> int:
    var item:Dictionary=boxes.get(id,{})
    if item.get("packed",false):return 0
    var surfaces:Array=Seating.SURFACES.get(item.get("kind",""),[])
    if surfaces.size()<2 or not mouse.is_finite():return 0
    var lens:=view if view else camera
    var eye:=lens.project_ray_origin(mouse)
    var ray:=lens.project_ray_normal(mouse)
    # The picking box includes empty space above the cushions. Use the
    # rendered surface to choose a side when the camera looks across it.
    var hit:=Seating.click_hit(nodes[id],eye,ray)
    if not hit.is_finite():
        var inv:Transform3D=item.inv
        var edge:Variant=item.box.grow(.004).intersects_ray(inv*eye,inv.basis*ray)
        if edge==null:return 0
        hit=edge
    var closest:=INF
    var slot:=0
    for index in surfaces.size():
        var distance:=absf(hit.x-surfaces[index].x)
        if distance<closest:
            closest=distance
            slot=index
    return slot

func seat_taken(id:String,slot:int,except:Actor=null) -> bool:
    if except!=player and ((_seat_id==id and _seat_slot==slot) or footpath.reserves_seat(id,slot)):
        return true
    for guest:Dictionary in visitors.values():
        if guest.actor==except or not guest.actor.visible or not guest.has("work"):continue
        var props=guest.work.props
        if props.island_seat==id and props.seat_slot==slot:return true
    return false

func free_seat_slot(id:String,preferred:=0) -> int:
    var surfaces:Array=Seating.SURFACES.get(boxes.get(id,{}).get("kind",""),[])
    if preferred>=0 and preferred<surfaces.size() and not seat_taken(id,preferred,player):return preferred
    for slot in surfaces.size():
        if not seat_taken(id,slot,player):return slot
    return -1

func seat_offset(kind:String,actor:Actor=null,slot:=0) -> Vector3:
    return (actor if actor else player).seat_offset(Seating.SURFACES[kind][slot])

func seat_entry(id:String,slot:=0) -> Vector2:
    var item:Dictionary=boxes.get(id,{})
    var surfaces:Array=Seating.SURFACES.get(item.get("kind",""),[])
    if slot<0 or slot>=surfaces.size():return Vector2.INF
    var surface:Vector3=surfaces[slot]
    var seat_pose:Transform3D=item.inv.affine_inverse()
    var front:float=item.box.end.z+RADIUS+.045
    var outside:=.31 if surface.x>0. else -.31
    for side in [0.,outside,-outside]:
        var world:=seat_pose*Vector3(surface.x+side,0.,front)
        var at:=Vector2(world.x,world.z)
        if db.outdoors(db.area) and not bay.can_walk(at):continue
        if db.native.can_stand(db.area,at,RADIUS+.025) and db.native.in_reach(db.area,at,id,at):return at
    return Vector2.INF

func computer_at_seat(id: String) -> String:
    var chair: Dictionary = boxes.get(id, {})
    if chair.get("kind", "") not in ["chair", "desk_chair", "office_chair"]: return ""
    # The tabletop can occupy the walking approach to a tucked-in chair.
    var to_world: Transform3D = chair.inv.affine_inverse()
    var front := to_world * Vector3(0., 0., chair.box.end.z + RADIUS)
    var reach_from := Vector2(front.x, front.z)
    var linked: String = db.objects[id].get("computer", "")
    var nearest := ""
    var distance := INF
    for pc: String in boxes:
        var item: Dictionary = boxes[pc]
        if item.kind != "computer" or item.packed: continue
        var local: Vector3 = chair.inv * item.center
        if local.z <= absf(local.x): continue
        var squared := local.x * local.x + local.z * local.z
        if squared >= distance and pc != linked: continue
        if not db.item_available(pc) or not db.native.in_reach(db.area, reach_from, pc, reach_from): continue
        if pc == linked: return pc
        nearest = pc
        distance = squared
    return nearest

func settle(id:String,animate:=true,preferred:=0):
    if sit==id:return
    var slot:=free_seat_slot(id,preferred)
    if slot<0:return
    var o:Dictionary=db.objects[id]
    footpath.cancel()
    stand(true)
    var seat_pose:Transform3D=boxes[id].inv.affine_inverse()
    var pos:=seat_offset(o.kind,player,slot)
    desk_keyboard=""
    if o.kind in ["chair","desk_chair"]:
        var closest=.9
        for key in boxes:
            var item:Dictionary=boxes[key]
            if item.kind!="keyboard":continue
            var center:Vector3=item.center
            var feet:Vector3=boxes[id].inv*center
            var delta:float=Vector2(feet.x-pos.x,feet.z-pos.z).length()
            if delta<closest and feet.z>pos.z:
                desk_keyboard=key
                closest=delta
    # Keep a walkable position for standing up and for loading a save.
    # Direct placement from across the island still uses the free edge.
    var at:Vector2=db.player
    if not db.native.can_stand(db.area,at,RADIUS) or not db.native.in_reach(db.area,at,id,at):
        at=seat_entry(id,slot)
        if not at.is_finite():
            var front:float=boxes[id].box.end.z+RADIUS+.15
            var edge:=seat_pose*Vector3(pos.x,0.,front)
            at=free_spot(db.area,Vector2(edge.x,edge.z))
        db.player=at
        player.position=Vector3(at.x,altitude(at),at.y)
    db.heading=o.yaw
    sit=id
    _seat_id=id
    _seat_slot=slot
    velocity=Vector2.ZERO
    _seating.begin(player,seat_pose*pos,o.yaw,true,animate)
    if not animate:_fit_desk()

func _fit_desk():
    if not nodes.has(desk_keyboard):return
    var pc=nodes.get(db.objects[desk_keyboard].get("computer",""))
    if not player.fit_desk(nodes[sit],nodes[desk_keyboard],seat_offset(db.objects[sit].kind),pc):desk_keyboard=""

func stand(immediate:=false):
    if not sit and not (immediate and _seating.moving):return
    player.leave_desk()
    sit=""
    desk_keyboard=""
    var at:=free_spot(db.area,db.player)
    db.player=at
    var from:=Vector2(player.position.x,player.position.z)
    var animate:=not immediate and (at.distance_squared_to(from)>.0001 or _seating.weight>.001)
    if not animate:
        db.heading=player.rotation.y
        _seat_id=""
    _seating.begin(player,Vector3(at.x,altitude(at),at.y),db.heading,false,animate)

func dismount() -> void:
    if not ride:return
    var vehicle = ride
    ride = null
    vehicle.park()

func free_spot(where:String,at:Vector2)->Vector2:
    var size:Vector2=db.dimensions(where)
    for ring in 33:
        var radius:=ring*.24
        var samples:=1 if ring==0 else 16+ring*2
        for index in samples:
            var p:Vector2=at+Vector2.DOWN.rotated(index*TAU/samples)*radius
            if db.outdoors(where) and not bay.can_walk(p):continue
            if not db.outdoors(where):p=p.clamp(-size+Vector2.ONE*.404,size-Vector2.ONE*.404)
            if not db.outdoors(where) and not walkable(where,p,RADIUS):continue
            if db.native.can_stand(where,p,RADIUS+.028):return p
    # The beach and the protected interior entrance cannot be built over.
    return Vector2(0,16.5) if db.outdoors(where) else Vector2(0,size.y-.82)

func arrive(where:String,at:Vector2,facing:float,reset_angle:=true):
    if not db.area_available(where):return
    dismount()
    screen_view.clear()
    footpath.cancel()
    stand(true)
    var previous: String = db.area
    var same := where == previous
    var origin: String = db.location_instance_of(previous)
    if origin != db.location_instance_of(where):
        var returns: Dictionary = db.settings.get_or_add("location_returns", {})
        var saved := [previous, db.player.x, db.player.y, db.heading]
        returns[origin] = saved
        if db.location_of(previous) == "island": returns.island = saved
    db.area=where
    if db.hand and not db.item_available(db.hand):db.hand=""
    db.player=free_spot(where,at)
    db.heading=facing
    velocity=Vector2.ZERO
    if not same:rebuild()
    else:_resolve_pose()
    if reset_angle:
        orbit=0.
        reset_walking_view()
    plan_center=db.player
    snap_view()
    db.remember(true)
    if not same: area_changed.emit(previous, where)

func entrance(id:String)->Vector2:
    return Vector2(0.,db.dimensions(id).y-1.16)

func destination(id:String,inside:=false)->Dictionary:
    if not db.objects.has(id):return {}
    var anchor_id:String=db.outermost(id)
    if not db.objects.has(anchor_id):return {}
    var anchor:Dictionary=db.objects[anchor_id]
    if not db.area_available(anchor.area):return {}
    if inside and db.spec(id).get("room",false) and not anchor.holder:
        return {"area":id,"spot":entrance(id),"yaw":0.,"id":id,"inside":true}
    var spot=Vector2(anchor.x,anchor.z)+Vector2(0.,db.spec(anchor_id).size[1]*.5+.85).rotated(-anchor.yaw)
    return {"area":anchor.area,"spot":spot,"yaw":anchor.yaw,"id":id,"anchor":anchor_id}

func land(target:Dictionary):
    var facing:float=target.yaw+PI if target.has("id") else 0.
    arrive(target.area,target.spot,facing)
    if target.yaw!=0.:
        orbit=target.yaw
        snap_view()

func go_to(id:String):
    var target:=destination(id)
    if target:land(target)

func home():
    arrive("bay",Vector2(.16,4.95),0.)

func manipulate_view(relative:Vector2):
    screen_view.clear()
    orbit-=relative.x*Config.number("world.camera","mouse_orbit_sensitivity",.0063,.0001,.05)
    if editing:
        plan_pitch=clampf(plan_pitch+relative.y*Config.number("world.camera","builder_tilt_sensitivity",.198,.001,1.),17.,85.)
    else:
        pitch=clampf(pitch+relative.y*Config.number("world.camera","mouse_tilt_sensitivity",.152,.001,1.),7.,64.)

func dolly(steps:float):
    screen_view.clear()
    if editing:
        var factor:=Config.number("world.camera","builder_zoom_step",1.104,1.01,2.)
        plan_zoom=clamp_zoom(clamp_zoom(plan_zoom,BUILDER_CAMERA)*pow(factor,steps),BUILDER_CAMERA)
    else:
        var factor:=Config.number("world.camera","zoom_step",1.135,1.01,2.)
        zoom=clamp_zoom(clamp_zoom(zoom)*pow(factor,steps))

func toggle(id:String)->String:
    if not db.objects.has(id):return ""
    var o:Dictionary=db.objects[id].duplicate(true)
    if o.kind in ["door","gate"]:
        o.open=not o.open
        var problem:String=db.change({"put":[o]})
        if problem:return problem
        # Details can toggle a door in a different room or on another
        # island. Its saved state will be used on the next visit.
        if not nodes.has(id):return ""
        var obj:Node3D=nodes[id]
        var start:=0. if o.open else 1.
        Props.Kit.set_open(obj,start)
        if o.open:sliding[id]={"at":Vector2(o.x,o.z),"yaw":o.yaw,"half":db.catalog[o.kind].size[1]*.5}
        var tween=obj.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
        tween.tween_method(func(v):Props.Kit.set_open(obj,v),start,1.-start,Config.number("world.animation","door_seconds",.32,.05,3.))
        tween.tween_callback(func():sliding.erase(id))
    elif o.kind in ["lamp_desk","wall_light","fan"]:
        o.lit=not o.get("lit",o.kind!="fan")
        return db.change({"put":[o]})
    return ""

func open_case(id:String):
    if id==lid:return
    var old:=lid
    lid=id
    _move_lid(old)
    _move_lid(id)

# Players and multiple visitors can inspect one chest at once. Only the
# last reader closes it. Neither ownership nor the animation changes storage.
func search_case(id:String,opening:bool):
    var previous:int=_searches.get(id,0)
    var count:int=previous+(1 if opening else -1)
    if count>0:_searches[id]=count
    else:_searches.erase(id)
    if id!=lid and (previous==0 or count==0):_move_lid(id)

func _move_lid(id:String):
    if not nodes.has(id) or not db.objects.has(id):return
    var node:Node3D=nodes[id]
    var kind:String=db.objects[id].kind
    var opened:=id==lid or _searches.has(id)
    if kind=="cabinet" or db.spec(id).get("storage_fixture")=="cabinet":
        if opened:Props.Cabinet.file(node)
        return
    if kind!="case" and not kind in Props.Interiors.DRAWERS:return
    if _lid_tweens.has(id) and _lid_tweens[id].is_valid():_lid_tweens[id].kill()
    var tween:=node.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
    _lid_tweens[id]=tween
    if kind=="case":
        tween.tween_property(node.get_node("Lid"),"rotation:x",-1.41 if opened else 0.,Config.number("world.animation","chest_seconds",.34,.05,3.))
    else:
        var current=(node as MeshInstance3D).get_instance_shader_parameter("drawer")
        var begin:float=0. if current==null else current
        tween.tween_method(func(v):Props.Interiors.set_open(node,v),begin,1. if opened else 0.,Config.number("world.animation","drawer_seconds",.38,.05,3.))
