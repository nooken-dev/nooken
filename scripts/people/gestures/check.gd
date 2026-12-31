extends SceneTree
## Exercise the live models and wall solver in memory. No profile or services.

const Actor := preload("res://world/people/actor.gd")
const DT := 1. / 60.
const HEIGHT := {"place": .26, "move": .68, "hang": 1.25, "build": 1.03, "message": .0, "greet": .95}
var actor := Actor.new()
var reference := Actor.new()
var failed := 0
var checks := 0


class Room extends Node3D:
	signal regenerated
	var db := preload("res://runtime/state.gd").new()
	var player: Node3D
	var surface
	var nodes := {}
	var boxes := {}

	func partition() -> void:
		var panel := Node3D.new()
		add_child(panel)
		db.catalog.wall = {}
		nodes.edge = panel
		boxes.edge = {"kind": "wall", "center": Vector3(.0, 1.25, -.402),
			"box": AABB(Vector3(-1., .0, -.08), Vector3(2., 2.5, .16))}
		regenerated.emit()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", what)


func run() -> void:
	var room := Room.new()
	root.add_child(room)
	room.player = actor
	for person in [actor, reference]:
		room.add_child(person)
		person.setup()
		person._rng.seed = 425
	for which in HEIGHT:
		shape(which)
	priority()
	for rate in [30, 60, 144]:
		travel(rate)
	interruptions()
	actor.watch_walls(room)
	room.partition()
	wall_contacts()
	print("Daily gestures ", checks, " checks, ", failed, " failures")
	quit(1 if failed else 0)


func reset(action := "", seated := false) -> void:
	for person in [actor, reference]:
		person.transform = Transform3D.IDENTITY
		# Both actors enter each comparison at the same idle beat.
		person._courier.idle = Actor.Courier.Idle.new()
		person._age = 2.
		person._blink = 8.
		for i in 90:
			person.pose(.0, action, DT, seated)


func shape(which: String) -> void:
	reset()
	# Hold the comparison at the relaxed palm target. The uninterrupted
	# reference would otherwise look around during the gesture.
	reference._courier.idle.enabled = false
	actor.gesture(which, Vector3(.43, HEIGHT[which], .93))
	var shoe := actor._part.FootR.global_position
	var drift := .0
	var smile := false
	var path: Array[Vector3] = []
	for frame in 98:
		actor.pose(.0, "", DT)
		reference.pose(.0, "", DT)
		drift = maxf(drift, shoe.distance_to(actor._part.FootR.global_position))
		smile = smile or actor._courier.face.get_blend_shape_value(Actor.Courier.LAUGH) > .35
		path.append(actor._palms[1])
	match which:
		"place":
			check(path[15].z > .30 and path[20].y < .56, "Release the low parcel")
		"move":
			check(path[24].x - path[12].x > .19, "Sweep toward the destination")
		"hang":
			check(path[21].y > .90 and path[21].y - path[36].y > .145, "Lift and level a frame")
		"build":
			check(maxf(path[18].y, path[33].y) < path[24].y - .11, "Two panel presses")
		"message":
			check(smile and path[21].x < .2 and path[21].y > .66, "Notice the delivery")
		"greet":
			check(smile and path[21].y > .8 and path[27].x - path[36].x > .05, "Joyful wave")
	check(drift < .0001 and actor.transform == Transform3D.IDENTITY, which + " leaves feet planted")
	var gap := actor._palms[1].distance_to(reference._palms[1])
	check(not actor._daily.active and gap < .001, which + " releases into idle")


func priority() -> void:
	actor.gesture("build", Vector3(.0, 1., 8.))
	check(not actor._daily.active, "Remote construction stays quiet")
	reset()
	var difference := .0
	for person in [actor, reference]:
		person.gesture("hang", Vector3(-.62, 1.24, .87))
	for frame in 60:
		actor.gesture("message")
		actor.gesture("build", Vector3(6., .0, 4.))
		actor.pose(.0, "", DT)
		reference.pose(.0, "", DT)
		difference = maxf(difference, actor._palms[0].distance_to(reference._palms[0]))
	check(difference < .001, "No interruption by delivery bursts or faraway builds")
	for action in ["carry", "phone", "sit", "work", "wave", "joy", "thinking", "sleepy"]:
		var seated: bool = action in ["sit", "work"]
		reset(action, seated)
		var error := .0
		var smile := false
		for which in HEIGHT:
			actor.gesture(which, Vector3(-.43, HEIGHT[which], .93))
			for i in 45:
				actor.pose(.0, action, DT, seated)
				reference.pose(.0, action, DT, seated)
				smile = smile or actor._courier.face.get_blend_shape_value(Actor.Courier.LAUGH) > .35
				for hand in 2:
					error = maxf(error, actor._palms[hand].distance_to(reference._palms[hand]))
		check(error < .001, "Keep %s pose, palm deviation %.4f m" % [action, error])
		if action == "carry":
			check(actor.hand_socket.visible, "Preserve the held item")
		if action == "phone":
			check(smile and actor.phone_socket.visible, "Acknowledge Pip while holding the phone")


func travel(rate: int) -> void:
	reset()
	var dt := 1. / rate
	var planted := true
	var error := .0
	for which in HEIGHT:
		actor.gesture(which, actor.position + Vector3(.43, HEIGHT[which], .93))
		for frame in rate:
			var speed := 2.94 if frame < rate / 2 else 5.45
			for person in [actor, reference]:
				person.position.z += speed * dt
				person.pose(speed, "", dt)
			planted = planted and actor.footfall == reference.footfall
			for shoe in [&"FootL", &"FootR"]:
				error = maxf(error, actor._part[shoe].global_position.distance_to(reference._part[shoe].global_position))
	check(planted and error < .0001, "%d Hz unaltered gait" % rate)


func interruptions() -> void:
	var peak := .0
	for which in HEIGHT:
		for next in ["phone", "carry", "wave", "thinking", "sleepy", "tap", "move"]:
			reset()
			actor.gesture(which, Vector3(-.74, HEIGHT[which], .91))
			for i in 20:
				actor.pose(.0, "", DT)
			var action: String = next
			if next in ["tap", "move"]:
				actor.gesture(next, Vector3(1., .70, .8))
				action = ""
			for i in 28:
				var before := actor._palms.duplicate()
				actor.pose(.0, action, DT)
				for j in 2:
					peak = maxf(peak, before[j].distance_to(actor._palms[j]))
	check(peak < .163, "Smooth interruptions, peak palm displacement %.4f m" % peak)


func wall_contacts() -> void:
	var drift := .0
	var gap := INF
	var vertices := {}
	for id in ["HandL", "HandR", "Head", "HatPost"]:
		var part := actor._part[id] as MeshInstance3D
		vertices[id] = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var face := (actor._part.Head as MeshInstance3D).mesh.generate_triangle_mesh()
	for yaw in [.0, .52, 1.22, 1.57, -1.57, 2.43, PI]:
		for which in HEIGHT:
			actor.position.z = 3.
			actor.pose(.0, "", .05)
			actor.position.z = .0
			actor.rotation.y = PI + yaw
			actor._age = .0
			for i in 40:
				actor.pose(.0, "", .035)
			var mark := actor._part.FootR.global_position
			actor.gesture(which, Vector3(.0, HEIGHT[which], -.402))
			for i in 80:
				actor.pose(.0, "", DT)
				drift = maxf(drift, mark.distance_to(actor._part.FootR.global_position))
				if which == "hang" and yaw == .0 and i == 22:
					check(clear_cheek(face), "Fold the wrist clear of the cheek beside a wall")
				if i % 8:
					continue
				for key in vertices:
					var points: PackedVector3Array = vertices[key]
					for point in actor._part[key].global_transform * points:
						gap = minf(gap, point.z + .322)
	check(drift < .012, "Stay planted by a wall, drift %.4f m" % drift)
	check(gap > .0, "Keep hands and brim off the partition, gap %.4f m" % gap)


func clear_cheek(face: TriangleMesh) -> bool:
	var hand := actor._part.HandR as MeshInstance3D
	var local := actor._part.Head.global_transform.affine_inverse() * hand.global_transform
	var points := local * hand.mesh.get_faces()
	for i in range(0, points.size(), 3):
		for j in 3:
			if face.intersect_segment(points[i + j], points[i + (j + 1) % 3]):
				return false
	return true
