extends Node3D

## A single skinned mesh. Its owner supplies speed in metres per second and
## advances the pose explicitly, so pausing the world also pauses cloth and idle.
const FIELDWORKER := preload("res://surveyor/fieldworker.glb")
const PIGMENT := preload("res://surveyor/pigment.gdshader")

var _skeleton: Skeleton3D
var _index: Dictionary[StringName, int] = {}
var _time := 0.0
var _stride := 0.0
var _speed := 0.0
var _air := 0.0
var _sails := PackedInt32Array()


func _ready() -> void:
	var actor := FIELDWORKER.instantiate()
	add_child(actor)
	_skeleton = actor.find_child("*Skeleton*", true, false) as Skeleton3D
	for i in _skeleton.get_bone_count():
		_index[_skeleton.get_bone_name(i)] = i
	for i in 6:
		_sails.append(_index["Sail%d" % i])
	var fabric := ShaderMaterial.new()
	fabric.shader = PIGMENT
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = fabric
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		mesh.extra_cull_margin = 0.65
	move_pose(0.0, 0.0)


func _rotate(bone: StringName, x: float, y := 0.0, z := 0.0) -> void:
	_skeleton.set_bone_pose_rotation(_index[bone], Quaternion.from_euler(Vector3(x, y, z)))


func move_pose(speed: float, dt: float, grounded: bool = true) -> void:
	if not _skeleton:
		return
	dt = clampf(dt, 0.0, 0.10)
	_time += dt
	_speed = lerpf(_speed, clampf(absf(speed), 0.0, 7.0), 1.0 - exp(-15.0 * dt))
	_air = lerpf(_air, 0.0 if grounded else 1.0, 1.0 - exp(-18.0 * dt))
	var walk := smoothstep(0.02, 0.70, _speed)
	var run := smoothstep(1.68, 5.8, _speed)
	var cadence := 0.64 + (0.24 - 0.007 * _speed) * _speed
	_stride = fposmod(_stride + dt * cadence * (1.0 - 0.90 * _air), 1.0)
	var angle := _stride * TAU
	# Bound step length by the leg span. The aerial phase lengthens when
	# transitioning from a walk to a run instead of stretching the knee.
	var max_span := (0.79 + 0.06 * run) * cadence / maxf(_speed, 0.01)
	var contact := minf(lerpf(0.58, 0.26, run), max_span)
	var reach := 0.5 * contact * _speed / cadence
	var weight := sin(angle + 0.12)
	var counter := cos(angle - 0.16) * walk
	var bob := -cos(2.0 * angle + 0.80 * run)
	var breath := sin(_time * 2.12 + sin(_time * 0.38) * 0.42)
	var idle := 1.0 - walk
	var sway := idle * (0.018 + 0.006 * sin(0.81 * _time))
	sway -= walk * weight * lerpf(0.028, 0.012, run)
	var lift := idle * (-0.008 + 0.0024 * breath)
	lift += walk * (lerpf(-0.062, -0.14, run) + bob * lerpf(0.043, 0.052, run))
	lift = lerpf(lift, -0.045, _air)
	var hip_yaw := counter * lerpf(-0.094, -0.134, run)
	_skeleton.set_bone_pose_position(_index[&"Pelvis"], Vector3(sway, 0.925 + lift, 0.0))
	_rotate(&"Pelvis", 0.0, hip_yaw)
	var lean := 0.052 * walk + 0.205 * run + 0.085 * _air
	_rotate(&"Spine", -lean * 0.61 - 0.018, -hip_yaw * 0.84, sway * 1.1)
	_rotate(&"Ribcage", -lean * 0.39 + 0.014 * breath, -hip_yaw * 1.05, sway * 0.45)
	_rotate(&"Neck", lean * 0.63 + 0.015 * bob * walk, hip_yaw * 0.65, -sway)
	var glance := sin(_time * 0.71) * smoothstep(0.03, 0.79, sin(1.37 * _time))
	_rotate(&"Head", 0.012 * breath - idle * 0.024, idle * glance * 0.24, -sway * 0.5)
	var blink := absf(fposmod(_time + 0.31 * sin(_time * 1.23), 4.14) - 2.56)
	var eyelid := 0.065 + 0.935 * smoothstep(0.006, 0.079, blink)
	_skeleton.set_bone_pose_scale(_index[&"Blink"], Vector3(1.0, eyelid, 1.0))

	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var phase := fposmod(_stride + 0.5 * i, 1.0)
		_leg(side, phase, reach, contact, run, lift, hip_yaw, sway)
		var swing := counter * side
		var ripple := sin(_time * 1.43 + side * 0.88) * 0.024
		var shoulder := -0.091 - 0.013 * run + lerpf(0.34, 0.78, run) * swing
		var elbow := 0.116 + 0.17 * walk + 0.58 * run + (0.14 + 0.15 * run) * swing
		_rotate(&"ArmL" if i == 0 else &"ArmR", shoulder + ripple,
				side * (0.01 + 0.215 * run), side * (0.063 + ripple + 0.39 * _air))
		_rotate(&"ElbowL" if i == 0 else &"ElbowR", elbow - ripple * 0.54, side * 0.063)
		_rotate(&"GloveL" if i == 0 else &"GloveR", 0.021 + swing * 0.079, side * 0.014)
		var curl := -side * (0.13 + 0.56 * run + 0.16 * walk)
		_rotate(&"KnucklesL" if i == 0 else &"KnucklesR", 0.0, 0.0, curl)
		_rotate(&"TipsL" if i == 0 else &"TipsR", 0.0, 0.0, curl * 0.81)

	_wind(walk, run, angle, bob, breath)


## Project the moving foot onto a two-link chain with a heel strike, planted
## phase, toe-off and an arcing return. Rest axes follow the bent trouser legs.
func _leg(side: float, phase: float, reach: float, contact: float, run: float,
		lift: float, hip_yaw: float, sway: float) -> void:
	var planted := minf(1.0, phase / contact)
	var swing := maxf(0.0, (phase - contact) / (1.0 - contact))
	var drive := smoothstep(0.0, 0.65, _speed)
	# Match the linear plant velocity at both ends of the return arc.
	var travel := reach * (1.0 - 2.0 * planted + 2.0 * smoothstep(0.0, 1.0, swing))
	var tangent := swing * (1.0 - swing) * (1.0 - 2.0 * swing)
	var arc := sin(PI * swing)
	travel -= 2.0 * reach * (1.0 - contact) / contact * tangent * (1.0 - 0.4 * arc)
	var toes := lerpf(0.46, 0.94, run)
	var pitch := 0.135 * (1.0 - smoothstep(0.0, 0.24, planted))
	pitch -= toes * smoothstep(0.57, 1.0 + 0.25 * run, phase / contact)
	pitch += (toes + 0.135) * smoothstep(0.12, 0.84, swing)
	pitch *= drive
	var roll := maxf(0.0, sin(pitch) * (0.06 if pitch > 0.0 else -0.19)
			+ 0.089 * (cos(pitch) - 1.0))
	# Round the two ends of the lift, keeping the vertical velocity zero
	# where the shoe touches down and leaves the ground.
	var end_weight := minf(1.0, arc / 0.52)
	var height := roll + arc * (lerpf(0.114, 0.30, run) * drive +
			0.08 * run * cos(PI * swing)) * end_weight * (2.0 - end_weight)
	var forward := travel - side * 0.093 * sin(hip_yaw) - 0.001
	forward += side * (1.0 - drive) * 0.044
	forward = lerpf(forward, -0.09 + 0.17 * side, _air)
	height = lerpf(height, 0.22 + side * 0.074, _air)
	pitch = lerpf(pitch, -0.51 + side * 0.13, _air)
	var down := 0.804 + lift - height
	const L1 := 0.40112
	const L2 := 0.40519
	# Ease into extension. A hard reach limit creates a visible knee snap at
	# the forward extreme of a sprint, where the cosine derivative diverges.
	const REACH := L1 + L2 - 0.004
	var blend := lerpf(0.014, 0.05, run)
	var span := clampf(sqrt(forward * forward + down * down), 0.31, REACH + blend)
	var stretch := maxf(0.0, span - (REACH - blend))
	span -= stretch * stretch / (4.0 * blend)
	var hip := atan2(forward, down) + acos((span * span + L1 * L1 - L2 * L2) /
			(2.0 * span * L1)) - 0.07486
	var knee := 0.15144 - acos((span * span - L1 * L1 - L2 * L2) / (2.0 * L1 * L2))
	var shift := -sway * 1.22 - side * drive * 0.039
	_rotate(&"ThighL" if side < 0.0 else &"ThighR", hip, -hip_yaw, shift)
	_rotate(&"KneeL" if side < 0.0 else &"KneeR", knee)
	_rotate(&"BootL" if side < 0.0 else &"BootR", pitch - hip - knee, 0.0, -shift)


func _wind(walk: float, run: float, angle: float, bob: float, breath: float) -> void:
	var gust := 0.57 * sin(_time * 2.8) + 0.43 * sin(_time * 1.73)
	var turn := 0.095 * sin(angle + 0.35) * walk
	_rotate(&"Tie", -0.13 - run * 0.31 + walk * bob * 0.16, gust * 0.23, turn - 0.07 * gust)
	_rotate(&"Belt", -0.04 - 0.10 * run + 0.087 * bob * walk, turn * 0.53, turn * 0.31)
	_rotate(&"Flap", -0.092 - run * 0.24 + walk * bob * 0.055, turn * 0.27, 0.013 * gust)
	_rotate(&"Hem", -0.057 + 0.083 * gust - run * 0.25, turn * 0.58, 0.022 * breath)
	_rotate(&"Knot", -0.09 * run, 0.13 * gust + run * 0.34, 0.023 * breath)
	for i in 6:
		var phase := _time * 4.25 - i * 1.13
		var wave := Vector3(0.14 * sin(phase) - 0.020 * run,
				0.076 * sin(phase * 0.84), 0.11 * sin(phase + 1.57))
		_skeleton.set_bone_pose_rotation(_sails[i], Quaternion.from_euler(wave))
