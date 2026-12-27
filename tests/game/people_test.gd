extends SceneTree
## Exercise live meshes and articulation, independent of the island, files or network.
## godot --headless --path island --script res://qa/people_test.gd

const Actor := preload("res://world/people/actor.gd")
const Clearance := preload("res://world/people/clearance.gd")
const Visor := preload("res://plugins/bundled/visor/visor.gd")
const DT := 1. / 60.
const RAMP := Vector2(.16, -.224)
const FACE := Vector3(.0, .342, -.01)
const RADII := {
	"player": Vector3(.368, .333, .351),
	"otter": Vector3(.385, .347, .381),
	"fox": Vector3(.407, .346, .36),
	"red_panda": Vector3(.42, .337, .36),
	"rabbit": Vector3(.389, .335, .36),
	"auk": Vector3(.421, .375, .367),
	"owl": Vector3(.426, .354, .344),
	"axolotl": Vector3(.447, .306, .351)
}
var actor := Actor.new()
var vertices: Dictionary[StringName, PackedVector3Array] = {}
var grade := Vector2.ZERO
var failed := 0
var checks := 0


class SeatWorld:
	var editing := false
	var nodes := {}

	func seat_taken(_id: String, _slot: int, _actor: Node3D) -> bool:
		return false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, condition: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", actor.kind, " ", condition)


func run() -> void:
	wall_support()
	root.add_child(actor)
	wall_hulls()
	for kind in RADII:
		actor.setup(kind)
		actor._rng.seed = 123
		actor._blink = 1.2
		actor._age = .0
		for id in ["FootL", "FootR", "HandL", "HandR", "Phone"]:
			var mesh: MeshInstance3D = actor._part[id]
			vertices[id] = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		actor.floor_height = altitude
		grade = Vector2.ZERO
		settle("")
		actor.pose(.47, "", DT)
		check(not actor.footfall, "no heel strike on takeoff")
		for speed in [.86, 2.94, 5.45]:
			gait(speed, 60, Vector2.ZERO, false)
			gait(speed, 60, RAMP, true)
		if kind == "player":
			gait(5.45, 30, Vector2.ZERO, false)
			gait(2.94, 144, -RAMP, false)
			gait(2.94, 144, Vector2.ZERO, false)
			gait(5.45, 144, Vector2.ZERO, false)
			for pace in [2.94, 5.45]:
				visible_stride(pace, Vector2.ZERO)
				visible_stride(pace, RAMP)
		actor.floor_height = Callable()
		actor.transform = Transform3D.IDENTITY
		settle("")
		portraits()
		transitions()
		interactions()
		if kind == "player":
			keyboard()
		elif kind != "auk":
			field_notes()
		high_rate()
		if kind == "player":
			courier()
			visor()
		else:
			check(not actor.get_accessory(&"nooken.visor"), "visitors do not inherit player equipment")
	bramble()
	print("People • ", checks, " checks, ", failed, " failures")
	quit(1 if failed else 0)


func wall_hulls() -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().surface_get_arrays(0))
	var left := MeshInstance3D.new()
	var right := MeshInstance3D.new()
	for node in [left, right]:
		node.mesh = mesh
		root.add_child(node)
	right.position.x = 2.
	var a := Clearance.Part.new(left)
	var b := Clearance.Part.new(right)
	check(a.points == mesh.create_convex_shape(true, false).points, "exact ordered wall hull")
	check(is_same(a.points, b.points), "residents share the mesh's wall hull")
	a.update(Transform3D.IDENTITY)
	b.update(Transform3D.IDENTITY)
	check(a.span(Vector3.RIGHT, .0) == .5 and b.span(Vector3.RIGHT, .0) == 2.5, "independent wall spans")
	check(Clearance.Part.new(right, false).points.is_empty(), "held items ignore a cached hull")

	# Edit the duplicate first, while the original's cached box is still valid.
	# The sphere has the same bounds but a different hull.
	var copied := mesh.duplicate() as ArrayMesh
	right.mesh = copied
	for node: MeshInstance3D in [right, left]:
		var edited := node.mesh as ArrayMesh
		edited.clear_surfaces()
		edited.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, SphereMesh.new().surface_get_arrays(0))
		var fit := Clearance.Part.new(node)
		check(fit.points != a.points and fit.points == edited.create_convex_shape(true, false).points,
			"refit changed geometry on the original and its duplicate")
		check(is_same(fit.points, Clearance.Part.new(node).points), "reuse the replacement hull")

	var authored := PackedVector3Array([Vector3.UP, Vector3.DOWN])
	mesh.set_meta(&"clearance_points", authored)
	check(Clearance.Part.new(left).points == authored and Clearance.Part.new(left, false).points == authored,
		"authored clearance overrides the hull even for held items")
	left.mesh = BoxMesh.new()
	left.mesh.size = Vector3.ONE * .25
	check(Clearance.Part.new(left).points.is_empty(), "small features keep box clearance")
	var released: WeakRef = weakref(copied)
	left.free()
	right.free()
	copied = null
	check(released.get_ref() == null, "cached points do not keep a mesh alive")


# Evaluate the visible paws with every influence, including the finger joints.
# The shared attachment rig has different wrist and ankle pivots.
func paw_points(coat: MeshInstance3D, rig: Skeleton3D, planted := false) -> Array:
	var samples := []
	var arrays := coat.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var pads := PackedVector3Array()
	if planted:
		var plant := coat.find_blend_shape_by_name("Plant")
		pads = coat.mesh.surface_get_blend_shape_arrays(0)[plant][Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var v := vertices[i]
		var hind := v.y < .14
		if not hind and (v.y > .60 or absf(v.x) < .39): continue
		var slot := (0 if v.x > .0 else 2) + (0 if hind else 1)
		if planted:
			v = v + pads[i] if coat.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE else pads[i]
		var weights := []
		for j in 4:
			var at := i * 4 + j
			var weight: float = arrays[Mesh.ARRAY_WEIGHTS][at]
			if weight <= .0: continue
			var bind: int = arrays[Mesh.ARRAY_BONES][at]
			var bone := rig.find_bone(coat.skin.get_bind_name(bind))
			weights.append([bone, coat.skin.get_bind_pose(bind) * v, weight])
		samples.append([slot, weights])
	return samples


func paw_heights(samples: Array, rig: Skeleton3D) -> Vector4:
	var heights := Vector4.ONE
	var pose: Array[Transform3D] = []
	for bone in rig.get_bone_count():
		pose.append(rig.get_bone_global_pose(bone))
	for sample in samples:
		var point := Vector3.ZERO
		for influence in sample[1]:
			point += (pose[influence[0]] * influence[1]) * influence[2]
		heights[sample[0]] = minf(heights[sample[0]], point.y)
	return heights


# The inside of the curl passes near the rump. Nearest-bone weighting
# across that gap pins the tip to the opposite side as the tail opens.
func tail_weights(coat: MeshInstance3D) -> bool:
	var arrays := coat.mesh.surface_get_arrays(0)
	var joints := PackedStringArray()
	for bind in coat.skin.get_bind_count():
		joints.append(coat.skin.get_bind_name(bind))
	var used := {}
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for vertex in vertices.size():
		var first := 29
		var last := 0
		var tail := .0
		var leg := .0
		for j in 4:
			var at: int = 4 * vertex + j
			var weight: float = arrays[Mesh.ARRAY_WEIGHTS][at]
			if weight <= .0: continue
			var name := joints[arrays[Mesh.ARRAY_BONES][at]]
			if name.begins_with("Tail"):
				var joint := name.right(2).to_int()
				first = mini(first, joint)
				last = maxi(last, joint)
				tail += weight
				if weight > .1: used[joint] = true
			elif name.ends_with("Thigh") or name.ends_with("Calf"):
				leg += weight
		if last - first > 3 or minf(leg, tail) > .07: return false
	return used.size() == 28


func bramble() -> void:
	actor.transform = Transform3D.IDENTITY
	actor.floor_height = Callable()
	actor.setup("bramble")
	actor._age = .0
	var rig := actor._bramble.skeleton
	for layer in rig.get_children():
		if layer is MeshInstance3D:
			check(valid_weights(layer, "", ""), "%s has normalized Bramble weights" % layer.name)
	var tip := rig.find_bone("Tail28")
	var tuft := rig.find_bone("Tuft04")
	var head := rig.find_bone("Head")
	var shoulder := rig.find_bone("L_Upperarm")
	var rump := rig.find_bone("Hip")
	var paws := paw_points(rig.get_node("Coat"), rig)
	check(tail_weights(rig.get_node("Coat")), "all 28 tail joints follow the curl without pulling the legs")
	for joint in range(2, 29):
		check(rig.get_bone_parent(rig.find_bone("Tail%02d" % joint)) == rig.find_bone("Tail%02d" % (joint - 1)),
			"connected tail segment %d" % joint)
	actor.pose(.0, "", DT)
	var rest := rig.get_bone_global_pose(tip).origin
	var lock := rig.get_bone_global_pose(head).affine_inverse() * rig.get_bone_global_pose(tuft).origin
	settle("")
	check(rest.distance_to(rig.get_bone_global_pose(tip).origin) > .01, "the tail follows through at rest")
	var moved := rig.get_bone_global_pose(head).affine_inverse() * rig.get_bone_global_pose(tuft).origin
	check(lock.distance_to(moved) > .002, "the tuft bends independently of the head")
	for speed in [1.46, 5.36]:
		if speed > 2.: actor.set_assignment("search")
		var low := Vector4.ONE
		var high := Vector4.ZERO
		var extension := .0
		var min_arch := INF
		var max_arch := -INF
		var span := rig.find_bone("Tail11")
		var forepaw := rig.find_bone("L_Hand")
		var hind_paw := rig.find_bone("L_Foot")
		var clearance := INF
		var previous := rig.get_bone_global_pose(tip).origin - rig.get_bone_global_pose(rump).origin
		var largest_step := .0
		for frame in 90:
			actor.position.z += speed * DT
			actor.pose(speed, "", DT)
			var offset := rig.get_bone_global_pose(tip).origin - rig.get_bone_global_pose(rump).origin
			largest_step = maxf(largest_step, previous.distance_to(offset))
			previous = offset
			if frame < 30: continue
			var contact := paw_heights(paws, rig)
			low = low.min(contact)
			high = high.max(contact)
			extension = maxf(extension, -offset.z)
			if speed > 2. and frame >= 65:
				var arch := rig.get_bone_global_pose(span).origin.y - rig.get_bone_global_pose(rump).origin.y
				min_arch = minf(min_arch, arch)
				max_arch = maxf(max_arch, arch)
				var gap := rig.get_bone_global_pose(forepaw).origin.z - rig.get_bone_global_pose(hind_paw).origin.z
				clearance = minf(clearance, gap)
		check(largest_step < .105, "the brush unfurls without snapping on a change of gait")
		var spine := rig.get_bone_global_pose(shoulder).origin - rig.get_bone_global_pose(rump).origin
		check(absf(low.x) < .012 and absf(low.z) < .012 and minf(high.x, high.z) > .025, "both hind paws step")
		if speed < 2.:
			check(extension < .70, "the tip keeps its curl while walking")
			check(spine.y > .3 and minf(low.y, low.w) > .23, "walk upright with both arms free")
		else:
			check(extension > 1.52, "the tail opens out behind the gallop")
			check(max_arch - min_arch > .17, "the tail bends with each bound independently of the hips")
			check(clearance > .28, "the paws clear each other during the gathered stride")
			check(spine.z > .31 and absf(low.y) < .012 and absf(low.w) < .012 and minf(high.y, high.w) > .09,
				"both forepaws plant and recover in the gallop")
			check(not actor.hand_socket.visible, "stow the lens while running")
	grade = Vector2(.0, -.16)
	actor.floor_height = altitude
	var ground_gap := INF
	for frame in 76:
		actor.position.z += 4.68 * DT
		actor.position.y = altitude(Vector2(actor.position.x, actor.position.z))
		actor.pose(4.68, "", DT)
		if frame < 16: continue
		for index in range(14, 29):
			var point := rig.get_bone_global_pose(rig.find_bone("Tail%02d" % index)).origin
			ground_gap = minf(ground_gap, point.y - grade.y * point.z)
	check(ground_gap > .14, "the brush clears rising ground behind a descending runner")
	actor.floor_height = Callable()
	actor.position.y = .0
	grade = Vector2.ZERO
	for frame in 12: actor.pose(.0, "", DT)
	check(rig.get_bone_global_pose(rump).origin.z - rig.get_bone_global_pose(tip).origin.z > 1.2,
		"the tail trails the hips after braking")
	for frame in 90: actor.pose(.0, "", DT)
	check(rig.get_bone_global_pose(rump).origin.z - rig.get_bone_global_pose(tip).origin.z < .70,
		"the tail recovers its curl at rest")
	check(actor.hand_socket.visible, "resume the assignment after stopping")
	actor.set_assignment("")
	for frame in 140: actor.pose(.0, "sit", DT, true)
	check(actor._bramble.coat.get_blend_shape_value(0) > .99, "sit on rounded forepaws")
	var soles := paw_heights(paw_points(actor._bramble.coat, rig, true), rig) - Vector4.ONE * Actor.Bramble.SEAT
	check(soles.abs()[soles.abs().max_axis_index()] < .012, "all four paws rest on the seat")
	# The tip curls back toward the body. Measure the outer loop instead.
	var curl := rig.get_bone_global_pose(rig.find_bone("Tail13")).origin
	check(rig.get_bone_global_pose(rump).origin.y < .44 and curl.x < -.52,
		"fold the haunches and sweep the tail aside on a seat")
	var seated_tip := rig.get_bone_global_pose(tip).origin
	check(seated_tip.x > -.08 and seated_tip.z > .50 and seated_tip.y < .44, "the tip wraps in front of the paws")
	var props = preload("res://world/worker_props.gd").new()
	props._unpack(actor, 0, true)
	var cushion: AABB = props.chair.get_aabb()
	check(absf(cushion.end.y * .812 - Actor.Bramble.SEAT * actor._model.scale.y) < .005,
		"Bramble's portable seat supports the paws and leaves the tail free")
	props._put_away()
	for frame in 60: actor.pose(.0, "", DT)
	for frame in 42: actor.pose(.0, "", DT, false, -1., true)
	check(absf(actor._model.basis.y.normalized().x) > .95, "Bramble rolls onto a flank")
	check(absf(actor._knockout_bounds.position.y) < .009, "the curled coat settles against the ground")
	var fallen_tail := rig.to_global(rig.get_bone_global_pose(tip).origin)
	check(fallen_tail.y > actor.global_position.y + .03, "the tail clears the floor during the fall")
	for frame in 42: actor.pose(.0, "", DT)
	check(actor._model.basis.y.normalized().y > .999, "Bramble rises back onto the paws")
	bramble_outing_stop()
	actor.setup("fox")
	check(not actor._bramble and actor._part.Head.layers != 0, "a replacement visitor uses its own mesh")


func bramble_outing_stop() -> void:
	var props = preload("res://world/worker_props.gd").new()
	var seat := preload("res://world/props.gd").make("chair", 0)
	root.add_child(seat)
	var world := SeatWorld.new()
	world.nodes["chair"] = seat
	var game := {"stage": world}
	var work := {
		"_reached": true, "outing": {"seat": "chair", "seat_slot": 0}, "action": "command",
		"station": "", "look_at": Vector3.INF, "aside": false, "dismissed": false,
		"window_attention": false, "seeking": false, "tint": 0,
	}
	var guest := {
		"actor": actor, "vel": Vector2.ZERO,
		"passing": preload("res://world/courtesy.gd").new(),
	}
	actor.position = Vector3(.0, .0, 1.50)
	var stop := actor.position
	var rest_height := actor._upright_model.origin.y
	var takeoff := .0
	for frame in 105:
		props.update(game, work, guest, DT, null, false)
		actor.pose(.0, "", DT, props.seated)
		takeoff = maxf(takeoff, actor._model.position.y - rest_height)
	check(props.island_seat == "chair" and props.seated and props.unfolded,
		"Bramble keeps the outing stop while the stool is open")
	check(actor.position.is_equal_approx(stop) and is_instance_valid(props.chair) and props.screen == null,
		"Bramble sits at the approach with the brush clear of the furniture")
	check(actor.assignment == "command", "a worker can keep the task pose on the stool")
	check(takeoff > .18 and is_equal_approx(actor._model.position.y, rest_height),
		"Bramble lifts its paws over the stool and lands on it")
	work._reached = false
	var departure := .0
	for frame in 95:
		props.update(game, work, guest, DT, null, false)
		actor.pose(.0, "", DT, props.seated)
		departure = maxf(departure, actor._model.position.y - rest_height)
	check(props.island_seat.is_empty() and not props.seated and not is_instance_valid(props.chair),
		"leaving the outing packs the stool and frees the reservation")
	check(departure > .18 and is_equal_approx(actor._model.position.y, rest_height),
		"Bramble lifts clear of the packing stool and returns to the ground")
	work._reached = true
	for frame in 16:
		props.update(game, work, guest, DT, null, false)
		actor.pose(.0, "", DT, props.seated)
	check(actor._perch_height > .18, "interrupt the stool during lift")
	props.clear(world)
	actor.pose(.0, "", DT)
	check(is_zero_approx(actor._perch_height) and is_equal_approx(actor._model.position.y, rest_height),
		"clearing the outing also clears the lift")
	var stock := GameConfig._sections
	var rig := actor._bramble.skeleton
	var samples := paw_points(actor._bramble.coat, rig)
	for gesture_speed: float in [.25, 3.]:
		var settings := stock.duplicate(true)
		var animation: Dictionary = settings.get_or_add("world.animation", {})
		animation["character_gesture_speed"] = gesture_speed
		GameConfig._replace_sections(settings, GameConfig._local_sections)
		work._reached = true
		for frame in 100:
			props.update(game, work, guest, DT, null, false)
			actor.pose(.0, "", DT, props.seated)
		work._reached = false
		for frame in 100:
			props.update(game, work, guest, DT, null, false)
			actor.pose(.0, "", DT, props.seated)
			if not props.unfolded: break
		var paws := paw_heights(samples, rig)
		var left := rig.to_global(Vector3.UP * paws.x).y - actor.global_position.y
		var right := rig.to_global(Vector3.UP * paws.z).y - actor.global_position.y
		check(not props.unfolded and maxf(absf(left), absf(right)) < .012,
			"hind paws return to the floor as the stool packs at %.2fx gesture speed" % gesture_speed)
	GameConfig._replace_sections(stock, GameConfig._local_sections)
	seat.free()


func courier() -> void:
	var skin := actor._courier
	var rig := skin.skeleton
	var face := skin.face
	var suit := skin.suit
	var features := ["BlinkL", "BlinkR", "LiftL", "LiftR", "AimXPos", "AimXNeg",
		"AimZPos", "AimZNeg", "Laugh", "Ooh", "Focus", "Worry", "JawOpen",
		"LidSweepL", "LidSweepR", "SmileLidL", "SmileLidR"]
	for i in features.size():
		check(face.find_blend_shape_by_name(features[i]) == i, "facial control " + features[i])
	check(skin.hands[0].find_blend_shape_by_name("GripL") == 0 and skin.hands[1].find_blend_shape_by_name("GripR") == 0,
		"independent palm grips")
	for side in 2:
		check(valid_weights(skin.eyes[side], "mixamorig_Head"), "independent eye follows the Mixamo head")
		check(skin.eyes[side].material_override != face.material_override, "eyes use separate paint")
	check(suit.is_visible_in_tree() and actor._part.Body.layers == 0 and actor._part.HandL.layers == 0,
		"draw the layered skin without the contact hulls")
	var layers := rig.get_children().filter(func(c): return c is MeshInstance3D)
	check(layers.size() == 24, "independent eyes, hair crown, cap, outfit, soles and laces")
	for part in ["KittFace", "KittScalp", "KittCurls", "KittCap", "KittVisor", "KittStrap"]:
		var layer := rig.get_node_or_null(part) as MeshInstance3D
		var bone := "" if part == "KittFace" else "mixamorig_Head"
		check(layer != null and valid_weights(layer, bone), "separate head layer " + part)
	for side in ["L", "R"]:
		check(rig.get_node_or_null("KittSleeve" + side) is MeshInstance3D, "independent sleeve " + side)
	for layer in layers:
		check(valid_weights(layer), "%s has normalized weights on the imported armature" % layer.name)
	var source := 0
	for i in rig.get_bone_count():
		if String(rig.get_bone_name(i)).begins_with(Actor.Courier.SourceRig.PREFIX):
			source += 1
			var parent := rig.get_bone_parent(i)
			check(parent == -1 if rig.get_bone_name(i) == &"mixamorig_Hips" else parent >= 0
				and String(rig.get_bone_name(parent)).begins_with(Actor.Courier.SourceRig.PREFIX),
				"preserve Mixamo parent for " + rig.get_bone_name(i))
	check(source == 65, "all source joints include the fingers, clavicles and toe chains")
	watch_fit(rig)
	check(face.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] != null, "portrait UVs survive import")
	settle("")
	skin.expression(actor, .0, .0, .72, -.66)
	var gaze := Vector2(face.get_blend_shape_value(Actor.Courier.RIGHT), face.get_blend_shape_value(Actor.Courier.DOWN))
	check(gaze.x > .0 and gaze.y > .0 and gaze.length() <= .601, "diagonal gaze stays within the eyelids")
	skin.expression(actor, 1., .0, .72, -.66)
	check(is_zero_approx(face.get_blend_shape_value(Actor.Courier.RIGHT))
		and is_zero_approx(face.get_blend_shape_value(Actor.Courier.DOWN)), "closed lids take over the gaze loops")
	skin.look(Vector2(.5, 1.), .75, Vector2(.4, .0), Vector2(.14, .62))
	check(is_equal_approx(face.get_blend_shape_value(Actor.Courier.SWEEP_L), 1.)
		and is_zero_approx(face.get_blend_shape_value(Actor.Courier.BLINK_L))
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.BLINK_R), .25)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.SMILE_LID_R), .75),
		"the upper lid rounds the globe before the lashes meet on the chosen cheek arc")
	check(is_equal_approx(skin.eyes[1].get_blend_shape_value(1), .75)
		and is_zero_approx(skin.eyes[0].get_blend_shape_value(1)), "one lid closes over its own eye")
	check(is_equal_approx(face.get_blend_shape_value(Actor.Courier.RIGHT), .4)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.LIFT_L), .14)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.LIFT_R), .62),
		"a wink preserves the open eye's target and independent brow shapes")
	skin.mouth(.7, .7, .0, .0, .23)
	check(is_equal_approx(face.get_blend_shape_value(Actor.Courier.LAUGH), .5)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.OOH), .5)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.JAW), .23),
		"the lips blend within the sculpted range while the chin opens independently")
	var in_phase := true
	for frame in 100:
		actor.position.z += 5.46 * DT
		actor.pose(5.46, "", DT)
		var phase := fposmod(.625 + actor._gait._cycle, 1.)
		in_phase = in_phase and is_equal_approx(skin._run_at, phase * Actor.Courier.RUN.length)
	var finger := rig.find_bone(&"mixamorig_RightHandIndex1")
	check(rig.get_bone_pose_rotation(finger).angle_to(rig.get_bone_rest(finger).basis.get_rotation_quaternion()) > .15,
		"running curls the imported index finger")
	check(in_phase, "run track follows foot phase through acceleration and changing sway")
	check(skin.hands[0].get_blend_shape_value(0) > .95 and skin.hands[1].get_blend_shape_value(0) > .95,
		"compress both palms while running")
	check(actor._part.ArmR.quaternion.angle_to(Actor.Courier.RUN.rotation_track_interpolate(0, skin._run_at)) < .005,
		"running arms follow the Blender action at the current footfall phase")
	for key in Actor.Courier.JOINTS:
		var joint := rig.get_bone_global_pose(rig.find_bone(key))
		check(rig.to_global(joint.origin).distance_to(actor._part[key].global_position) < .0001,
			"skin follows the fitted joint " + key)
	settle("wave")
	check(skin.hands[1].get_blend_shape_value(0) < .05 and face.get_blend_shape_value(Actor.Courier.LAUGH) > .4,
		"open palm and smile during a greeting")
	check(actor._part.ArmR.quaternion.angle_to(Actor.Courier.WAVE.rotation_track_interpolate(3, skin._wave_at)) < .005,
		"greeting uses the mirrored arm track")
	settle("phone")
	check(skin.hands[1].get_blend_shape_value(0) > .4 and skin.hands[0].get_blend_shape_value(0) < .15,
		"only the holding palm tightens around the phone")
	actor.position = Vector3.ZERO
	settle("")


func watch_fit(rig: Skeleton3D) -> void:
	var device := preload("res://plugins/bundled/watch/wristwatch.gd").new()
	const ID := &"nooken.watch"
	check(actor.attach_accessory(ID, &"ForearmL", device), "equip the watch")
	var forearm := rig.find_bone("mixamorig_RightForeArm")
	var hand := rig.find_bone("mixamorig_RightHand")
	for action in ["", "inspect_wrist"]:
		settle(action)
		rig.force_update_all_bone_transforms()
		var wrist := rig.get_bone_global_pose(hand).origin
		var elbow := rig.get_bone_global_pose(forearm).origin
		var cuff := rig.to_local(device.global_position)
		var axis := wrist.direction_to(elbow)
		var distance := (cuff - wrist).dot(axis)
		var offset := (cuff - wrist).slide(axis).length()
		check(absf(distance - .038) < .002 and offset < .007,
			"watch cuff fits above the wrist in '%s' (%.4f m along, %.4f m off-center)" % [action, distance, offset])
	actor.detach_accessory(ID)
	settle("")


func valid_weights(suit: MeshInstance3D, rigid_bone := "",
		prefix := Actor.Courier.SourceRig.PREFIX) -> bool:
	var arrays := suit.mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	if not count or weights.size() != count * 4 or bones.size() != weights.size():
		return false
	for i in count:
		var total := .0
		for j in 4:
			var at := i * 4 + j
			if weights[at] == .0:
				continue
			if weights[at] < .0 or bones[at] < 0 or bones[at] >= suit.skin.get_bind_count():
				return false
			var joint := String(suit.skin.get_bind_name(bones[at]))
			if not joint.begins_with(prefix):
				return false
			if not rigid_bone.is_empty() and joint != rigid_bone:
				return false
			total += weights[at]
		# Godot stores four quantized weights per imported vertex.
		if not is_finite(total) or absf(total - 1.) > .0001:
			return false
	return true


func visor() -> void:
	var gear := Visor.new()
	var head: Node3D = actor._part.Head
	check(not actor.get_accessory(&"nooken.visor"), "headset starts off")
	check(actor.attach_accessory(&"nooken.visor", &"Head", gear, true) and gear.mesh and gear.get_parent() == head,
		"visor attached to the animated head")
	gear.show()
	var follows_head := true
	for frame in 60:
		actor.pose(3.6 if frame < 30 else 0., "" if frame < 30 else "phone", DT)
		follows_head = follows_head and gear.is_visible_in_tree() and gear.global_transform.is_equal_approx(head.global_transform)
	check(follows_head, "Headset follows walking and phone poses")
	check(actor._part.HatPost.visible and not actor._part.HatStraw.visible, "The headset leaves Kitt’s original cap in place")
	actor.detach_accessory(&"nooken.visor")
	check(not actor.get_accessory(&"nooken.visor"), "unregistered headset leaves the head socket")


func altitude(point: Vector2) -> float:
	return point.dot(grade)


func gait(speed: float, fps: int, slope: Vector2, turn: bool) -> void:
	var dt := 1. / fps
	actor.position = Vector3.ZERO
	actor.rotation.y = .29
	grade = slope
	var normal := Vector3(-slope.x, 1., -slope.y)
	var anchors := [Vector2.INF, Vector2.INF]
	var steps := 0
	var drift := .0
	var lowest := 1.
	var highest := .0
	var clearance := .0
	var angle := .0
	var previous := Quaternion.IDENTITY
	# Fast sampling exposes single-frame knee locks between ordinary frames.
	var measure := actor.kind == "player" and fps == 144 and slope == Vector2.ZERO
	var last_knee := [0., 0.]
	var least_bend := INF
	var most_bend := -INF
	var knee_rate := .0
	var low_head := INF
	var high_head := -INF
	for frame in fps * 3:
		if turn:
			actor.rotation.y += 1.95 * dt
		actor.position += actor.basis.z * speed * dt
		actor.position.y = altitude(Vector2(actor.position.x, actor.position.z))
		actor.pose(speed, "", dt)
		if frame < fps:
			continue
		steps += int(actor.footfall)
		if measure:
			var height: float = actor._part.Head.global_position.y
			low_head = minf(low_head, height)
			high_head = maxf(high_head, height)
		var both := 1.
		for i in 2:
			var foot := actor._gait.feet[i]
			if measure:
				var knee := foot.calf.rotation_degrees.x
				least_bend = minf(least_bend, knee)
				most_bend = maxf(most_bend, knee)
				if frame > fps:
					knee_rate = maxf(knee_rate, absf(knee - last_knee[i]) / dt)
				last_knee[i] = knee
			var shoe := foot.shoe
			var bottom := 1.
			for v in shoe.global_transform * vertices[shoe.name]:
				bottom = minf(bottom, normal.dot(v))
			both = minf(both, bottom)
			if foot.planted:
				clearance = maxf(clearance, absf(bottom))
			if foot.planted and is_zero_approx(foot.pitch):
				var mark := Vector2(shoe.global_position.x, shoe.global_position.z)
				if anchors[i].is_finite():
					drift = maxf(drift, anchors[i].distance_to(mark))
				anchors[i] = mark
			else:
				anchors[i] = Vector2.INF
			if i == 0:
				var next := foot.thigh.quaternion
				if frame > fps:
					angle = maxf(angle, previous.angle_to(next))
				previous = next
		lowest = minf(lowest, both)
		highest = maxf(highest, both)
	var label := "%.2f m/s %d Hz slope %s " % [speed, fps, slope]
	check(lowest >= -.0001, label + "sole below terrain %f" % lowest)
	check(highest <= (.09 if speed > 3. else .05), label + "air time %f" % highest)
	check(clearance < .0001, label + "heel or toe contact %f" % clearance)
	check(drift < (.006 if turn else .00025), label + "flat-foot drift %f" % drift)
	check(angle < .75, label + "knee flips %f" % angle)
	check(steps >= 4 and steps <= 12, label + "footstep cadence %d" % steps)
	if measure:
		var running := speed > 3.
		check(least_bend > 8. and most_bend < (115. if running else 95.),
			label + "knee flex %.1f to %.1f degrees" % [least_bend, most_bend])
		check(knee_rate < (1800. if running else 1250.), label + "knee rate %.1f degrees/s" % knee_rate)
		check(highest < (.035 if running else .016), label + "both shoes aloft %.4f m" % highest)
		check(high_head - low_head < (.047 if running else .035),
			label + "head excursion %.4f m" % (high_head - low_head))


# Sample the imported joints and soles independently of the attachment hulls.
# Toe bones inherit the foot rigidly throughout a stride.
func visible_stride(speed: float, slope: Vector2) -> void:
	var rig := actor._courier.skeleton
	var soles: Array[PackedVector3Array] = []
	var limbs: Array[Dictionary] = []
	var normal := Vector3(-slope.x, 1., -slope.y)
	grade = slope
	actor.transform = Transform3D.IDENTITY
	for i in 2:
		var side := "Right" if i == 0 else "Left"
		var limb := {}
		for key in ["UpLeg", "Leg", "Foot", "Hand", "Arm"]:
			limb[key] = rig.find_bone("mixamorig_" + side + key)
		limbs.append(limb)
		var suffix := "L" if i == 0 else "R"
		for part in ["KittShoe", "KittSole", "KittLaces"]:
			var layer := rig.get_node(part + suffix) as MeshInstance3D
			check(valid_weights(layer, "mixamorig_" + side + "Foot"), "%s is rigid on the %s foot" % [part, side])
		var sole := rig.get_node("KittSole" + suffix) as MeshInstance3D
		var points: PackedVector3Array = sole.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		soles.append(rig.get_bone_global_rest(limb.Foot).affine_inverse() * points)
	var contact := .0
	var air := .0
	var lowest := INF
	var drift := .0
	var last := [Vector3.INF, Vector3.INF]
	var previous := [NAN, NAN]
	var knee_rate := .0
	var flex := INF
	var peak_flex := .0
	var ankle := .0
	var swing := .0
	var grin := .0
	var wrist_height := -INF
	var stride := .0
	const HZ := 144
	for frame in HZ * 2:
		actor.position.z += speed / HZ
		actor.position.y = altitude(Vector2(.0, actor.position.z))
		actor.pose(speed, "", 1. / HZ)
		if frame < HZ: continue
		grin = maxf(grin, actor._courier.face.get_blend_shape_value(Actor.Courier.LAUGH))
		var bottom := INF
		for i in 2:
			var limb := limbs[i]
			var foot := actor._gait.feet[i]
			var pose := rig.get_bone_global_pose(limb.Foot)
			var shoe := rig.global_transform * pose
			var clearance := INF
			for pt in shoe * soles[i]:
				clearance = minf(clearance, normal.dot(pt))
			bottom = minf(bottom, clearance)
			if foot.planted:
				contact = maxf(contact, absf(clearance))
			if foot.planted and is_zero_approx(foot.pitch):
				if last[i].is_finite(): drift = maxf(drift, last[i].distance_to(shoe.origin))
				last[i] = shoe.origin
			else:
				last[i] = Vector3.INF
			var hip := rig.get_bone_global_pose(limb.UpLeg).origin
			var knee := rig.get_bone_global_pose(limb.Leg).origin
			var angle := rad_to_deg((knee - hip).angle_to(pose.origin - knee))
			flex = minf(flex, angle)
			peak_flex = maxf(peak_flex, angle)
			# The source foot points down toward the toes in rest pose.
			# Compare deltas so bone roll and that tilt do not count as flexion.
			var shin := rig.get_bone_global_pose(limb.Leg).basis * rig.get_bone_global_rest(limb.Leg).basis.inverse()
			var sole := pose.basis * rig.get_bone_global_rest(limb.Foot).basis.inverse()
			ankle = maxf(ankle, rad_to_deg(shin.z.angle_to(sole.z)))
			if is_finite(previous[i]):
				knee_rate = maxf(knee_rate, absf(angle - previous[i]) * HZ)
			previous[i] = angle
			var wrist := rig.get_bone_global_pose(limb.Hand).origin
			var arm := rig.get_bone_global_pose(limb.Arm).origin
			wrist_height = maxf(wrist_height, wrist.y - arm.y)
			swing += (wrist.z - arm.z) * (hip.z - pose.origin.z)
			stride = maxf(stride, wrist.z - arm.z)
		air = maxf(air, bottom)
		lowest = minf(lowest, bottom)
	var label := "visible %.2f m/s slope %s " % [speed, slope]
	var running := speed > 3.
	check(grin < .001, label + "no automatic smile during locomotion")
	check(contact < .0002 and lowest > -.0002, label + "sole contact %.5f, lowest %.5f" % [contact, lowest])
	check(drift < .00025, label + "support drift %.5f" % drift)
	check(swing > .0 and stride > (.14 if running else .09) and wrist_height < -.05,
		label + "opposing arms below shoulders %.3f, %.3f, %.3f" % [swing, stride, wrist_height])
	if slope == Vector2.ZERO:
		check(ankle < 29., label + "peak shoe rotation relative to shin %.2f degrees" % ankle)
		check(peak_flex < (96. if running else 86.), label + "peak knee bend %.2f degrees" % peak_flex)
		check(flex > 10. and knee_rate < (1500. if running else 1100.),
			label + "minimum knee flex %.2f, peak rate %.2f degrees/s" % [flex, knee_rate])
		check(air > .009 and air < .04 if running else air < .002,
			label + "double flight %.5f m" % air)


func settle(action: String, seated := false) -> void:
	for frame in 48:
		actor.pose(.0, action, DT, seated)


func face_gap(part: StringName) -> float:
	var local := actor._part[&"Head"].global_transform.affine_inverse()
	var relative := local * actor._part[part].global_transform
	var result := 9.
	var radius: Vector3 = RADII[actor.kind]
	for v in relative * vertices[part]:
		result = minf(result, ((v - FACE) / radius).length())
	return result


func portraits() -> void:
	var head := actor._part[&"Head"]
	actor.set_interest(Vector3(1.35, 1.28, 1.6))
	settle("")
	check(head.global_basis.z.normalized().x > .34, "turn to face a visitor")
	actor.set_interest()
	settle("")
	check(absf(head.global_basis.z.normalized().x) < .21, "return gaze to horizon")
	for pose in Actor.PHOTO_POSES:
		var near := 9.
		actor._age = .0
		actor.set_interest(Vector3(.65, .34, .91))
		settle(pose)
		for frame in 110:
			if frame == 51:
				actor.set_interest(Vector3(.0, 3., 4.))
			actor.pose(.0, pose, DT)
			near = minf(near, minf(face_gap(&"HandL"), face_gap(&"HandR")))
		check(near > .999, "%s hand intersects face %f" % [pose, near])
		match pose:
			"wave": check(actor._palms[1].y > .73 and actor._palms[0].y < .58, "one hand raised")
			"joy": check(actor._palms[0].y > .76 and actor._palms[1].y > .76, "both arms raised")
			"thinking": check(actor._palms[1].y > .79 and actor._palms[0].y > .54, "chin and chest")
			"sleepy":
				var closed: bool = actor._courier.face.get_blend_shape_value(Actor.Courier.BLINK_R) > .95 if actor.kind == "player" else actor._part[&"LashR"].visible
				check(closed and actor._palms[0].distance_to(actor._palms[1]) < .19, "eyes closed and palms together")
	actor.set_interest()
	settle("")


func transitions() -> void:
	# Switching expression mid-greeting should start from rest without
	# throwing a hand across the character's face or dropping a handset.
	settle("wave")
	var peak := .0
	var gap := 9.
	for next in ["thinking", "joy", "phone", "wave", "sleepy", ""]:
		for frame in 41:
			var prior := actor._palms[1]
			actor.pose(.0, next, DT)
			peak = maxf(peak, prior.distance_to(actor._palms[1]))
			gap = minf(gap, face_gap(&"HandR"))
			if actor.phone_socket.visible:
				gap = minf(gap, face_gap(&"Phone"))
	check(peak < .163, "transition impulse %f" % peak)
	check(gap > .997, "face clearance in transition %f" % gap)


func interactions() -> void:
	for beat in ["pickup", "place", "tap", "stow"]:
		actor.gesture(beat, Vector3(.13, .29, .73))
		var reach := .0
		var retreat := .0
		for frame in 84:
			actor.pose(.0, "", DT)
			reach = maxf(reach, actor._palms[1].z)
			retreat = minf(retreat, actor._palms[1].z)
		check(retreat < -.063 if beat == "stow" else reach > .26, "%s reach %.3f to %.3f" % [beat, retreat, reach])
		check(actor._gesture.is_empty() and absf(actor._palms[1].z) < .08, beat + " releases arm")
	actor.show_phone_model(false)
	settle("phone")
	check(actor.phone_socket.visible and not actor._part[&"Phone"].visible, "external handset mount")
	check(face_gap(&"Phone") > 1.12, "handset clear of chin")
	actor.show_phone_model(true)
	for size in [Vector3(.09, .023, .045), Vector3(.22, .18, .11), Vector3(.49, .49, .49)]:
		actor.held_size = size
		actor.gesture("pickup")
		actor.pose(.0, "carry", DT)
		check(actor.hand_socket.visible and not actor.phone_socket.visible, "carry replaces phone")
		settle("carry")
		actor.gesture("wave")
		var gap := .0
		for frame in 53:
			actor.pose(2.94, "carry", DT)
			var box := actor.hand_socket.global_transform.affine_inverse()
			for point in actor._palms:
				var palm := box * actor._model.global_transform * point
				var half := actor.held_size * .5
				gap = maxf(gap, palm.distance_to(palm.clamp(-half, half)))
		check(gap <= .079, "grip on %s while walking %f" % [size, gap])
	settle("")
	settle("")


func keyboard() -> void:
	var ankle: Vector3 = actor._part[&"FootL"].global_position
	actor.pose(.0, "sit", DT, true)
	check(actor._part[&"FootL"].global_position.distance_to(ankle) < .04, "enter the seated pose without snapping the ankle")
	settle("sit", true)
	check(actor._part[&"FootL"].global_position.z > .16, "ankle ahead of seat after settling")
	settle("phone", true)
	check(actor.phone_socket.visible and actor._part[&"FootR"].global_position.z > .16, "seated phone")
	var target := Vector3(.0, .751, .48)
	actor.set_interest(target)
	settle("work", true)
	for part in [&"HandL", &"HandR"]:
		var closest := 1.
		var lifted := .0
		for frame in 124:
			actor.pose(.0, "work", DT, true)
			var key := 1.
			for p in actor._part[part].global_transform * vertices[part]:
				if p.z > .331:
					key = minf(key, p.y)
			closest = minf(closest, key)
			lifted = maxf(lifted, key)
		check(closest > .771 and closest < .787, "%s key contact %.3f" % [part, closest])
		check(lifted > .797 and lifted < .823, "%s key release %.3f" % [part, lifted])
	actor.set_interest()
	settle("")
	check(actor._part[&"FootL"].global_position.z < .03, "stand again")


func field_notes() -> void:
	var book := actor._part[&"Notebook"]
	var pen := actor._part[&"Pencil"]
	var rest := pen.transform
	check(not book.visible and pen.visible, "pencil tucked away")
	actor.set_interest(Vector3(.36, .33, 1.2))
	settle("work")
	check(book.visible and pen.visible, "open notebook")
	var minimum := Vector3.INF
	var maximum := -Vector3.INF
	var error := .0
	for frame in 425:
		actor.pose(.86, "work", DT)
		var tip := book.global_transform.affine_inverse() * pen.global_position
		minimum = minimum.min(tip)
		maximum = maximum.max(tip)
		var grip := pen.global_transform * (Actor._BARREL * .472)
		var paw := actor._model.global_transform * actor._palms[1]
		error = maxf(error, paw.distance_to(grip))
	check(maximum.x - minimum.x > .092 and maximum.y - minimum.y > .087, "write several lines")
	check(absf(maximum.z + .024) < .001 and minimum.z < -.058, "lift nib between rows")
	check(error < .003, "keep pencil in paw %f" % error)
	actor.set_interest()
	settle("")
	check(not book.visible and pen.visible and pen.transform.is_equal_approx(rest), "return pencil to ear")


func high_rate() -> void:
	# Simulate an uncapped display. Reusing scale from the last animation
	# frame originally accumulated enough drift to invalidate arm rotations.
	var actions := ["phone", "work", "carry", "wave", "joy", "thinking", "sleepy", "sit", ""]
	actor._age = 1.
	var worst := .0
	for action in actions:
		for frame in 1300:
			if frame % 240 == 25:
				actor.gesture("tap")
			actor.pose(2.94 if frame > 800 else .0, action, .001)
			for key in [&"ArmL", &"ArmR"]:
				var joint := actor._part[key].basis
				if not joint.is_finite():
					check(false, "non-finite joint in " + action)
					return
				worst = maxf(worst, absf(joint.determinant() - 1.))
				if worst > .000002:
					check(false, "arm drift %.9f in %s" % [worst, action])
					return
	check(true, "unit rotation at 1000 Hz")


func wall_support() -> void:
	const Clearance := preload("res://world/people/clearance.gd")
	var native := Clearance.Part._native_support
	if ClassDB.class_exists(&"IslandBridge"):
		check(native, "the built bridge exposes wall support")
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2., 2., 2.)
	mesh.set_meta(&"clearance_points", PackedVector3Array([
		Vector3(.71, -.54, .29), Vector3(-.35, .7, .1), Vector3(.49, .21, -.67), Vector3(-.8, .3, -.1)
	]))
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var part := Clearance.Part.new(node)
	part.frame = Transform3D(Basis.from_euler(Vector3(.1, -.84, .23)), Vector3(3.123, -1., -.64))
	for direction: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3(.36, 0., -.93).normalized()]:
		for offset: float in [-3., .123456789, .96, 5.]:
			var best := direction.dot(part.frame.origin) + offset
			Clearance.Part._native_support = false
			var expected := part.span(direction, best)
			Clearance.Part._native_support = native
			var actual := part.span(direction, best)
			check(PackedFloat64Array([actual]).to_byte_array() == PackedFloat64Array([expected]).to_byte_array(),
				"rotated wall support preserves the exact span and incoming maximum")
	node.free()
