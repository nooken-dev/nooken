extends SceneTree
## Bake the same player that runs in the world. The game still solves the legs
## against live terrain and reaches for the actual equipped items each frame.
const Actor = preload("res://world/people/actor.gd")
const Clips = preload("res://world/people/character_clips.gd")
const Daily = preload("res://world/people/gestures.gd")
const RATE := 30.
const DT := 1. / RATE

var actor: Actor
var bones := PackedInt32Array()


func _initialize() -> void:
	record.call_deferred()


func record() -> void:
	var output := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	var library := {}
	for key in Clips.ALLOWED:
		# The travel take is retargeted directly from the portal action.
		if key == &"travel": continue
		actor = Actor.new()
		root.add_child(actor)
		actor.setup("player")
		actor._rng.seed = 912
		actor._age = .0
		actor._blink = 2.7
		actor._courier.idle.enabled = key == &"idle"
		var skeleton := actor._courier.skeleton
		var names := PackedStringArray()
		bones.clear()
		for i in skeleton.get_bone_count():
			if String(skeleton.get_bone_name(i)).begins_with(Actor.Courier.SourceRig.PREFIX):
				bones.append(i)
				names.append(skeleton.get_bone_name(i))
		var clip := take(String(key))
		clip.bones = names
		library[key] = clip
		actor.free()
	output.store_string(JSON.stringify(library))
	output.close()
	print("Recorded ", library.size(), " player takes plus the travel action")
	quit()


func take(key: String) -> Dictionary:
	var act := key.trim_suffix("_sit")
	var seated := key.ends_with("_sit") or key in ["sit", "work", "stand_up"]
	var pace := 5.45 if key.ends_with("run") else (2.94 if key.ends_with("walk") else .0)
	var shot := StringName(key) in Clips.SHOTS
	var transition := key in ["stand_up", "sit_down"]
	if key.begins_with("carry"): act = "carry"
	elif pace > .0 or shot or key == "idle": act = ""
	var seconds := 2.4
	if key == "idle": seconds = Actor.Courier.Idle.PERIOD
	# Close the typing loop during the two reading beats (3.0 and 6.2 s).
	# Closing mid-tap adds the phase error to every finger down the clip.
	if key == "work": seconds = 3.2
	if shot: seconds = Daily.LENGTH.get(key, Actor._LENGTH.get(key, .8))
	# Start the idle in the quiet lead-in before the eyes move.
	for step in (30 if key == "idle" else 90):
		actor.position.z += pace * DT
		actor.pose(pace, act, DT, seated)
	if pace > .0:
		seconds = 1. / actor._gait.cadence
		# Enter on the same support foot for the loaded and unloaded cycles.
		var step := seconds / 120.
		for i in 125:
			var phase := actor._gait._cycle
			actor.position.z += pace * step
			actor.pose(pace, act, step)
			if actor._gait._cycle < phase: break
	if shot and not transition: actor.gesture(key)
	var count := maxi(16, roundi(seconds * RATE))
	var frames := [snapshot()]
	var dt := seconds / count
	for frame in range(1, count + 1):
		actor.position.z += pace * dt
		var weight := -1.
		if transition:
			var u := float(frame) / count
			seated = key == "sit_down"
			weight = smoothstep(.0, 1., u if seated else 1. - u)
		actor.pose(pace, act, dt, seated, weight)
		frames.append(snapshot())
	return {"seconds": seconds, "loop": not shot, "frames": frames, "stride": pace > .0}


func sample_transform(frame: Transform3D) -> Array:
	var q := frame.basis.orthonormalized().get_rotation_quaternion()
	return [frame.origin.x, frame.origin.y, frame.origin.z, q.x, q.y, q.z, q.w]


func snapshot() -> Dictionary:
	var player := actor._courier
	var rig := player.skeleton
	var joints := []
	for bone in bones:
		joints.append(sample_transform(rig.get_bone_pose(bone)))
	var weights := {}
	for part in [player.face, player.suit, player.limbs]:
		var row := PackedFloat32Array()
		for i in part.get_blend_shape_count():
			row.append(part.get_blend_shape_value(i))
		weights[part.name] = row
	var inverse := rig.global_transform.affine_inverse()
	var slots := {
		"CarrySocket": sample_transform(inverse * actor.hand_socket.global_transform),
		"PhoneSocket": sample_transform(inverse * actor.phone_socket.global_transform),
		"LeftWristSocket": sample_transform(player.watch_mount.transform),
		"RightWristSocket": sample_transform(rig.get_bone_global_pose(rig.find_bone("Red_Forearm_L"))),
		"HeadSocket": sample_transform(inverse * actor._part.Head.global_transform),
		"BodySocket": sample_transform(inverse * actor._part.Body.global_transform),
	}
	return {"pose": joints, "weights": weights, "sockets": slots}
