extends SceneTree
## Check keycap contact on the shipped layouts without opening a save.
const Actor = preload("res://world/people/actor.gd")
const Props = preload("res://world/props.gd")
const Seed = preload("res://runtime/seed.gd")
const Seating = preload("res://world/seating.gd")
const State = preload("res://runtime/state.gd")
const DT := 1. / 60.
const PARTS := ["Body", "ArmL", "ArmR", "ForearmL", "ForearmR", "HandL", "HandR",
	"FootL", "FootR", "ThighL", "ThighR", "Head", "Phone", "CalfL", "CalfR"]

func layer(id: String) -> MeshInstance3D:
	if id == "Head":
		return actor._courier.face
	return actor._part[id]


var db := State.new()
var passed := 0
var failed := 0
var station: String
var actor: Actor
var vertices := {}
var surfaces := []


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL ", station, " ", message)


func run() -> void:
	if not ClassDB.class_exists("IslandBridge"):
		printerr("Build and import the IslandBridge GDExtension before running the desk check.")
		quit(2)
		return
	db.native = ClassDB.instantiate("IslandBridge")
	db.catalog = JSON.parse_string(db.native.catalog())
	db.projects = {"studio":{"name":"Seaside Studio"}, "paper":{"name":"Field Notes"}}
	db.devices = {"hubs": []}
	for item: Dictionary in Seed.make(db).put:
		db.objects[item.id] = item
	for id in ["shore", "cove", "writing"]:
		station = id
		exercise()
	# Ordinary seats use the same legs and arms without a paired keyboard.
	for kind in ["chair", "desk_chair", "bed", "sofa"]:
		station = kind
		rest()
	print("DESKS ", passed, " passed, ", failed, " failed")
	quit(1 if failed else 0)


func prop(room: Node3D, suffix: String) -> Node3D:
	var item: Dictionary = db.objects[station + suffix]
	var node := Props.make(item.kind, item.style)
	room.add_child(node)
	node.transform = db.world_transform(item)
	Props.update_model(db, node, item)
	return node


func solids(owner: Node3D, role: String) -> void:
	var nodes := owner.find_children("*", "MeshInstance3D", true, false)
	if owner is MeshInstance3D:
		nodes.append(owner)
	for part: MeshInstance3D in nodes:
		if part.name in [&"Shade", &"Screen"]:
			continue
		var mesh := TriangleMesh.new()
		if mesh.create_from_faces(part.mesh.get_faces()):
			surfaces.append({"node":part, "role":role, "shape":mesh, "bounds":part.mesh.get_aabb()})


func collision(cushion := .51) -> String:
	for target: Dictionary in surfaces:
		var inv: Transform3D = target.node.global_transform.affine_inverse()
		var bounds: AABB = target.bounds
		for id in PARTS:
			var part := layer(id)
			var tr := inv * part.global_transform
			if id == "Head":
				var rig := actor._courier.skeleton
				var bone := rig.find_bone(&"Red_Head")
				tr *= rig.get_bone_global_pose(bone) * rig.get_bone_global_rest(bone).affine_inverse()
			if not part.visible or not (tr * part.mesh.get_aabb()).intersects(bounds):
				continue
			var points: PackedVector3Array = tr * vertices[id]
			for i in range(0, points.size(), 3):
				for edge in 3:
					var a := points[i + edge]
					var b := points[i + (edge + 1) % 3]
					if not bounds.has_point(a) and not bounds.intersects_segment(a, b):
						continue
					var hit: Dictionary = target.shape.intersect_segment(a, b)
					if hit.is_empty():
						continue
					# A seated character sinks slightly into the cushion.
					if target.role == "chair" and id in ["Body", "ThighL", "ThighR"] and hit.position.y < cushion + .006:
						continue
					return "%s intersects %s at %s" % [id, target.role, hit.position]
	return ""


func lowest(part: String, target: Node3D) -> Vector3:
	var into := target.global_transform.affine_inverse() * actor._part[part].global_transform
	var bottom := Vector3.INF
	for v in into * vertices[part]:
		if v.y < bottom.y:
			bottom = v
	return bottom


func create_room() -> Node3D:
	var room := Node3D.new()
	root.add_child(room)
	actor = Actor.new()
	room.add_child(actor)
	actor.setup()
	actor._age = .0
	for id in PARTS:
		vertices[id] = layer(id).mesh.get_faces()

	return room


func rest() -> void:
	var room := create_room()
	var seat := Props.make(station)
	room.add_child(seat)
	var surface: Vector3 = Seating.SURFACES[station][0]
	var offset := actor.seat_offset(surface)
	var seating := Seating.new()
	actor.position = Vector3(offset.x, .0, db.catalog[station].size[1] * .5 + .41)
	seating.begin(actor, offset, .0, true, true)
	surfaces.clear()
	solids(seat, "chair")
	for i in 64:
		var speed := seating.advance(actor, DT) if seating.moving else .0
		actor.pose(speed, "sit", DT, true, seating.weight)
		if i % 4 == 0 or i == 63:
			var hit := collision(surface.y)
			check(not hit, "rest frame %d %s" % [i, hit])
	check(not seating.moving and seating.weight == 1., "completed the sit")
	room.free()


var fingers: Array = [[], []]


func collect_fingers() -> void:
	var mesh := actor._courier.limbs
	var rig := actor._courier.skeleton
	var data := mesh.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	fingers = [[], []]
	for i in points.size():
		var links := []
		var side := -1
		for j in 4:
			var idx := i * 4 + j
			if weights[idx] == .0: continue
			var bind := indices[idx]
			var joint := String(mesh.skin.get_bind_name(bind))
			if joint.begins_with("Red_Index") or joint.begins_with("Red_Middle") or joint.begins_with("Red_Pinky") or joint.begins_with("Red_Thumb"):
				side = 1 if joint.ends_with("_L") else 0
			links.append([rig.find_bone(joint), mesh.skin.get_bind_pose(bind) * points[i], weights[idx]])
		if side >= 0: fingers[side].append(links)


func fingertip(side: int, target: Node3D) -> Vector3:
	var rig := actor._courier.skeleton
	var inv := target.global_transform.affine_inverse() * rig.global_transform
	var poses: Array[Transform3D] = []
	for i in rig.get_bone_count():
		poses.append(inv * rig.get_bone_global_pose(i))
	var result := Vector3.INF
	for links in fingers[side]:
		var pos := Vector3.ZERO
		for link in links:
			pos += (poses[link[0]] * link[1]) * link[2]
		if pos.y < result.y: result = pos
	return result


func exercise() -> void:
	var room := create_room()
	var chair := prop(room, "_seat")
	var keys := prop(room, "_keys")
	var pc := prop(room, "")
	var desk := prop(room, "_desk")
	var seat_kind: String = db.objects[station + "_seat"].kind
	var offset := actor.seat_offset(Seating.SURFACES[seat_kind][0])
	var transforms := {}
	for obj in [chair, keys, desk, pc]:
		transforms[obj] = obj.global_transform
	var seat := chair if chair is MeshInstance3D else chair.get_node("Craft")
	var layers: int = seat.layers
	var shadows: int = seat.cast_shadow
	var aligned := actor.fit_desk(chair, keys, offset, pc)
	check(aligned, "reaches keyboard")
	if not aligned:
		room.free()
		return
	check(seat.layers == 0 and seat.cast_shadow == 0, "only the pulled chair draws")
	actor.set_interest(keys.to_global(Vector3(.0, .0425, .0)))
	surfaces.clear()
	solids(keys, "keyboard")
	solids(desk, "desk")
	solids(actor._desk.view, "chair")
	solids(pc, "computer")
	var keycaps: Dictionary = surfaces[0]
	var screen := pc.get_node("Screen") as Node3D
	var head := actor._part.Head
	collect_fingers()
	var eyes := -1.
	var nod := .0
	var contacts := [0, 0]
	var touches := [0, 0]
	var relaxed := [true, true]
	var rig := actor._courier.skeleton
	var high := [-Vector3.INF, -Vector3.INF]
	var low := [Vector3.INF, Vector3.INF]
	var planted := true
	for i in 380:
		# The stage pulls in the desk chair once the sit has finished.
		actor.pose(.0, "work", DT, true, 1.)
		planted = planted and not actor.footfall
		if i in [4, 9, 14, 24, 39, 68, 126, 218, 366]:
			var hit := collision()
			check(not hit, "work frame %d %s" % [i, hit])
		if i < 40:
			continue
		var gaze := (screen.global_position - head.to_global(Vector3(.0, .143, .195))).normalized()
		var forward := head.global_basis.z.normalized()
		eyes = maxf(eyes, forward.dot(gaze))
		nod = minf(nod, forward.y)
		for side in 2:
			var proxy := lowest("HandL" if side == 0 else "HandR", keycaps.node)
			var contact: Dictionary = keycaps.shape.intersect_segment(proxy + Vector3.UP * .015, proxy - Vector3.UP * .015)
			if contact and absf(proxy.y - contact.position.y) < .0027: contacts[side] += 1
			# A bent wrist can hit every key while the elbows float above
			# the shoulders. Check the visible chain in keyboard space too.
			var suffix := "_L" if side else "_R"
			var local := keys.global_transform.affine_inverse() * rig.global_transform
			var wrist := local * rig.get_bone_global_pose(rig.find_bone("Red_Hand" + suffix)).origin
			var elbow := local * rig.get_bone_global_pose(rig.find_bone("Red_Forearm" + suffix)).origin
			var shoulder := local * rig.get_bone_global_pose(rig.find_bone("Red_Upper_arm" + suffix)).origin
			relaxed[side] = relaxed[side] and elbow.y < shoulder.y and wrist.y < .166 \
				and wrist.x * (-1. if side else 1.) > .115 and elbow.z > wrist.z
			var tip := fingertip(side, keycaps.node)
			low[side] = low[side].min(tip)
			high[side] = high[side].max(tip)
			var cast: Dictionary = keycaps.shape.intersect_segment(tip + Vector3.UP * .015, tip - Vector3.UP * .015)
			if cast and absf(tip.y - cast.position.y) < .0027:
				touches[side] += 1
	check(planted, "no footfalls")
	check(eyes > .99 and nod < -.18, "looks at linked display and glances at keyboard")
	var bottom := lowest("Body", actor._desk.view)
	check(bottom.y > .486 and bottom.y < .508, "rests on cushion")
	for side in 2:
		check(relaxed[side], "hand %d keeps a low wrist and a dropped elbow" % side)
		check(contacts[side] >= 8, "contact rig still taps the keycaps")
		check(low[side].y >= .0777, "visible fingers stay above the keycaps")
		check(touches[side] >= 8 and high[side].y >= .098, "hand %d taps and releases keycaps" % side)
		check(high[side].x - low[side].x > .055 and low[side].z > .012 and high[side].z < .091,
			"hand %d moves along letter row" % side)
	print(station, " keycap contacts ", touches, " gaze ", snappedf(eyes, .001))
	for mode in ["phone", "work"]:
		for i in 50:
			actor.pose(.0, mode, DT, true)
			if i in [4, 12, 49]:
				var hit := collision()
				check(not hit, "%s frame %d %s" % [mode, i, hit])
	for original in transforms:
		check(original.global_transform == transforms[original], "unchanged layout during work")
	actor.leave_desk()
	check(not actor._desk.view and seat.layers == layers and seat.cast_shadow == shadows, "original chair restored")
	keys.position.y = chair.position.y
	check(not actor.fit_desk(chair, keys, offset, pc), "floor keyboard ignored")
	keys.global_transform = transforms[keys]
	actor.fit_desk(chair, keys, offset, pc)
	actor.pose(.0, "", DT)
	check(not actor._desk.view and seat.layers == layers, "standing releases chair")
	for i in 60:
		actor.pose(.0, "", DT)
	actor.fit_desk(chair, keys, offset, pc)
	var burst := .0
	for i in 128:
		var start := actor.global_position
		actor.pose(.0, "work" if i < 32 else "phone", 1. / 240., true)
		burst = maxf(burst, actor.global_position.distance_to(start))
	check(burst < .012, "smooth interruption while pulling in the chair")
	for i in 2500:
		actor.pose(.0, "work", .001, true)
	for id in ["HandL", "ForearmL", "ArmL", "HandR", "ForearmR", "ArmR"]:
		var arm := actor._model.global_basis.inverse() * actor._part[id].global_basis
		check(arm.is_finite() and absf(arm.determinant() - 1.) < .0001, id + " stable at 1 kHz")
	actor.free()
	check(seat.layers == layers and seat.cast_shadow == shadows, "actor removal restores chair")
	room.free()
