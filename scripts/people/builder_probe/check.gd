extends SceneTree
## Exercise the native layout validator, real stage, rendered actor meshes and
## projected clicks. The isolated profile stays under the OS temporary folder.
const State = preload("res://runtime/state.gd")
const Stage = preload("res://world/stage.gd")
const DT := 1. / 120.
const DOOR := "p6"
const WALL := "p4"
const CORNER := Vector2(-1.554, .446)

var db := State.new()
var stage := Stage.new()
var qa_path: String
var checks := 0
var failures := 0
var faces := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func fixture() -> bool:
	if not ClassDB.class_exists("IslandBridge"):
		printerr("Build and import the IslandBridge extension first.")
		return false
	db.native = ClassDB.instantiate("IslandBridge")
	var tmp := OS.get_environment("TEMP")
	if not tmp.is_absolute_path():
		printerr("Set TEMP to an isolated temporary folder.")
		return false
	qa_path = tmp.path_join("PuffinBayBuilderProbe").path_join(db.native.uid())
	print("Probe profile ", qa_path)
	if DirAccess.make_dir_recursive_absolute(qa_path) != OK:
		return false
	db.root = qa_path
	var ready: Dictionary = JSON.parse_string(db.native.configure(qa_path))
	if ready.has("error"):
		printerr(ready.error)
		return false
	db.catalog = JSON.parse_string(db.native.catalog())
	var saved: Dictionary = JSON.parse_string(db.native.load_island())
	if saved.has("error") or saved.revision != 0:
		printerr("Expected a fresh profile.")
		return false
	db.objects = saved.objects
	db.tiles = saved.tiles
	db.settings = {"focus": false}
	db.player = Vector2(2., 7.)
	var pieces := [
		db.create("house", "home", Vector2(-5., -7.)),
		db.create("wall", "corner", Vector2(-2., 1.), PI * .5, 0, "home"),
		db.create("usb", "drive", Vector2(1., -1.45), .0, 0, "home")
	]
	for x in range(-5, 6, 2):
		var kind: String = {-3:"window", 1:"door", 3:"gate", 5:"arch"}.get(x, "wall")
		pieces.append(db.create(kind, "p" + str(x + 5), Vector2(x, .0), .0, 1, "home"))
	var chest := db.create("case", "chest", Vector2.ZERO, .0, 0, "home")
	chest.holder = "bag"
	pieces.append(chest)
	var tiny := db.create("usb", "tiny", Vector2.ZERO, .0, 0, "home")
	tiny.holder = "bag"
	tiny.slot = 1
	pieces.append(tiny)
	var problem := db.change({"put": pieces})
	if problem:
		printerr(problem)
		return false
	db.area = "home"
	db.player = Vector2(2.2, 2.98)
	root.add_child(stage)
	stage.setup(db)
	return true


func run() -> void:
	if not fixture():
		stage.free()
		quit(2)
		return
	var player := stage.player
	check(player._walls != null, "Stage enabled wall clearance")
	if not player._walls:
		quit(1)
		return
	camera()
	await passage()
	sliding()
	contacts()
	under_shelf()
	aisle()
	cutaway()
	scenery()
	builder_eye()
	print("Builder probe ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)


func meshes(owner: Node3D) -> Array:
	var parts := owner.find_children("*", "MeshInstance3D", true, false)
	if owner is MeshInstance3D:
		parts.append(owner)
	return parts


# Test actor triangle edges against the actual woodwork, including objects
# hidden by the cutaway. No collision extent from the fitter is used here.
func conflict(actor: Node3D, ids: Array) -> String:
	var subject := meshes(actor)
	for id in ids:
		for shell: MeshInstance3D in meshes(stage.nodes[id]):
			if not shell.mesh or shell.name == "Shade":
				continue
			var inv := shell.global_transform.affine_inverse()
			var bounds := shell.mesh.get_aabb()
			var tree := shell.mesh.generate_triangle_mesh()
			for part: MeshInstance3D in subject:
				if not part.mesh or not part.is_visible_in_tree() or part.name == "Shade":
					continue
				var tr := inv * part.global_transform
				if not (tr * part.mesh.get_aabb()).intersects(bounds):
					continue
				if not faces.has(part.mesh):
					faces[part.mesh] = part.mesh.get_faces()
				var vertices: PackedVector3Array = tr * faces[part.mesh]
				for i in range(0, vertices.size(), 3):
					for edge in 3:
						var a := vertices[i + edge]
						var b := vertices[i + (edge + 1) % 3]
						if not bounds.has_point(a) and not bounds.intersects_segment(a, b):
							continue
						if tree.intersect_segment(a, b):
							return "%s against %s/%s" % [part.name, id, shell.name]
	return ""


func clear(actor: Node3D, ids: Array, context: String) -> void:
	var hit := conflict(actor, ids)
	check(not hit, context + " " + hit)


func camera() -> void:
	stage.arrive("home", Vector2(5.58, -2.25), .0)
	for angle in [0, 20, 24, 27]:
		stage.orbit = deg_to_rad(angle)
		stage.snap_view()
		var hidden := false
		for panel: MeshInstance3D in meshes(stage.room_shell):
			if not panel.is_visible_in_tree() or not panel.mesh:
				continue
			var eye := panel.to_local(stage.camera.global_position)
			var tree := panel.mesh.generate_triangle_mesh()
			for y in [.15, .61, .94, 1.32, 1.56]:
				var target := panel.to_local(stage.player.global_position + Vector3.UP * y)
				if tree.intersect_segment(eye, target):
					hidden = true
		check(not hidden, "Visible at indoor orbit %d" % angle)


func passage() -> void:
	stage.arrive("home", Vector2(2.2, 2.98), PI)
	stage.pitch = 29.
	stage.zoom = 8.7
	stage.snap_view()
	var floor_hit := stage.camera.unproject_position(Vector3(1., .014, -.95))
	var device_hit := stage.camera.unproject_position(stage.boxes.drive.center)
	check(stage.pick(device_hit) == DOOR, "Closed panel takes precedence")
	check(not stage.toggle(DOOR), "Open the partition")
	await create_timer(.39).timeout
	check(not stage.pick(floor_hit), "Visible floor below the lintel can be clicked")
	check(stage.pick(device_hit) == "drive", "USB reachable through open partition")
	db.player = Vector2(1.33, 1.86)
	stage.player.set_features(0, 0, 4)
	stage._resolve_pose()
	var prior: Vector2 = db.player
	var cross := false
	for i in 120:
		stage.walk(DT, Vector2.UP, true)
		check(db.native.can_stand(db.area, db.player, stage.RADIUS), "Valid motion through doorway")
		check(prior.distance_to(db.player) <= 5.45 * DT + .001, "Physical movement independent of rig")
		prior = db.player
		if absf(db.player.y) < .115:
			clear(stage.player, [DOOR, "p8"], "Wide brim at jamb")
			if not cross:
				check(not stage.toggle(DOOR).is_empty(), "Cannot close over player")
				cross = true
		if db.player.y < -.68:
			break
	check(cross and db.player.y < -.68, "Cross the open partition")
	check(not stage.toggle(DOOR), "Close from far side")
	await create_timer(.39).timeout
	stage.player.set_features(0, 0, 0)


# Step the stage's own cubic opening and closing tweens at 120 Hz, including
# the instant after a db.changed signal rebuilds the associated door mesh.
func sliding() -> void:
	stage.player.set_features(0, 0, 4)
	for entity in [DOOR, "p8"]:
		var centre: float = db.objects[entity].x
		for x in [.0, .26, -.62, .83]:
			stage.arrive("home", Vector2(centre + x, 1.3), PI)
			db.hand = "chest" if not x else "tiny"
			for i in 50:
				stage.walk(DT, Vector2.UP, false)
			for i in 24:
				stage.walk(DT, Vector2.ZERO, false)
			check(absf(db.player.y - .446) < .002, "Standing against " + entity)
			for opening in [true, false]:
				# Return to a previously opened doorway so closing it does not
				# inherit any correction from the earlier closed stance.
				if not opening and not x:
					stage.arrive("home", Vector2(centre, 1.38), PI)
					stage.walk(DT, Vector2.ZERO, false)
					db.player = Vector2(centre, .447)
					stage._resolve_pose()
					for i in 48:
						stage.walk(DT, Vector2.ZERO, false)
					check(stage.player._walls._offset.length() < .01, "Approach an open doorway")
				var before := get_processed_tweens()
				var message := stage.toggle(entity)
				check(not message, "Toggle " + entity + " " + message)
				if message:
					break
				var slides := get_processed_tweens().filter(func(tween): return tween not in before)
				check(slides.size() == 1, "Opening tween")
				if slides.size() != 1:
					break
				var slide: Tween = slides[0]
				slide.pause()
				var worst := .0
				var actor := stage.player
				for i in 41:
					var pos := actor._rig.global_position
					if slide.is_valid():
						slide.custom_step(DT)
					stage.walk(DT, Vector2.ZERO, false)
					worst = maxf(worst, pos.distance_to(actor._rig.global_position))
					if i % 4 == 0:
						clear(actor, [entity], entity + " sliding")
				check(db.objects[entity].open == opening, "Physical state")
				check(not stage.sliding.has(entity), "Complete opening before entry")
				check(worst < .033, "Smooth sliding contact")
	stage.player.set_features(0, 0, 0)
	db.hand = ""
	stage._hold()


func contacts() -> void:
	var poses := ["", "phone", "wave", "joy", "sleepy", "thinking", "chest", "tiny"]
	var before := db.objects.duplicate(true)
	var revision := db.revision
	for actor in [stage.player, stage.visitors.otter.actor, stage.visitors.puffin.actor]:
		check(actor._walls and actor._walls.room == stage.player._walls.room, "Shared room index")
		actor.visible = true
		var role_poses := poses.duplicate()
		if actor.kind == "otter":
			role_poses.append("work")
		for mode in role_poses:
			var held: bool = mode in ["chest", "tiny"]
			if held and actor != stage.player:
				continue
			db.hand = mode if held else ""
			stage._hold()
			var gap := .0 if actor == stage.player else .059
			var at := CORNER - Vector2.ONE * gap
			actor.position = Vector3(at.x, .014, at.y)
			actor.rotation.y = PI * 1.25
			for i in 96:
				actor.pose(.0, "carry" if held else mode, DT)
				if i in [2, 21, 95]:
					clear(actor, [WALL, "corner"], "%s %s" % [actor.kind, mode])
			check(actor.position == Vector3(at.x, .014, at.y), "Pose preserves simulation coordinates")
			check(actor._walls._scale > .999, "No squeezing at an ordinary corner")
		if actor != stage.player:
			actor.visible = false
	db.hand = ""
	stage._hold()
	check(db.revision == revision and db.objects == before, "Contact has no persistent side effects")


func under_shelf() -> void:
	var actor := stage.player
	actor.set_style(2)
	actor.set_features(0, 0, 0)
	var shelf := db.create("wall_shelf", "ledge", Vector2(.0, .131), .0, 0, "home")
	shelf.on = WALL
	for elevation in [1.62, 1.68]:
		stage.arrive("home", Vector2(-1., 2.2), PI)
		shelf.y = elevation
		check(not db.change({"put": [shelf]}), "Move the wall shelf")
		var worst := .0
		for i in 192:
			var before := actor._walls._offset
			stage.player_action = "joy" if i > 103 else ""
			stage.walk(DT, Vector2.UP if i < 85 else Vector2.ZERO, false)
			if i:
				worst = maxf(worst, before.distance_to(actor._walls._offset))
			if i % 12 == 0:
				clear(actor, [WALL, "ledge"], "Under a wall shelf")
		check(worst < .043, "No sudden displacement beneath a shelf")
		if elevation < 1.68:
			check(db.player.y > .71 and actor._walls.duck < .001, "Stop at a low shelf")
		else:
			check(db.player.y < .45 and actor._walls.duck > .05, "Duck under an overhead shelf")
		stage.player_action = ""
		for i in 110:
			stage.walk(DT, Vector2.DOWN if i < 82 else Vector2.ZERO, false)
		check(actor._walls.duck < .001, "Stand tall again")
	actor.set_style(0)
	check(not db.change({"remove": ["ledge"]}), "Remove wall shelf")


func aisle() -> void:
	# 735 mm of space for a 732 mm walker. The sun hat is 997 mm wide.
	var shelf := db.create("shelf", "back", Vector2(-1., 1.09), .0, 0, "home")
	check(not db.change({"remove":["corner"], "put":[shelf]}), "Replace one partition with a tight aisle")
	db.hand = "chest"
	stage._hold()
	stage.player.set_features(0, 0, 4)
	stage.arrive("home", Vector2(-4., .4475), PI * .5)
	var actor := stage.player
	var worst := .0
	var minimum := 1.
	var previous := Vector2.INF
	for i in 480:
		stage.walk(DT, Vector2.RIGHT if db.player.x < -1.13 else Vector2.ZERO, false)
		var p := actor._rig.global_position
		var root_at := Vector2(p.x, p.z)
		if previous.is_finite():
			worst = maxf(worst, root_at.distance_to(previous))
		previous = root_at
		minimum = minf(minimum, actor._walls._scale)
		if i % 24 == 0:
			clear(actor, [WALL, "back"], "Carrying a travel chest")
	check(absf(db.player.x + 1.) < .03, "Reached centre of passage")
	check(minimum > .70 and minimum < .85, "The wide brim fits")
	check(actor._walls._size.x > .995, "Chest and grip remain full width at rest")
	check(worst < .063, "No sudden displacement entering a narrow aisle")
	var sole := INF
	for foot in ["FootL", "FootR"]:
		var part := actor._part[foot] as MeshInstance3D
		for v in part.global_transform * part.mesh.get_faces():
			sole = minf(sole, v.y)
	check(absf(sole - .014) < .002, "Feet grounded")
	shelf.z = 2.35
	check(not db.change({"put":[shelf]}), "Move one obstacle while stationary")
	for i in 180:
		var scale := actor._walls._scale
		stage.walk(DT, Vector2.ZERO, false)
		check(actor._walls._scale - scale < .012, "Width recovery eased")
	check(actor._walls._scale > .9999, "Recovered after moving one obstacle")


func faint(id: String) -> bool:
	var node: Node3D = stage.nodes[id]
	var fade: float = stage.hidden.get(id, 0.)
	if not node.visible or fade < .75 or fade > .95:
		return false
	var parts := meshes(node)
	for part in parts:
		if not is_equal_approx(part.transparency, fade):
			return false
	return not parts.is_empty()


func cutaway() -> void:
	db.hand = ""
	stage._hold()
	var tiles := []
	var ids := []
	for x in [9, 11]:
		for z in [5, 7]:
			var id := "roof_%d_%d" % [x, z]
			ids.append(id)
			tiles.append(db.create("roof", id, Vector2(x, z), .0, 0, "bay"))
	var panel := db.create("wall", "panel", Vector2(5., 4.), .0, 0, "bay")
	var clock := db.create("wall_clock", "clock", Vector2(.49, .131), .0, 0, "bay")
	clock.on = panel.id
	clock.y = 1.8
	var problem := db.change({"put": tiles + [clock, panel]})
	check(not problem, "Cutaway fixtures " + problem)
	if problem:
		return

	# Builder sends the final positions before removing its temporary flags.
	stage.arrive("bay", Vector2(11., 5.), PI)
	var tile := tiles[1] as Dictionary
	stage.editing = true
	stage.carried_by_builder[tile.id] = true
	tile.yaw = PI * .5
	check(not db.change({"put": [tile]}), "Turn one roof tile in place")
	stage.carried_by_builder.clear()
	stage.editing = false
	stage.pitch = 49.
	stage.snap_view()
	var pixel := stage.camera.unproject_position(stage.boxes[tile.id].center)
	check(faint(tile.id) and stage.pick(pixel) != tile.id, "Turning a roof keeps the whole room visible and clickable")

	# Saved groups are positioned on the furniture grid. Centres on opposite
	# sides of zero can round apart despite sharing a full edge.
	var layouts = preload("res://runtime/layouts.gd").new()
	layouts.setup(db)
	var copy: Dictionary = layouts.create(layouts.from_selection(ids), "copy", Vector2(-.5, -.5), .0)
	copy.put.append(db.create("roof", "separate", Vector2(3.75, 1.5), .0, 0, "bay"))
	stage.editing = true
	stage.hide_roofs = true
	stage.snap_view()
	problem = db.change(copy)
	check(not problem, "Place a saved roof and a separate tile " + problem)
	if problem:
		return
	stage.update_view(DT)
	check(not stage.nodes[tile.id].visible and not stage.nodes.copy_0.visible, "Hidden roofs stay hidden while trim is rebuilt")
	stage.editing = false
	stage.hide_roofs = false
	stage.arrive("bay", Vector2(-.5, -.5), PI)
	stage.pitch = 49.
	stage.snap_view()
	for index in 4:
		check(faint("copy_" + str(index)), "Off-grid roof tiles fade together")
	check(stage.nodes.separate.visible and not stage.hidden.has("separate"), "A nearby roof across a gap stays opaque")

	stage.arrive("bay", Vector2(5., 3.42), PI)
	pixel = stage.camera.unproject_position(stage.boxes.clock.center)
	check(faint("panel") and faint("clock"), "Clock follows cutaway even when loaded before its wall")
	check(stage.pick(pixel) != "clock" and stage.nearby() != "clock", "No floating clock hit or prompt")
	stage.arrive("bay", Vector2(5., 5.), PI)
	pixel = stage.camera.unproject_position(stage.boxes.clock.center)
	check(stage.nodes.clock.visible and stage.pick(pixel) == "clock", "Clock can be used from the front of its wall")


func scenery() -> void:
	var tree := db.create("fir", "pine", Vector2(-11., 5.), .0, 0, "bay")
	var problem := db.change({"put": [tree]})
	check(not problem, "Place a tree in the walking path " + problem)
	if problem:
		return
	for id in ["pine", "home"]:
		var prop := stage.nodes[id] as MeshInstance3D
		var paint := prop.material_override
		var behind := Vector2(prop.position.x, prop.position.z - (1.3 if id == "pine" else 2.8))
		stage.arrive("bay", behind, .0)
		check(faint(id) and prop.material_overlay != null, id + " keeps a faint silhouette")
		var pixel := stage.camera.unproject_position(stage.boxes[id].center)
		check(stage.pick(pixel) != id, id + " lets clicks reach the scene")
		# Look back at the player from the opposite side, then reverse the
		# camera before the mesh has finished returning to full opacity.
		var view := stage.camera.transform
		stage.camera.position = stage.player.position - Vector3.BACK * 6. + Vector3.UP * 3.
		for i in 9:
			stage._occlusion(DT)
		var partial := prop.transparency
		stage.camera.transform = view
		stage._occlusion(DT)
		check(partial > .1 and partial < .7 and absf(prop.transparency - partial) < .08, id + " eases through reversals")
		for i in 90:
			stage._occlusion(DT)
		check(faint(id), id + " settles after a reversal")
		stage.camera.position = stage.player.position - Vector3.BACK * 6. + Vector3.UP * 3.
		for i in 100:
			stage._occlusion(DT)
		check(not stage.hidden.has(id) and prop.visible and is_zero_approx(prop.transparency)
			and prop.material_overlay == null and prop.material_override == paint, id + " restores the original paint")
		stage.camera.transform = view
		stage._occlusion(DT)
		check(prop.transparency > 0. and prop.transparency < .05, id + " fades from opaque without popping")


func builder_eye() -> void:
	var pane := db.create("window", "pane", Vector2(9., 8.), .0, 0, "bay")
	var lamp := db.create("lamp", "lamp", Vector2(10.48, 5.34), .0, 0, "bay")
	var problem := db.change({"put": [pane, lamp]})
	check(not problem, "Close-up editing fixtures " + problem)
	if problem:
		return
	stage.editing = true
	stage.hide_roofs = true
	stage.plan_pitch = 35.
	stage.plan_zoom = 3.4
	stage.plan_center = Vector2(9., 5.22)
	stage.snap_view()
	var window: Dictionary = stage.boxes.pane
	check(window.box.has_point(window.inv * stage.camera.position), "Camera is inside the window panel")
	var pixel := stage.camera.unproject_position(stage.boxes.lamp.center)
	check(not stage.nodes.pane.visible and stage.pick(pixel) == "lamp", "Select the lamp through a near-lens cutaway")
	stage.plan_center = Vector2(9., 4.)
	stage.snap_view()
	var crossings := 0
	var obscured := false
	for i in 45:
		stage.plan_center.y += .066
		stage.update_view(1. / 60.)
		if window.box.grow(.1).has_point(window.inv * stage.camera.position):
			crossings += 1
			obscured = obscured or stage.nodes.pane.visible
	check(crossings > 0 and not obscured, "A quick moving pan clears the panel before contact")
	stage.plan_center = Vector2(9., 8.)
	stage.plan_pitch = 52.
	stage.plan_zoom = 13.8
	stage.snap_view()
	pixel = stage.camera.unproject_position(window.center)
	check(stage.nodes.pane.visible and stage.pick(pixel, "segment") == "pane", "A normal Builder orbit still selects the window")

	# At minimum zoom a ground-level pan can pass right through a head.
	var resident := stage.visitors.otter.actor as Node3D
	var hero := stage.player.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var pip := resident.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	stage.plan_pitch = 17.
	stage.plan_zoom = 3.4
	stage.plan_center = db.player + Vector2.UP * 3.25
	stage.snap_view()
	check(hero.transparency > .99 and stage.player.visible, "Clear the lens without changing character visibility state")
	stage.plan_center = Vector2(resident.position.x, resident.position.z - 3.25)
	stage.snap_view()
	check(hero.transparency == .0 and pip.transparency > .99, "Return the player while passing through a resident")
	stage.editing = false
	stage.hide_roofs = false
	stage.snap_view()
	check(pip.transparency == .0 and resident.visible, "No resident fade left after exiting Builder")

	stage.arrive("home", Vector2(1., 2.5), PI)
	stage.editing = true
	stage.plan_center = Vector2(1., -2.785)
	stage.plan_pitch = 35.
	stage.snap_view()
	pixel = stage.camera.unproject_position(stage.boxes.drive.center)
	check(not stage.nodes[DOOR].visible and stage.pick(pixel) == "drive", "Indoor close-up can select through a lens-blocking partition")
	stage.plan_center = Vector2(1., .0)
	stage.plan_pitch = 52.
	stage.plan_zoom = 8.2
	stage.snap_view()
	pixel = stage.camera.unproject_position(stage.boxes[DOOR].center)
	check(stage.nodes[DOOR].visible and stage.pick(pixel, "segment") == DOOR, "Indoor partition remains directly selectable from outside")
	stage.editing = false
