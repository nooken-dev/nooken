extends SceneTree

## Run headless against the imported Meridian game project. Checks the actual
## Godot skeleton so a GLB change cannot silently break the pose contract.
var _failure := ""


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var actor := preload("res://surveyor/surveyor.gd").new()
	root.add_child(actor)
	var skeleton := actor.find_child("*Skeleton*", true, false) as Skeleton3D
	var meshes := actor.find_children("*", "MeshInstance3D", true, false)
	if skeleton == null or meshes.size() != 1 or meshes[0].mesh.get_surface_count() != 1:
		push_error("Expected a single skinned draw surface")
		quit(1)
		return
	var left := skeleton.find_bone("BootL")
	var right := skeleton.find_bone("BootR")
	var knees := Vector2i(skeleton.find_bone("KneeL"), skeleton.find_bone("KneeR"))
	if mini(left, right) < 0 or mini(knees.x, knees.y) < 0:
		push_error("Missing foot or knee joints")
		quit(1)
		return
	const DT := 1.0 / 120.0
	var worst_clearance := 0.0
	var peak_bend := 0.0
	var steps := 0
	for speed: float in [0.0, 0.35, 1.25, 1.7, 2.5, 3.0, 3.5, 4.0, 5.0, 6.0, 7.0]:
		for frame in 120:
			actor.move_pose(speed, DT)
		var previous_z := Vector2.ZERO
		var previous_knee := [Quaternion.IDENTITY, Quaternion.IDENTITY]
		for frame in 240:
			actor.move_pose(speed, DT)
			for side in 2:
				# Catch the knee snapping into full extension just before contact.
				var knee := skeleton.get_bone_pose_rotation(knees[side])
				if frame > 0:
					var change := rad_to_deg(knee.angle_to(previous_knee[side]))
					peak_bend = maxf(change, peak_bend)
					if change > 11.0:
						_failure = "Knee rotation jumped at %.2f m/s" % speed
				previous_knee[side] = knee
				var index := left if side == 0 else right
				var boot := skeleton.get_bone_global_pose(index)
				# Toe and heel samples in local boot space, metres.
				var floor_y := minf((boot * Vector3(0, -0.089, -0.186)).y,
						(boot * Vector3(0, -0.089, 0.060)).y)
				if not boot.is_finite() or floor_y < -0.002:
					_failure = "Invalid boot transform or ground penetration"
				var phase := fposmod(actor._stride + 0.5 * side, 1.0)
				# The first fifth of a cycle must be planted even at 7 m/s.
				if frame > 0 and phase >= 0.03 and phase <= 0.20:
					worst_clearance = maxf(worst_clearance, floor_y)
					var slip := (boot.origin.z - previous_z[side]) / DT - speed
					if floor_y > 0.009 or absf(slip) > 0.035:
						_failure = "Planted foot slid or lifted at %.2f m/s" % speed
					steps += 1
				previous_z[side] = boot.origin.z
	for i in 430:
		actor.move_pose(float(i % 9), 0.001 + i % 10 * 0.01, i % 27 < 12)
		for bone in skeleton.get_bone_count():
			if not skeleton.get_bone_global_pose(bone).is_finite():
				_failure = "Invalid joint transform in airborne transition"
	if not _failure.is_empty() or steps == 0:
		push_error(_failure if steps != 0 else "No ground contacts sampled")
		quit(1)
		return
	print("Surveyor passed %d planted samples. Maximum clearance %.1f mm." %
			[steps, worst_clearance * 1000.0])
	print("Largest knee rotation per 120 Hz step %.2f degrees." % peak_bend)
	quit()
