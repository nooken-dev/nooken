extends SceneTree
## Native stage, real starter village, disposable profile and no service jobs.
const State = preload("res://runtime/state.gd")
const Stage = preload("res://world/stage.gd")
const Seed = preload("res://runtime/seed.gd")

var db := State.new()
var stage := Stage.new()
var area := ""
var checks := 0
var failures := 0
var steps := 0
var notices := []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func fixture() -> bool:
	if not ClassDB.class_exists("IslandBridge"):
		return false
	db.native = ClassDB.instantiate("IslandBridge")
	var tmp := OS.get_environment("TEMP")
	if not tmp.is_absolute_path():
		return false
	db.root = tmp.path_join("PuffinBayVisitors").path_join(db.native.uid())
	print("Visitor profile ", db.root)
	if DirAccess.make_dir_recursive_absolute(db.root) != OK:
		return false
	var ready: Dictionary = JSON.parse_string(db.native.configure(db.root))
	if ready.has("error"):
		return false
	db.catalog = JSON.parse_string(db.native.catalog())
	var saved: Dictionary = JSON.parse_string(db.native.load_island())
	if saved.has("error") or saved.revision != 0:
		return false
	db.objects = saved.objects
	db.tiles = saved.tiles
	db.settings = {"focus": false}
	db.projects = {"studio": {"name": "Studio"}, "paper": {"name": "Notes"}}
	db.devices = {"printers": []}
	area = "bay_" + db.native.uid()
	var patch := Seed.make(db)
	patch.islands = {area: {"name": "Courtyard", "style": "coral"}}
	for z in 2:
		for x in [-3, -1, 1, 3]:
			patch.put.append(db.create("wall", "row%d_%d" % [z, x], Vector2(x, z), .0, 0, area))
	var problem := db.change(patch)
	if problem:
		printerr(problem)
		return false
	root.add_child(stage)
	stage.setup(db)
	stage.footpath.blocked.connect(func(message): notices.append(message))
	return true


func run() -> void:
	if not fixture():
		stage.free()
		quit(2)
		return
	spawn()
	parcel()
	carry_contact()
	for dt in [1. / 120., 1. / 30., .066]:
		await passage(dt, false)
	var cap := db.create("wall", "cap", Vector2(4., 1.), PI * .5, 0, area)
	stage.arrive(area, Vector2(-5., .5), PI * .5)
	check(not db.change({"put": [cap]}), "Close one end of the lane")
	await passage(1. / 60., true)
	arrival()
	print("Visitor sweeps ", steps)
	print("Visitors ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)


func at(actor: Node3D) -> Vector2:
	return Vector2(actor.position.x, actor.position.z)


func spawn() -> void:
	var pip: Node3D = stage.visitors.otter.actor
	var hit := stage.camera.unproject_position(pip.position + Vector3.UP * .87)
	check(stage.pick(hit) == "@otter", "Resident remains clickable")
	var origin := db.player
	var direction := origin.direction_to(at(pip))
	var nearest := INF
	var stride := .0
	var travel := .0
	var rendered := INF
	var visible := true
	for i in 114:
		var input := direction if i < 51 else Vector2.ZERO
		var prev := at(pip)
		stage.tick(1. / 120., input, true)
		stride = move_toward(stride, 5.45 if input else .0, (28. if input else 39.) / 120.)
		travel += stride / 120.
		nearest = minf(nearest, db.player.distance_to(at(pip)))
		rendered = minf(rendered, stage.player._rig.global_position.distance_to(pip._rig.global_position))
		visible = visible and pip.visible and at(pip).distance_to(prev) < .048
		steps += 1
	check(visible, "No jumps or fade on an ordinary pass")
	check(nearest > .97 and rendered > .91, "Separated on the path beside the mailbox")
	check(db.player.distance_to(origin + direction * travel) < .005, "Unimpeded sprint and braking")
	print("Closest spawn pass ", snappedf(nearest, .001), " m")
	stage.actor_busy = true
	stage.tick(.016, Vector2.ZERO, false)
	check(pip._remote > .0, "Pip can keep working")


func place(who: String, where: Vector2) -> void:
	var guest: Dictionary = stage.visitors[who]
	guest.passing.place(stage, guest, where)
	guest.timer = 12.


func parcel() -> void:
	stage.actor_busy = false
	stage.arrive(area, Vector2(-2., -3.), PI * .5)
	place("otter", Vector2(0., -3.))
	place("puffin", Vector2(9., 4.))
	db.hand = "travel"
	stage._hold()
	stage.player.set_features(0, 0, 4)
	for i in 32:
		stage.tick(1. / 60., Vector2.ZERO, false)
	var pip: Node3D = stage.visitors.otter.actor
	var nearest := INF
	var visible := true
	for i in 55:
		stage.tick(1. / 60., Vector2.RIGHT, true)
		nearest = minf(nearest, stage.player._rig.global_position.distance_to(pip._rig.global_position))
		visible = visible and pip.visible and stage.hands and stage.hands.visible
		steps += 1
	check(visible and nearest > 1.23, "Allow for a large handheld chest and cap")
	print("Closest pass with a chest ", snappedf(nearest, .001), " m")
	db.hand = ""
	stage._hold()
	stage.player.set_features(0, 0, 0)


func carry_contact() -> void:
	stage.arrive(area, Vector2(6., -7.), .0)
	db.hand = "frame"
	stage._hold()
	for i in 45:
		stage.walk(1. / 60., Vector2.ZERO, false)
	var frame := stage.hands.get_node("Craft") as MeshInstance3D
	var surface := frame.mesh.generate_triangle_mesh()
	for hand in ["HandL", "HandR"]:
		var palm: Vector3 = stage.player._part[hand].global_transform * Vector3(.0, -.042, .006)
		var reach := palm + stage.hands.global_basis.z.normalized() * .089
		var contact := surface.intersect_segment(frame.to_local(palm), frame.to_local(reach))
		check(not contact.is_empty(), hand + " grips the frame")
	var basket := db.at_slot(db.create("basket", "outing"), "bag")
	check(not db.change({"put": [basket]}), "Pack a picnic")
	for hill in [false, true]:
		db.hand = ""
		stage._hold()
		if hill:
			stage.arrive(area, Vector2(.0, 18.89), PI)
		for i in 50:
			stage.walk(1. / 60., Vector2.ZERO, false)
		var movement := Vector2.ZERO if hill else Vector2.DOWN
		for i in 15:
			stage.walk(1. / 60., movement, true)
		db.hand = "outing"
		stage._hold()
		stage.player.gesture("pickup")
		for i in 16:
			stage.walk(1. / 60., movement, true)
		var gap := lowest(stage.hands.get_node("Craft"))
		check(gap > .012, ("Bank" if hill else "Sprint") + " basket clearance %.3f m" % gap)
	db.hand = ""
	stage._hold()
	for i in 50:
		stage.walk(1. / 60., Vector2.ZERO, false)
	for foot in ["FootL", "FootR"]:
		check(absf(lowest(stage.player._part[foot])) < .012, foot + " rests on the bank")


func lowest(mesh: MeshInstance3D) -> float:
	var bottom := INF
	var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for point in mesh.global_transform * vertices:
		bottom = minf(bottom, point.y - stage.altitude(Vector2(point.x, point.z)))
	return bottom


func passage(dt: float, sealed: bool) -> void:
	# A 0.84 m lane can only accommodate one person across.
	stage.arrive(area, Vector2(-5., .5), PI * .5)
	place("otter", Vector2(.0, .5))
	place("puffin", Vector2(1.16, .5))
	for i in 35:
		stage.walk(1. / 120., Vector2.ZERO, false)
	var goal := Vector2(3.42 if sealed else 6., .5)
	var start_revision := db.revision
	var label := ("Dead end" if sealed else "Open lane") + " %.1f Hz" % (1. / dt)
	notices.clear()
	check(stage.footpath.go(goal), label + " starts")
	var safe := true
	var separated := true
	var smoothly := true
	var hidden := false
	var fading := false
	var residents := stage.visitors.values()
	for i in ceili(5. / dt):
		if not stage.footpath.active:
			break
		if stage.footpath._route.is_empty():
			await process_frame
		var hero := db.player
		var old := residents.map(func(g): return g.actor.position if g.actor.visible else Vector3.INF)
		stage.walk(dt, Vector2.ZERO, true)
		steps += 1
		safe = safe and db.native.can_stand(area, db.player, stage.RADIUS)
		smoothly = smoothly and hero.distance_to(db.player) <= dt * 5.45 + .002
		for j in residents.size():
			var actor: Node3D = residents[j].actor
			safe = safe and db.native.can_stand(area, at(actor), .315)
			if not actor.visible:
				hidden = true
				continue
			fading = fading or residents[j].passing._fade > .05
			separated = separated and at(actor).distance_to(db.player) > .90
			if old[j].is_finite():
				smoothly = smoothly and old[j].distance_to(actor.position) < dt * 5.55 + .003
		if residents[0].actor.visible and residents[1].actor.visible:
			separated = separated and at(residents[0].actor).distance_to(at(residents[1].actor)) > .84
	check(safe and smoothly, label + " no wall hits or jumps")
	check(separated, label + " keeps both residents clear")
	check(hidden == sealed and fading == sealed, label + " graceful fallback only if trapped")
	check(not notices and not stage.footpath.active and db.player.distance_to(goal) < .02, label + " reaches exact destination")
	for i in 80:
		stage.walk(1. / 60., Vector2.ZERO, false)
	for g in residents:
		check(g.actor.visible and g.passing._fade == .0 and db.native.can_stand(area, at(g.actor), .315), label + " resident returns to clear ground")
	check(db.revision == start_revision, label + " no writes")


func arrival() -> void:
	var p := Vector2(-2., -3.)
	place("otter", p)
	stage.arrive(area, p, PI)
	stage.tick(.016, Vector2.ZERO, false)
	check(not stage.visitors.otter.actor.visible, "Arriving on a resident avoids double occupancy")
	check(stage.nearby() != "@otter", "No prompt for a hidden resident")
	for i in 56:
		stage.walk(.016, Vector2.ZERO, false)
	var pip := stage.visitors.otter.actor as Node3D
	check(pip.visible and db.player.distance_to(at(pip)) > 1., "Visitor returns clear of an arrival")
	place("otter", Vector2(-2.5, .5))
	stage.arrive(area, Vector2(-2.5, -.45), PI)
	db.player = Vector2(-2.5, -.447)
	stage._resolve_pose()
	check(db.player.distance_to(at(pip)) < 1., "Opposite sides of a thin wall")
	var original := at(pip)
	for i in 35:
		stage.walk(.016, Vector2.ZERO, false)
	check(pip.visible and at(pip) == original, "No pushing through a partition")
