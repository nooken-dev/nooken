extends "res://qa/check.gd"
## Actual physics, camera projection and controls on the original landscape.
## -- --route only runs after private-display.sh has isolated the client host.

func tick(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func start(surface: Shell) -> void:
	ui = surface
	host = ui.session
	output = OS.get_environment("PUFFIN_WORKSPACE_QA")
	if not output.ends_with("/qa"):
		get_tree().quit(2)
		return
	var world := ui.field
	var character := world.body
	var camera := world.camera
	var bridge := world.bridge
	await tick(25)
	var origin := character.position
	check(character.is_on_floor(),"spawn on ground")
	press(KEY_W,true)
	await tick(37)
	press(KEY_W,false)
	await tick(15)
	var stride := origin.z - character.position.z
	check(stride>1.9 and stride<2.4,"W walks forward")
	var h := character.position.y
	tap(KEY_SPACE)
	await tick(18)
	check(character.position.y>h+0.81,"jump")
	await tick(33)
	check(character.is_on_floor() and absf(character.position.y-h)<0.05,"land")
	press(KEY_RIGHT,true)
	await tick(15)
	press(KEY_RIGHT,false)
	check(world.yaw < -0.34,"keyboard camera orbit")
	tap(KEY_HOME)
	await tick(14)
	check(origin.distance_to(character.position)<0.05 and world.yaw==0,"home")
	for i in 3:
		var name_of_desk: String = world.sites.SPACE_NAMES[i]
		tap(KEY_1+i,true,true)
		tap(KEY_J,true,true)
		await tick(32)
		var station := world.sites.stations[i]
		check(ui.near==i and character.is_on_floor(),"arrive at "+name_of_desk)
		var monitor := station.display.global_position
		var point := camera.unproject_position(monitor)
		check(camera.is_position_in_frustum(monitor) and world.sites.hit(camera,point)==i,"can point at "+name_of_desk)
		check(world.actor.visible and camera.position.y>world.hill.level(camera.position.x,camera.position.z),"shoulder camera at "+name_of_desk)
		await shot(name_of_desk.to_lower())
		tap(KEY_E)
		await pause()
		check(ui.popup=="apps" and ui.desks.active_space==i,"activate "+name_of_desk)
		tap(KEY_ESCAPE)
		await tick(5)
		press(KEY_W,true)
		await tick(59)
		press(KEY_W,false)
		await tick(14)
		var local := station.to_local(character.position)
		check(local.z>0.44 and local.z<1.2 and absf(local.x)<0.61,"workbench stops walk at "+name_of_desk)
	var bank := world.get_node("Ridge") as StaticBody3D
	var grove := world.get_node("Grove") as StaticBody3D
	check(grove.get_child_count()>12,"cypress grove has trunk colliders")
	var rocks := 0
	for child: Node in bank.get_children():
		if child is CollisionShape3D and child.shape is SphereShape3D:
			rocks += 1
	check(rocks>=22,"boulders have collision")
	var span := bridge.WEST.distance_to(bridge.EAST)
	var west := -bridge.basis.x
	var walk_yaw := atan2(-west.x,-west.z)
	var entry := bridge.to_global(Vector3(span-5.98,0,0))
	world.relocate(entry,walk_yaw)
	await tick(26)
	check(character.is_on_floor() and bridge.above(character.position),"bridge entrance")
	await shot("viaduct")
	press(KEY_SHIFT,true)
	press(KEY_W,true)
	var deck := true
	for i in 380:
		await tick(1)
		if absf(character.position.y-bridge.WEST.y)>0.11:
			deck = false
		if bridge.to_local(character.position).x<3.35:
			break
	press(KEY_W,false)
	press(KEY_SHIFT,false)
	await tick(19)
	var pos := bridge.to_local(character.position)
	print("Bridge end ",pos)
	check(deck and pos.x<3.6 and pos.x>1.75 and absf(pos.z)<0.26,"run west across all six arches")
	world.relocate(bridge.to_global(Vector3(1.4,0,2.4)),walk_yaw+PI*0.5)
	await tick(16)
	press(KEY_W,true)
	await tick(68)
	press(KEY_W,false)
	await tick(20)
	pos = bridge.to_local(character.position)
	check(pos.z>4.09 and pos.z<4.95 and character.is_on_floor(),"Lookout has a continuous railing")
	world.relocate(bridge.to_global(Vector3(2.25,0,0)),walk_yaw+PI)
	await tick(19)
	press(KEY_SHIFT,true)
	press(KEY_W,true)
	for i in 417:
		await tick(1)
		if bridge.to_local(character.position).x>=span-3.9:
			break
	press(KEY_W,false)
	press(KEY_SHIFT,false)
	await tick(20)
	pos = bridge.to_local(character.position)
	print("Bridge return ",pos)
	check(pos.x>=span-4.15 and character.is_on_floor(),"return to the observatory")
	world.relocate(bridge.to_global(Vector3(21,0,0)),walk_yaw)
	await tick(23)
	press(KEY_A,true)
	await tick(53)
	press(KEY_A,false)
	await tick(11)
	pos = bridge.to_local(character.position)
	check(absf(pos.z)>1.06 and absf(pos.z)<1.41 and character.is_on_floor(),"parapets stop sideways movement")
	tap(KEY_HOME)
	await tick(26)
	check(character.position.distance_to(origin)<0.1 and world.actor.visible,"return home")
	finish()
