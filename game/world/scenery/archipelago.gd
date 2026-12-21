extends Node3D
## Lighthouse headland, spring, off-shore islands and animated sky life.

const Config := preload("res://config/game_config.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const Flight := preload("res://world/ecology/flight_path.gd")
const FALL := preload("res://world/scenery/fall.gdshader")
const FOAM := preload("res://world/scenery/foam.gdshader")
const SHOREWASH := preload("res://world/scenery/shorewash.gdshader")
const SPRAY := preload("res://world/scenery/spray.gdshader")
const FLIGHT := preload("res://world/scenery/flight.gdshader")
const EMBERS := preload("res://world/scenery/fireflies.gdshader")
const CLOUD := preload("res://world/scenery/cloud.gdshader")
const HEADLAND := Vector3(2.1,0.,-30.3)
var _rng := RandomNumberGenerator.new()
var _flight_rng := RandomNumberGenerator.new()
var _tide := -.83
var _surfaces: Array[ShaderMaterial] = []
var _wash: ShaderMaterial
var _plane: PlaneMesh
var _clouds := Node3D.new()
var _birds: Array[MeshInstance3D] = []
var _gull_flights: Array[Flight] = []
var _meadow_wings := MultiMeshInstance3D.new()
var _wildlife := true
var _glow := MultiMeshInstance3D.new()
var _beacon := SpotLight3D.new()
var _harbor := OmniLight3D.new()
var _boat_time := 0.
var _cloud_time := 0.
var _beacon_time := 0.
var _scenery_speed := 1.
var _cloud_speed := 1.
var _beacon_speed := 1.
var _boat_speed := 1.
var _precipitation := Vector2.ZERO
var _native := true
var _homeland: Array[Node3D] = []
var _evening := 0.
var _boats: Array[Node3D] = []
const MOORINGS := [
	Vector4(3.393,27.591,0.,1.),Vector4(-13.8,-29.76,.48,1.061),
	Vector4(9.951,32.677,-.274,.914),Vector4(-33.286,-2.047,1.251,.953),
	Vector4(31.135,-8.84,1.521,1.04)]
const GULL_RANGES := [
	Vector4(2.2,-24.73,6.34,.25),Vector4(5.34,-24.14,5.31,.128),
	Vector4(-4.,25.46,4.52,1.18),Vector4(10.54,25.02,4.94,.717)
]
const MEADOWS := [
	Vector2(-6.4,-16.7),Vector2(3.8,-16.55),Vector2(-15.45,-15.74),
	Vector2(20.41,-8.8),Vector2(20.22,4.4),Vector2(-20.43,-5.9),
	Vector2(-20.64,10.32),Vector2(4.37,16.78),Vector2(-3.41,16.29)
]


func setup(land: Node3D) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.seed = 991225
	_tide = land.TIDE
	_wash = _skin(FOAM)
	_plane = PlaneMesh.new()
	_plane.subdivide_width = 8
	_plane.subdivide_depth = 6
	_landmark()
	_horizon()
	for item: Node3D in get_children():
		_homeland.append(item)
	_reefs(land)
	_ground_detail(land)
	for i in MOORINGS.size():
		var berth: Vector4 = MOORINGS[i]
		var at := Vector3(berth.x,_tide,berth.y)
		var ship := _body("dinghy" if i==0 else "sloop",at,berth.w,berth.z)
		_boats.append(ship)
		_wake(at,Vector2(1.29,2.569) if i==0 else Vector2(2.82,1.439),berth.z)
	_sky_life()
	_nightfall()
	_configure_motion()
	_configure_ocean()
	Config.watch(self,["world.scenery"],_configure_motion)
	Config.watch(self,["world.ocean"],_configure_ocean)


func _configure_ocean() -> void:
	var speed := Config.number("world.ocean","wave_speed",1.,0.,4.)
	var height := Config.number("world.ocean","wave_height",1.,0.,2.)
	for mat in _surfaces:
		if mat.shader in [FOAM,SHOREWASH]:
			mat.set_shader_parameter("wave_speed",speed)
			mat.set_shader_parameter("wave_height",height)


func _configure_motion() -> void:
	_scenery_speed = Config.number("world.scenery","wildlife_motion",1.,0.,4.)
	_cloud_speed = Config.number("world.scenery","cloud_drift",1.,0.,4.)
	_beacon_speed = Config.number("world.scenery","lighthouse_rotation",1.,0.,4.)
	_boat_speed = Config.number("world.scenery","boat_rocking",1.,0.,4.)
	_beacon.light_color = Config.color("world.scenery","lighthouse_color",Color("ffd987"))
	_harbor.light_color = Config.color("world.scenery","pier_lantern_color",Color("ffb063"))
	for mat in _surfaces:
		if mat.shader == FLIGHT:
			mat.set_shader_parameter("motion_speed",_scenery_speed)
	set_time(_evening)


func set_time(night: float) -> void:
	_evening = night
	_beacon.visible = _native and night > .26
	_beacon.light_energy = night*Config.number("world.scenery","lighthouse_energy",4.846,0.,12.)
	_harbor.visible = night > .04
	_harbor.light_energy = night*Config.number("world.scenery","pier_lantern_energy",1.19,0.,8.)
	_wildlife_visibility()
	for mat in _surfaces:
		mat.set_shader_parameter("evening",night)


func set_wildlife(enabled: bool) -> void:
	if _wildlife != enabled:
		_wildlife = enabled
		_wildlife_visibility()


func _wildlife_visibility() -> void:
	_glow.visible = _wildlife and _evening>.43 and _precipitation.is_zero_approx()
	for bird in _birds:
		bird.visible = _wildlife and _evening<.86
	_meadow_wings.visible = _wildlife and _evening<.69 and _precipitation.is_zero_approx()


func set_home(enabled: bool) -> void:
	if _native == enabled:
		return
	_native = enabled
	for item in _homeland:
		item.visible = enabled
	_beacon.visible = enabled and _evening > .26


func set_weather(amount: Vector2) -> void:
	if _precipitation == amount:
		return
	_precipitation = amount
	for mat in _surfaces:
		if mat.shader == CLOUD:
			mat.set_shader_parameter("precipitation",amount)
	set_time(_evening)


func _skin(shader: Shader) -> ShaderMaterial:
	var skin := ShaderMaterial.new()
	skin.shader = shader
	_surfaces.append(skin)
	return skin


func _body(kind: String, at: Vector3, size: float = 1., angle: float = 0., shade: bool = true) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.name = kind.to_pascal_case()
	obj.mesh = Pieces.mesh_for(kind)
	obj.material_override = Pieces.material_for(0, obj.mesh)
	obj.position = at
	obj.rotation.y = angle
	obj.scale = Vector3.ONE*size
	if not shade:
		obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(obj)
	return obj


func _wake(at: Vector3, extent: Vector2, angle: float, pool := false) -> void:
	var ring := MeshInstance3D.new()
	ring.name = "Wash"
	ring.mesh = _plane
	ring.position = at + Vector3.UP*.043
	ring.rotation.y = angle
	ring.scale = Vector3(extent.x,1.,extent.y)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if pool:
		var head := _skin(FOAM)
		head.set_shader_parameter("plunge",true)
		ring.material_override = head
	else:
		ring.material_override = _wash
	add_child(ring)


func _landmark() -> void:
	_body("headland",HEADLAND)
	var wash := _body("waterline",HEADLAND + Vector3.UP*(_tide+.041),1.,0.,false)
	wash.material_override = _skin(SHOREWASH)
	var fall := MeshInstance3D.new()
	fall.name = "Spring"
	add_child(fall)
	fall.position = HEADLAND
	fall.mesh = _spring_mesh()
	fall.material_override = _skin(FALL)
	fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var foot := HEADLAND+Vector3(0.,_tide,1.52)
	_wake(foot,Vector2(3.66,2.214),.012,true)
	# The first walk north reveals all three effects at once. Let Godot
	# build their pipelines behind the loading screen, even if the camera
	# starts just south of the falls. Restore normal culling after the draw.
	for effect: GeometryInstance3D in [wash,fall,_spray(foot)]:
		RenderingServer.frame_post_draw.connect(
			effect.set_extra_cull_margin.bind(effect.extra_cull_margin),CONNECT_ONE_SHOT)
		effect.extra_cull_margin = 96.


func _spring_mesh() -> ArrayMesh:
	# The path follows the surface water over the lip, then accelerates outward.
	# Each row is (local Z, altitude, texture distance, half-width).
	var path := [
		[-4.38,2.528,-4.64,1.869],[-.17,2.528,-.435,1.406],
		[.16,2.521,-.119,1.391],[.329,2.49,.04,1.365],
		[.455,2.422,.187,1.361],[.562,2.321,.335,1.327],
		[.646,2.183,.508,1.311],[.786,1.83,.869,1.289],
		[.937,1.368,1.345,1.273],[1.106,.833,1.907,1.302],
		[1.26,.231,2.524,1.339],[1.412,-.414,3.199,1.374],
		[1.525,-.953,3.754,1.483]]
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var width := 49
	for i in path.size():
		var row: Array = path[i]
		var a: Array = path[maxi(i-1,0)]
		var b: Array = path[mini(i+1,path.size()-1)]
		var normal := Vector3(0.,b[0]-a[0],a[1]-b[1]).normalized()
		for j in width:
			var s := float(j)/(width-1)
			points.append(Vector3((s*2.-1.)*row[3],row[1],row[0]))
			normals.append(normal)
			uv.append(Vector2(s,row[2]))
			if i+1 < path.size() and j+1 < width:
				var p := i*width+j
				var q := p+width
				indices.append_array(PackedInt32Array([p,p+1,q+1,p,q+1,q]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


func _spray(foot: Vector3) -> MultiMeshInstance3D:
	var puffs := MultiMesh.new()
	puffs.transform_format = MultiMesh.TRANSFORM_3D
	puffs.use_custom_data = true
	var sphere := SphereMesh.new()
	sphere.radial_segments = 9
	sphere.rings = 5
	puffs.mesh = sphere
	puffs.instance_count = 86
	for i in puffs.instance_count:
		var drop := i >= 33
		var extent := _rng.randf_range(.045,.126) if drop else _rng.randf_range(.293,.68)
		var pos := Vector3(_rng.randf_range(-1.45,1.45),.127,_rng.randf_range(-.319,.52))
		puffs.set_instance_transform(i,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*extent),pos))
		puffs.set_instance_custom_data(i,Color(_rng.randf(),float(drop),extent,1.))
	var spray := MultiMeshInstance3D.new()
	spray.name = "Spray"
	spray.multimesh = puffs
	spray.position = foot
	spray.material_override = _skin(SPRAY)
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spray.extra_cull_margin = 1.
	add_child(spray)
	return spray


func _horizon() -> void:
	for i in 17:
		var angle := TAU*(i+.192)/17.
		var pos := Vector3(cos(angle),0.,sin(angle))*_rng.randf_range(76.,103.)
		var hill := _body("ridge",pos,_rng.randf_range(.91,1.587),PI*.5-angle,false)
		hill.scale.y *= _rng.randf_range(.57,1.023)
	for i in 11:
		var angle := TAU*(i+.121)/11.
		var pos := Vector3(cos(angle),0.,sin(angle))*_rng.randf_range(44.,68.)
		_body("islet",pos,_rng.randf_range(.831,1.656),_rng.randf_range(0.,TAU),false)


func _reefs(land: Node3D) -> void:
	for i in 19:
		var angle := TAU*(i+.23)/19.
		var edge: Vector2 = land._coast(angle)
		if absf(edge.x) < 5.9 and edge.y > 0.:
			continue
		if absf(edge.x-HEADLAND.x) < 8. and edge.y < 0.:
			continue
		var size := _rng.randf_range(.37,1.49)
		var pos: Vector2 = edge + edge.normalized()*(land._beach_width(angle)+size*2.148+_rng.randf_range(.51,3.42))
		var at := Vector3(pos.x,_tide,pos.y)
		var rotation := _rng.randf_range(0.,TAU)
		_body("shoal",at,size,rotation)
		_wake(at,Vector2(2.571,2.119)*size,rotation)


func _ground_detail(land: Node3D) -> void:
	# Separate batches let the renderer cull shore details by view.
	for sector in 12:
		var mounts: Dictionary = {"verge":[],"shingle":[],"starfish":[]}
		for s in 12:
			var angle := (sector + (s+_rng.randf())/12.)*TAU/12.
			var edge: Vector2 = land._coast(angle)
			if absf(edge.x) < 1.84 and edge.y > 0.:
				continue
			var outward := edge.normalized()
			var grass := edge - outward*_rng.randf_range(.472,1.246)
			if absf(grass.x) > 19.69 or absf(grass.y) > 15.69:
				var size := _rng.randf_range(.591,1.283)
				mounts.verge.append(_mount(grass,size,land))
			if _rng.randf() < .843:
				var sand: Vector2 = edge + outward*land._beach_width(angle)*_rng.randf_range(.335,.806)
				var kind := "starfish" if _rng.randf() < .194 else "shingle"
				mounts[kind].append(_mount(sand,_rng.randf_range(.753,1.239),land))
		for kind: String in mounts:
			var group: Array = mounts[kind]
			if group.is_empty():
				continue
			var batch := MultiMesh.new()
			batch.mesh = Pieces.mesh_for(kind)
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.instance_count = group.size()
			for i in group.size():
				batch.set_instance_transform(i,group[i])
			var detail := MultiMeshInstance3D.new()
			detail.multimesh = batch
			detail.name = "%s%d"%[kind.to_pascal_case(),sector]
			detail.material_override = Pieces.material_for(sector%3 if kind=="verge" else 0, batch.mesh)
			if kind != "verge":
				detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(detail)


func _mount(point: Vector2, size: float, land: Node3D) -> Transform3D:
	var y: float = land.ground_height(point)
	var dx: float = land.ground_height(point+Vector2(.09,0.))-land.ground_height(point-Vector2(.09,0.))
	var dz: float = land.ground_height(point+Vector2(0.,.09))-land.ground_height(point-Vector2(0.,.09))
	var up := Vector3(-dx,.18,-dz).normalized()
	var tilt := Basis(Quaternion(Vector3.UP,up))
	var turn := Basis(Vector3.UP,_rng.randf_range(0.,TAU))
	return Transform3D((tilt*turn).scaled(Vector3.ONE*size),Vector3(point.x,y-.004,point.y))


func _sky_life() -> void:
	_clouds.name = "Cumulus"
	add_child(_clouds)
	var cumulus := _skin(CLOUD)
	for i in 29:
		var angle := (i+_rng.randf_range(-.29,.29))*TAU/29.
		var pos := Vector3(cos(angle),0.,sin(angle))*_rng.randf_range(63.,94.)
		pos.y = _rng.randf_range(8.,19.43)
		var puff := _body("cloud",pos,_rng.randf_range(1.56,4.073),-angle+PI*.5,false)
		puff.scale.x *= _rng.randf_range(1.12,1.79)
		puff.scale.y *= _rng.randf_range(.811,1.046)
		puff.material_override = cumulus
		puff.reparent(_clouds,false)
	var wings := _skin(FLIGHT)
	var flutter := _skin(FLIGHT)
	flutter.set_shader_parameter("butterfly",true)
	for i in GULL_RANGES.size():
		var area: Vector4 = GULL_RANGES[i]
		var at := Vector3(area.x+_flight_rng.randf_range(-area.z,area.z),2.+area.w,area.y)
		var bird := _body("gull",at,.814+i*.053,0.,false)
		bird.material_override = wings
		bird.set_instance_shader_parameter("offset",_flight_rng.randf_range(0.,10.))
		bird.extra_cull_margin = .31
		_birds.append(bird)
		var flight := Flight.new()
		flight.reset(at)
		_gull_course(flight,area)
		_gull_flights.append(flight)
	var meadow_wings := MultiMesh.new()
	meadow_wings.transform_format = MultiMesh.TRANSFORM_3D
	meadow_wings.use_custom_data = true
	meadow_wings.mesh = Pieces.mesh_for("butterfly")
	meadow_wings.instance_count = MEADOWS.size()
	for i in MEADOWS.size():
		var meadow: Vector2 = MEADOWS[i]
		var size := _rng.randf_range(.73,1.049)
		var at := Vector3(meadow.x,.72,meadow.y)
		meadow_wings.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ONE*size),at))
		meadow_wings.set_instance_custom_data(i,Color(_flight_rng.randf(),_flight_rng.randf(),0.,0.))
	_meadow_wings.name = "Meadow butterflies"
	_meadow_wings.material_override = flutter
	_meadow_wings.multimesh = meadow_wings
	_meadow_wings.extra_cull_margin = 1.72
	_meadow_wings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_meadow_wings.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_meadow_wings)
	_process(0.)


func _gull_course(flight: Flight, area: Vector4) -> void:
	var heading := flight.velocity.normalized()
	var target := flight.point
	var best := -INF
	for i in 5:
		var reach := _flight_rng.randf_range(-1.38,1.38)*area.z
		var candidate := Vector3(area.x+reach,_flight_rng.randf_range(1.67,3.57)+area.w,
			area.y+_flight_rng.randf_range(-1.7,3.2))
		var travel := candidate-flight.point
		var score := minf(1.3,travel.length()*.18)+heading.dot(travel.normalized())*.42+_flight_rng.randf()*.41
		if score>best:
			best = score
			target = candidate
	var bend := Vector3(0.,_flight_rng.randf_range(-.26,.89),_flight_rng.randf_range(-1.24,1.51))
	flight.aim(target,maxf(1.9,flight.point.distance_to(target)/_flight_rng.randf_range(1.13,2.21)),bend)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_boat_time += delta*_boat_speed
	_cloud_time += delta*_cloud_speed
	_beacon_time += delta*_beacon_speed
	_clouds.rotation.y = .00194*_cloud_time
	_beacon.rotation.y = _beacon_time*.577
	for i in _boats.size():
		var swaying := sin(_boat_time*1.421+float(i)*1.946)
		_boats[i].position.y = _tide+.041*swaying
		_boats[i].rotation.x = .0173*swaying
		_boats[i].rotation.z = .041*cos(_boat_time*1.48+i)
	if _wildlife and _scenery_speed>0.:
		var dt := minf(delta,.066)*_scenery_speed
		for i in _birds.size():
			var bird := _birds[i]
			if not bird.visible:
				continue
			var flight := _gull_flights[i]
			if flight.finished():
				_gull_course(flight,GULL_RANGES[i])
			flight.advance(dt)
			bird.position = flight.point
			flight.orient(bird,dt,2.9)


func _nightfall() -> void:
	var glints := MultiMesh.new()
	glints.transform_format = MultiMesh.TRANSFORM_3D
	glints.use_custom_data = true
	var sprite := QuadMesh.new()
	sprite.size = Vector2.ONE*.269
	glints.mesh = sprite
	glints.instance_count = 64
	for i in glints.instance_count:
		var corner: Vector2 = MEADOWS[i%MEADOWS.size()]
		var pos := Vector3(corner.x+_rng.randf_range(-1.236,1.236),_rng.randf_range(.343,1.246),corner.y+_rng.randf_range(-1.156,1.167))
		glints.set_instance_transform(i,Transform3D(Basis.IDENTITY,pos))
		glints.set_instance_custom_data(i,Color(_rng.randf(),_rng.randf_range(.672,1.14),0.,1.))
	_glow.name = "Fireflies"
	_glow.multimesh = glints
	_glow.extra_cull_margin = .77
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.material_override = _skin(EMBERS)
	add_child(_glow)
	_beacon.name = "LighthouseBeam"
	_beacon.position = HEADLAND + Vector3(-4.938,5.872,-1.608)
	_beacon.rotation.x = -.52
	_beacon.spot_angle = 8.5
	_beacon.spot_range = 16.5
	_beacon.spot_attenuation = .59
	add_child(_beacon)
	_harbor.name = "PierLantern"
	_harbor.position = Vector3(-2.252,.456,28.84)
	_harbor.omni_range = 3.126
	add_child(_harbor)
