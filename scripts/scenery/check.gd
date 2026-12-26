extends SceneTree
## Isolated QA for the mesh catalogue, island footprint, motion masks and lighting.
## See README.md. Run with -- benchmark for the optional moving-camera workload.

const Pieces := preload("res://world/scenery/pieces.gd")
const Bay := preload("res://world/scenery/bay.gd")
const ARTS := ["pear_tree","fir","flowers","bush","rock","fence","house","shop","lamp","mailbox"]
var bay := Bay.new()
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(success: bool, reason: String) -> void:
	if not success:
		failures.append(reason)
		push_error(reason)


func _run() -> void:
	var start := Time.get_ticks_usec()
	root.add_child(bay)
	bay.setup()
	var initial_children := bay.get_child_count()
	bay.setup()
	print("Terrain initialization took %.2f ms"%[(Time.get_ticks_usec()-start)/1000.])
	_check(bay.get_node_or_null("Tide") != null,"Missing tide")
	_check(bay.get_child_count()==initial_children and bay.get_node_or_null("Region")!=null,"Scene should be created exactly once")
	_ground()
	_catalogue()
	if OS.get_cmdline_user_args().has("benchmark"):
		_check(DisplayServer.get_name() != "headless","Benchmark requires rendered frames")
		if failures.is_empty():
			await _benchmark()
	bay.free()
	print("Landside scenery failures = ",failures.size())
	quit(1 if failures else 0)


func _ground() -> void:
	var invalid := 0
	for x in range(-190,191):
		for z in range(-150,151):
			var pt := Vector2(x,z)*.1
			if not bay.can_walk(pt) or not is_zero_approx(bay.ground_height(pt)):
				invalid += 1
	_check(invalid == 0,"The buildable rectangle must be dry and level")
	var blocked := 0
	for i in range(2864):
		var pt := Vector2(0.,.01*i)
		if not bay.can_walk(pt):
			blocked += 1
		if pt.y >= 20. and absf(bay.ground_height(pt)-Bay.PIER_LEVEL) > .001:
			blocked += 1
	_check(blocked == 0,"The complete south jetty must be accessible")
	for angle in range(360):
		_check(not bay.can_walk(Vector2.from_angle(deg_to_rad(float(angle)))*42.),"Deep water must be blocked")
	# Crossing onto the raised deck from halfway down the beach caused a 26 cm jump.
	var tallest_step := 0.
	for side in [-1.,1.]:
		for i in 151:
			var edge := Vector2(1.33 * side,19.8+i*.01)
			var left := edge - Vector2(.05,0.)
			var right := edge + Vector2(.05,0.)
			if bay.can_walk(left) and bay.can_walk(right):
				tallest_step = maxf(tallest_step,absf(bay.ground_height(left)-bay.ground_height(right)))
	print("Steepest step from sand to timber %.1f mm"%(tallest_step*1000.))
	_check(tallest_step < .065,"Entry to pier should be close to the beach level")
	# A standing player has a 0.366 m radius. Check every side and corner post.
	var collisions := 0
	for side in [-1.,1.]:
		for item in [Vector2(1.34,20.523),Vector2(1.34,22.539),Vector2(1.34,24.336),Vector2(1.34,26.082),
					 Vector2(2.252,26.344),Vector2(2.252,28.84)]:
			var post: Vector2 = item*Vector2(side,1.)
			for angle in 72:
				var p := post+Vector2.from_angle(TAU*angle/72.)*(Bay.BODY_RADIUS+.15)
				if bay.can_walk(p):
					collisions += 1
	_check(collisions==0,"Pier posts intrude into the walkable area")
	var data := (bay.get_node("Meadow") as MeshInstance3D).mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var worst := 0.
	for i in range(0,indices.size(),3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		for p: Vector3 in [(a+b+c)/3.,a*.074+b*.719+c*.207,a*.441+b*.121+c*.438]:
			worst = maxf(worst,absf(bay._land_height(Vector2(p.x,p.z))-p.y))
	_check(worst<.0005,"Ground must agree with rendered triangle heights within 0.5 mm")
	print("114681 building points, 2864 pier points, 864 post clearances, %d mesh samples. Maximum error %.3f mm"%[indices.size(),worst*1000.])


func _catalogue() -> void:
	for kind: String in ARTS:
		var shared := Pieces.mesh_for(kind)
		_check(shared!=null and shared.get_surface_count()==1,"Expected a single draw surface for "+kind)
		var bounds := shared.get_aabb()
		_check(bounds.position.y<.016 and bounds.end.y>0.,"Asset must touch the ground "+kind)
		for style in 6:
			var item := Pieces.make(kind,style) as MeshInstance3D
			_check(item.mesh == shared and item.material_override == Pieces.material_for(style,shared),"Expected shared resources "+kind)
			if kind in ["house","shop"]:
				_check(bounds.size.x < 5.81 and bounds.end.z < 2.25,"Building extends too far past its plot")
				Pieces.set_open(item,.5)
				if DisplayServer.get_name() != "headless":
					_check(is_equal_approx(float(item.get_instance_shader_parameter("door_open")),.5),"Door instance override failed")
				Pieces.set_open(item,0.)
			item.free()
		if kind in ["house","shop"]:
			var arrays := shared.surface_get_arrays(0)
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var moving := 0
			for v in uv:
				if v.y < -.5:
					moving += 1
			_check(moving > 400,"Missing door hardware motion mask "+kind)
	# Repeatedly building and discarding previews should not leave stale references.
	for i in 257:
		var preview := Pieces.make("lamp")
		preview.free()
	_check(Pieces.lamps.size() <= 32,"Released light previews should be discarded at a fixed time of day")
	var test := Pieces.make("lamp")
	bay.add_child(test)
	bay.set_time(1.)
	_check(Pieces.lamps.size()==1,"Stale lamp references")
	var glow := Pieces.lamps.back().get_ref() as OmniLight3D
	_check(glow.visible and glow.light_energy>0.,"Lantern must come on at dusk")
	bay.set_time(0.)
	_check(not glow.visible,"Lantern should switch off by day")
	test.free()
	var beyond := bay.get_node("Archipelago")
	for boat: Node3D in beyond._boats:
		for child in beyond.get_children():
			if child is MeshInstance3D and child.mesh==Pieces.mesh_for("shoal"):
				_check(boat.position.distance_to(child.position)>4.42,"Boat approaches a reef too closely")
	print("Verified six palettes across all ten building and garden components")


func _populate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11471
	for kind in ["house","shop","pear_tree","fir","bush","rock","flowers","mailbox","lamp","fence"]:
		var count: int = {"house":3,"shop":1,"pear_tree":24,"fir":20,"bush":26,"rock":16,"flowers":64,"mailbox":3,"lamp":6,"fence":22}[kind]
		for i in count:
			var obj := Pieces.make(kind,rng.randi_range(0,5))
			root.add_child(obj)
			obj.position = Vector3(rng.randf_range(-17.1,17.1),.0,rng.randf_range(-13.,13.))
			obj.rotation.y = rng.randf_range(-.68,.68)
			if kind=="house":
				obj.position = Vector3(-9.2+9.2*i,0.,-3.)
			if kind=="shop":
				obj.position = Vector3(6.,0.,8.2)
			if kind=="house" or kind=="shop":
				obj.rotation.y = .0


func _benchmark() -> void:
	_populate()
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-47,-36,0)
	sun.light_color = Color("FFF0CE")
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.light_angular_distance = .53
	sun.shadow_blur = 1.22
	sun.directional_shadow_max_distance = 41.
	var scene := WorldEnvironment.new()
	root.add_child(scene)
	var env := Environment.new()
	scene.environment = env
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("C9E3FF")
	env.ambient_light_energy = .58
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = .82
	env.tonemap_white = 5.
	env.ssao_enabled = true
	env.ssao_intensity = 2.
	env.ssao_radius = .7
	env.ssao_power = 1.32
	env.glow_enabled = true
	env.glow_intensity = .46
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 16.
	env.fog_depth_end = 104.
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 38.
	camera.far = 320.
	camera.make_current()
	root.msaa_3d = Viewport.MSAA_4X
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var gpu_times: Array[float] = []
	var viewport := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport,true)
	var times: Array[float] = []
	var draws := 0
	var tris := 0
	var prev := Time.get_ticks_usec()
	var total := 0.
	for i in range(420):
		var t := float(i)*.026
		var target := Vector3(sin(t)*9.74,1.42,-1.1+cos(t)*9.5)
		camera.position = target + Vector3(0.,4.819,7.617).rotated(Vector3.UP,.633*sin(t*.79))
		camera.look_at(target)
		await RenderingServer.frame_post_draw
		RenderingServer.force_sync()
		var now := Time.get_ticks_usec()
		if i >= 90:
			var elapsed := (now-prev)/1000.
			times.append(elapsed)
			gpu_times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
			total += elapsed
			draws = maxi(draws,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			tris = maxi(tris,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		prev = now
	times.sort()
	gpu_times.sort()
	print("GPU duration median %.2f ms, p95 %.2f ms, p99 %.2f ms"%[gpu_times[165],gpu_times[313],gpu_times[326]])
	print("Isolated scenery benchmark ",root.size," 4x MSAA. 185 placed props. 90 warmup, 330 synchronized draws")
	print("Mean %.1f FPS, median %.2f ms, p95 %.2f ms, p99 %.2f ms. Peak draws %d, primitives %d"%[
		times.size()*1000./total,times[165],times[313],times[326],draws,tris])

