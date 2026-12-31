extends SceneTree
## Exercise live meshes and articulation, independent of the island, files or network.
## godot --headless --path island --script res://qa/people_test.gd

const Actor := preload("res://world/people/actor.gd")
const Clips := preload("res://world/people/character_clips.gd")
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


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, condition: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", actor.kind, " ", condition)


func run() -> void:
	player_takes()
	player_rest()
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


func player_rest() -> void:
	var child := Actor.new()
	root.add_child(child)
	child.setup("player")
	var skin := child._courier
	var face := skin.face
	var curious := false
	var content := false
	var focused := false
	var fixed := true
	var start := child.position
	for f in 810:
		child.pose(.0, "", DT)
		fixed = fixed and not child.footfall and child.position == start
		if f == 135:
			curious = face.get_blend_shape_value(Actor.Courier.GASP) > .4 and child._part.Head.rotation.y > .3 \
				and face.get_blend_shape_value(Actor.Courier.OOH) < .001 and face.get_blend_shape_value(Actor.Courier.JAW) < .001
		if f == 385:
			content = face.get_blend_shape_value(Actor.Courier.LAUGH) > .24 and skin._lids.x > .9 \
				and face.get_blend_shape_value(Actor.Courier.JAW) < .04
		if f == 635:
			focused = face.get_blend_shape_value(Actor.Courier.WORRY) > .32 and face.get_blend_shape_value(Actor.Courier.WORRY) < .4 \
				and face.get_blend_shape_value(Actor.Courier.FOCUS) > .27 and child._part.Head.rotation.x > .14
	check(fixed and curious and content and focused, "look up, stretch and inspect the shoes without walking")
	for f in 137: child.pose(.0, "", DT)
	check(child._part.Head.rotation.y < -.3, "notice something on the other side next time")
	for f in 13:
		child.position.z += 2.94 * DT
		child.pose(2.94, "", DT)
	check(child._gait.move > .9 and face.get_blend_shape_value(Actor.Courier.GASP) < .001,
		"walking interrupts an idle glance")
	for f in 142: child.pose(.0, "", DT)
	check(skin.idle.stretch > .8, "the next stop starts a different idle beat")
	child.gesture("message")
	for f in 14: child.pose(.0, "", DT)
	check(child._daily.active and skin.idle.stretch == .0, "a delivery interrupts the stretch")
	child.free()


func shorts_fit(rig: Skeleton3D) -> bool:
	# A half turn down the thigh can leave the shoes correctly positioned
	# while collapsing the shared pelvis/thigh weights into a narrow ring.
	for side in ["L", "R"]:
		var thigh := rig.find_bone("Red_Thigh_" + side)
		var shin := rig.find_bone("Red_Shin_" + side)
		var axis := rig.get_bone_rest(shin).origin.normalized()
		var rest := rig.get_bone_rest(thigh).basis.get_rotation_quaternion()
		var delta := rest.inverse() * rig.get_bone_pose_rotation(thigh)
		var spin := Vector3(delta.x, delta.y, delta.z).dot(axis)
		if absf(spin) > .2: return false
	return true


func check_scramble(mixer: AnimationPlayer, rig: Skeleton3D, seconds: float) -> void:
	var left := rig.find_bone("Red_Middle_2_L")
	var right := rig.find_bone("Red_Middle_2_R")
	var chest := rig.find_bone("Red_Chest")
	var ankle := rig.find_bone("Red_Foot_R")
	# The soles extend .111 below the ankle and curled fingers reach .068
	# below the middle knuckle in the planted pose, before actor scaling.
	mixer.seek(.08 * seconds, true)
	check(absf(rig.get_bone_global_pose(ankle).origin.y - .111) < .01, "heel stays down through the lunge")
	mixer.seek(.137 * seconds, true)
	var a := rig.get_bone_global_pose(left).origin
	var b := rig.get_bone_global_pose(right).origin
	check(absf(a.y - .068) < .01 and absf(b.y - .068) < .01, "catch the fall on both palms")
	mixer.seek(.177 * seconds, true)
	check(rig.get_bone_global_pose(right).origin.distance_to(b) < .01
		and rig.get_bone_global_pose(left).origin.y > a.y + .065, "hold the far hand while reaching")
	mixer.seek(.205 * seconds, true)
	var reach := rig.get_bone_global_pose(left).origin
	check(reach.x < a.x - .24 and absf(reach.y - a.y) < .01, "plant the near hand further from the eye")
	mixer.seek(.232 * seconds, true)
	check(rig.get_bone_global_pose(left).origin.distance_to(reach) < .01
		and rig.get_bone_global_pose(right).origin.y > b.y + .065, "transfer weight and reach again")
	mixer.seek(.263 * seconds, true)
	var second := rig.get_bone_global_pose(right).origin
	check(second.x < b.x - .15 and absf(second.y - b.y) < .01
		and rig.get_bone_global_pose(chest).origin.y < .26
		and rig.get_bone_global_pose(ankle).origin.y > 1., "resist low as the heels lift")
	mixer.seek(.313 * seconds, true)
	check(rig.get_bone_global_pose(left).origin.y > .18
		and rig.get_bone_global_pose(right).origin.y < .09, "the two hands lose their grip separately")


func player_takes() -> void:
	var player: Node3D = Actor.Courier.MODEL.instantiate()
	root.add_child(player)
	var mixer: AnimationPlayer = player.get_node("AnimationPlayer")
	mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var rig: Skeleton3D = player.get_node("Kitt/Skeleton3D")
	var top: MeshInstance3D = rig.get_node("Courier")
	var arms: MeshInstance3D = rig.get_node("Limbs")
	var joints := PackedInt32Array()
	for i in rig.get_bone_count():
		if String(rig.get_bone_name(i)).begins_with(Actor.Courier.SourceRig.PREFIX):
			joints.append(i)
	for socket in ["Head", "Body", "LeftWrist", "RightWrist", "Carry", "Phone"]:
		check(player.get_node_or_null(socket + "Socket") is Node3D, socket + " attachment")
	for key: StringName in Clips.ALLOWED:
		check(mixer.has_animation(key), "shipped take " + key)
		if not mixer.has_animation(key): continue
		var clip := mixer.get_animation(key)
		check(clip.length > .0, "nonempty " + key)
		mixer.play(key)
		var start: Array[Transform3D] = []
		var previous: Array[Quaternion] = []
		var moving := false
		var closed := true
		var stable := true
		var dressed := true
		var hips := rig.find_bone("Red_Hips")
		var root_bone := rig.find_bone("Red_Root")
		var last := Quaternion.IDENTITY
		var turn_arc := .0
		var stages := PackedInt32Array()
		var rigid_head := true
		var head := rig.find_bone("Red_Head")
		var foot := rig.find_bone("Red_Foot_L")
		var chest := rig.find_bone("Red_Chest")
		var rebound := 1.
		var squash := 1.
		var steps := ceili(clip.length * 60.)
		for frame in range(steps + 1):
			mixer.seek(clip.length * frame / steps, true)
			dressed = dressed and shorts_fit(rig)
			if key == &"travel":
				var turn := rig.get_bone_pose_rotation(hips)
				if frame: turn_arc += turn.angle_to(last)
				last = turn
				var skull := rig.get_bone_global_pose(head)
				if frame < steps * .73:
					# Remove the uniform portal shrink. The face must keep its
					# proportions even when a parent turns across the pull.
					var scale := rig.get_bone_pose_scale(root_bone).x
					var axes := skull.basis.scaled(Vector3.ONE / scale)
					for axis in 3:
						rigid_head = rigid_head and absf(axes[axis].length() - 1.) < .002 \
							and absf(axes[axis].dot(axes[(axis + 1) % 3])) < .002
				if frame < steps * .45:
					var spine := rig.get_bone_global_pose(chest).origin - rig.get_bone_global_pose(hips).origin
					match stages.size():
						0: if rig.get_bone_global_pose(foot).origin.x > .50: stages.append(frame)
						1: if spine.length() > .27: stages.append(frame)
						2: if skull.origin.x > .20: stages.append(frame)
				if frame > steps * .75:
					var height := rig.get_bone_pose_scale(root_bone).y
					rebound = maxf(rebound, height)
					squash = minf(squash, height)
			for j in joints.size():
				var pose := rig.get_bone_pose(joints[j])
				var rotation := pose.basis.get_rotation_quaternion()
				if not frame:
					start.append(pose)
					previous.append(rotation)
				if not pose.is_finite() or rotation.angle_to(previous[j]) > 1.0:
					stable = false
				previous[j] = rotation
				if key != &"travel" and not pose.basis.get_scale().is_equal_approx(Vector3.ONE):
					stable = false
				var delta := rotation.angle_to(start[j].basis.get_rotation_quaternion())
				var offset := pose.origin.distance_to(start[j].origin)
				if offset > .0001 or delta > .003: moving = true
				if frame == steps and (delta > .002 or offset > .0001): closed = false
			for side in 2:
				if absf(top.get_blend_shape_value(side) - arms.get_blend_shape_value(side)) > .001:
					stable = false
		check(dressed, "shorts stay untwisted through " + key)
		check(moving, "visible rig moves in " + key)
		check(stable, "continuous joints and matching sleeve correctives in " + key)
		if key == &"travel":
			check(stages.size() == 3 and stages[1] > stages[0] + 5 and stages[2] > stages[1] + 5,
				"feet lead, chest follows and head crosses last")
			check(rigid_head, "the pull preserves the face through turns and the tunnel")
			check(turn_arc < 1.5 * TAU, "turn for landing without extra rolls")
			check(squash < .8 and rebound > 1.08, "compress on impact and spring back")
			check(rig.get_bone_pose_scale(root_bone).is_equal_approx(Vector3.ONE), "finish at natural height")
			check_scramble(mixer, rig, clip.length)
		if key not in Clips.SHOTS:
			check(closed, "seamless loop " + key)
		mixer.stop()
		rig.reset_bone_poses()
	player.free()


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
	actor.setup("fox")
	check(not actor._bramble and actor._part.Head.layers != 0, "a replacement visitor uses its own mesh")


func courier() -> void:
	var skin := actor._courier
	var rig := skin.skeleton
	var face := skin.face
	var suit := skin.suit
	check(face.get_blend_shape_count() == 42, "all sculpted face controls")
	check(suit.find_blend_shape_by_name("Hem.L") == 10 and suit.find_blend_shape_by_name("Hem.R") == 11,
		"left and right hem folds are bound to the jersey")
	var features := {"JawOpen": Actor.Courier.JAW, "Pucker": Actor.Courier.OOH,
		"Smile.L": Actor.Courier.LAUGH, "Frown.L": Actor.Courier.WORRY,
		"Blink.L": Actor.Courier.BLINK_L, "Blink.R": Actor.Courier.BLINK_R,
		"SmileEyes.L": Actor.Courier.SMILE_LID_L, "BrowUp.R": Actor.Courier.LIFT_R,
		"CheekRaise.L": Actor.Courier.CHEEK, "LidTight.L": Actor.Courier.FOCUS,
		"LookRight": Actor.Courier.RIGHT, "Gasp": Actor.Courier.GASP, "TrackGate": 35,
		"LocksUp": Actor.Courier.LOCKS, "TipsDown": 39, "LocksLeft": 41}
	for feature in features:
		check(face.find_blend_shape_by_name(feature) == features[feature], "face control " + feature)
	check(suit.is_visible_in_tree() and actor._part.Body.layers == 0 and actor._part.HandL.layers == 0,
		"draw the dressed player without the contact hulls")
	var layers := rig.get_children().filter(func(c): return c is MeshInstance3D)
	check(layers.size() == 9, "head, body, shirt, shorts, socks and trainers")
	for layer in layers:
		check(valid_weights(layer), "%s has normalized weights on the imported armature" % layer.name)
		check(layer.mesh.surface_get_material(0).albedo_texture != null, "%s has embedded paint" % layer.name)
	check(valid_weights(face, "Red_Head"), "face and cap follow the head")
	check(suit.find_blend_shape_by_name("Sleeve lift.L") == 0 and suit.find_blend_shape_by_name("Shoulder arc.R") == 3
		and skin.limbs.find_blend_shape_by_name("Upper arm lift.R") == 1, "paired shoulder and upper-arm correctives")
	var source := 0
	for i in rig.get_bone_count():
		if String(rig.get_bone_name(i)).begins_with(Actor.Courier.SourceRig.PREFIX):
			source += 1
			var parent := rig.get_bone_parent(i)
			check(parent == -1 if rig.get_bone_name(i) == &"Red_Root" else parent >= 0
				and String(rig.get_bone_name(parent)).begins_with(Actor.Courier.SourceRig.PREFIX),
				"preserve parent for " + rig.get_bone_name(i))
	check(source == 46, "all Red Cap joints including the fingers, clavicles and toes")
	watch_fit(rig)
	settle("")
	skin.expression(actor, .0, .0, .72, -.66)
	var gaze := Vector2(face.get_blend_shape_value(Actor.Courier.RIGHT), face.get_blend_shape_value(Actor.Courier.DOWN))
	check(gaze.x > .0 and gaze.y > .0 and gaze.length() <= .601, "diagonal gaze stays within the eyelids")
	skin.expression(actor, 1., .0, .72, -.66)
	check(is_zero_approx(face.get_blend_shape_value(Actor.Courier.RIGHT))
		and is_zero_approx(face.get_blend_shape_value(Actor.Courier.DOWN)), "closed lids take over the gaze loops")
	skin.look(Vector2(.5, 1.), .75, Vector2(.4, .0), Vector2(.14, .62))
	check(is_equal_approx(face.get_blend_shape_value(Actor.Courier.BLINK_L), .125)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.SMILE_LID_L), .375)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.BLINK_R), .25)
		and is_equal_approx(face.get_blend_shape_value(Actor.Courier.SMILE_LID_R), .75),
		"a wink blends each eye independently between relaxed and smiling lids")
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
	for suffix in ["L", "R"]:
		var finger := rig.find_bone("Red_Index_1_" + suffix)
		var curl := rig.get_bone_pose_rotation(finger).angle_to(rig.get_bone_rest(finger).basis.get_rotation_quaternion())
		check(curl > .15 and curl < .38, "running curls the index finger clear of the palm " + suffix)
		var thumb := rig.get_bone_global_pose(rig.find_bone("Red_Thumb_2_" + suffix)).origin
		var tip := rig.get_bone_global_pose(rig.find_bone("Red_Index_2_" + suffix)).origin
		check(thumb.distance_to(tip) > .051, "thumb clears the curled index finger " + suffix)
	check(in_phase, "run track follows foot phase through acceleration and changing sway")
	check(skin.grip.x > .95 and skin.grip.y > .95,
		"compress both palms while running")
	check(actor._part.ArmR.quaternion.angle_to(Actor.Courier.RUN.rotation_track_interpolate(0, skin._run_at)) < .005,
		"running arms follow the Blender action at the current footfall phase")
	for key in Actor.Courier.JOINTS:
		var joint := rig.get_bone_global_pose(rig.find_bone(key))
		check(rig.to_global(joint.origin).distance_to(actor._part[key].global_position) < .0001,
			"skin follows the fitted joint " + key)
	settle("wave")
	check(skin.grip.y < .05 and face.get_blend_shape_value(Actor.Courier.LAUGH) > .4,
		"open palm and smile during a greeting")
	check(actor._part.ArmR.quaternion.angle_to(Actor.Courier.WAVE.rotation_track_interpolate(3, skin._wave_at)) < .005,
		"greeting uses the mirrored arm track")
	settle("phone")
	check(skin.grip.y > .4 and skin.grip.x < .15,
		"only the holding palm tightens around the phone")
	actor.position = Vector3.ZERO
	settle("")


func watch_fit(rig: Skeleton3D) -> void:
	var device := preload("res://plugins/bundled/watch/wristwatch.gd").new()
	const ID := &"nooken.watch"
	check(actor.attach_accessory(ID, &"ForearmL", device), "equip the watch")
	var forearm := rig.find_bone("Red_Forearm_R")
	var hand := rig.find_bone("Red_Hand_R")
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
		var side := "R" if i == 0 else "L"
		var limb := {}
		var names := {"UpLeg":"Thigh", "Leg":"Shin", "Arm":"Upper_arm", "Hand":"Hand", "Foot":"Foot"}
		for key in names:
			limb[key] = rig.find_bone("Red_" + names[key] + "_" + side)
		limbs.append(limb)
		var sole := rig.get_node("Trainer" + side) as MeshInstance3D
		check(valid_weights(sole, "", "Red_"), "trainer skin weights " + side)
		var points: PackedVector3Array = sole.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		soles.append(rig.get_bone_global_rest(limb.Foot).affine_inverse() * points)
	var contact := .0
	var air := .0
	var lowest := INF
	var drift := .0
	var last: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
	var planted := [false, false]
	var ground := normal.normalized()
	var previous := [NAN, NAN]
	var knee_rate := .0
	var flex := INF
	var peak_flex := .0
	var ankle := .0
	var swing := .0
	var grin := .0
	var lean := .0
	var low := Vector3.INF
	var high := -Vector3.INF
	var roll := .0
	var chest := rig.find_bone("Red_Neck")
	var pelvis := rig.find_bone("Red_Hips")
	var back := .0
	var wrist_height := -INF
	var trailing_heel := -INF
	var low_hip := INF
	var high_hip := -INF
	var stride := .0
	const HZ := 144
	for frame in HZ * 2:
		actor.position.z += speed / HZ
		actor.position.y = altitude(Vector2(.0, actor.position.z))
		actor.pose(speed, "", 1. / HZ)
		if frame < HZ: continue
		var center := rig.get_bone_global_pose(pelvis).origin
		low_hip = minf(low_hip, center.y)
		high_hip = maxf(high_hip, center.y)
		var torso := rig.get_bone_global_pose(chest).origin - center
		lean += rad_to_deg(atan2(torso.z, torso.y)) / HZ
		var line := rig.get_bone_global_pose(limbs[1].UpLeg).origin - rig.get_bone_global_pose(limbs[0].UpLeg).origin
		roll = maxf(roll, absf(line.normalized().y))
		var curls := actor._courier.curls
		low = low.min(curls)
		high = high.max(curls)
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
			if foot.planted and planted[i]:
				var delta := shoe.origin - last[i].origin
				if speed > 3.:
					# The fitted sneaker already rolls while the shared contact
					# target stays level. Subtract the arc swept on the ground.
					var turn := shoe.basis.get_rotation_quaternion() * last[i].basis.get_rotation_quaternion().inverse()
					var depth := ground.dot(last[i].origin + shoe.origin) * .5
					var axis := Vector3(turn.x, turn.y, turn.z)
					var angle := 2. * atan2(axis.length(), absf(turn.w))
					var arc := axis.normalized().cross(ground) * signf(turn.w) * angle * depth
					drift = maxf(drift, (delta.slide(ground) - arc).length())
				elif is_zero_approx(foot.pitch):
					drift = maxf(drift, delta.length())
			last[i] = shoe
			planted[i] = foot.planted and (speed > 3. or is_zero_approx(foot.pitch))
			var hip := rig.get_bone_global_pose(limb.UpLeg).origin
			if pose.origin.z < hip.z - .16:
				trailing_heel = maxf(trailing_heel, pose.origin.y - hip.y)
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
			back = maxf(back, arm.z - wrist.z)
		air = maxf(air, bottom)
		lowest = minf(lowest, bottom)
	var label := "visible %.2f m/s slope %s " % [speed, slope]
	var running := speed > 3.
	if running:
		check(roll > .06 and roll < .21, label + "pelvis shifts between support legs")
		var movement := high - low
		check(movement[movement.min_axis_index()] > .55,
			label + "both curl groups bounce and swing")
	check(lean > 30. and lean < 42. if running else lean < 10., label + "forward lean %.1f degrees" % lean)
	check(back > (.10 if running else .065), label + "wrist follows through behind the shoulder %.3f" % back)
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
		# The cartoon run has a brief open silhouette at the top of each bound.
		# Measure both soles in world space and the heel and hips in rig space.
		if running:
			check(air > .09 and air < .135, label + "flight clearance %.5f m" % air)
			check(trailing_heel > -.20, label + "heel kicks up behind the shorts")
			check(high_hip - low_hip > .04 and high_hip - low_hip < .06,
				label + "hip excursion %.4f m" % (high_hip - low_hip))
		else:
			check(air < .002, label + "walking contact %.5f m" % air)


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
