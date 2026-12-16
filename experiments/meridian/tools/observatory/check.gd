extends SceneTree
## Run after importing the game. From experiments/meridian, use
## godot --headless --fixed-fps 60 --path game --script "$PWD/tools/observatory/check.gd"

var site := preload("res://observatory/observatory.gd").new()
var traveller := CharacterBody3D.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(site)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	root.add_child(floor_body)

	# Match the traveller and the shoulder camera's mask in field/field.gd.
	var capsule := CapsuleShape3D.new()
	capsule.height = 1.74
	capsule.radius = 0.255
	var hit := CollisionShape3D.new()
	hit.shape = capsule
	hit.position.y = capsule.height * 0.5
	traveller.add_child(hit)
	traveller.floor_snap_length = 0.48
	traveller.floor_max_angle = 0.95
	traveller.floor_constant_speed = true
	traveller.collision_layer = 2
	root.add_child(traveller)
	await physics_frame
	for index in 4:
		var axis := Vector3.BACK.rotated(Vector3.UP, index * PI / 2.0)
		_check_vault(axis)
		await _walk(axis, 0.0, 3.55, false)
		await _walk(axis, 2.39, 6.8, true)
		await _walk(axis, -2.39, 6.8, true)
	for offset in [1.15, -1.15]:
		await _walk(Vector3.BACK, offset, 6.8, false)
	print("Observatory check ran 112 camera rays and 14 walking paths. Failures: ", failures)
	quit(1 if failures else 0)


func _expect(condition: bool, details: String) -> void:
	if not condition:
		failures += 1
		push_error(details)


func _ray(start: Vector3, end: Vector3) -> bool:
	var space := site.get_world_3d().direct_space_state
	return not space.intersect_ray(PhysicsRayQueryParameters3D.create(start, end, 1)).is_empty()


func _check_vault(axis: Vector3) -> void:
	for lateral in [-1.45, -0.96, -0.35, 0.0, 0.35, 0.96, 1.45]:
		var base: Vector3 = axis.cross(Vector3.UP) * lateral
		var crown := base + Vector3.UP * (3.385 + sqrt(1.78 * 1.78 - lateral * lateral))
		var wall := crown + Vector3.UP * 0.15
		var under := crown - Vector3.UP * 0.16
		var point := base + axis * 2.39
		_expect(_ray(wall, wall + axis * 4.0), "Gap inside vault at %s" % point)
		_expect(_ray(wall + axis * 4.0, wall), "Gap outside vault at %s" % point)
		_expect(_ray(point + Vector3.UP * 2.0, point + Vector3.UP * 5.605), "Missing arch at %s" % point)
		_expect(not _ray(under, under + axis * 4.0), "Blocked opening at %s" % point)


func _walk(axis: Vector3, offset: float, speed: float, blocked: bool) -> void:
	traveller.position = axis * 7.8 + axis.cross(Vector3.UP) * offset + Vector3.UP * 0.003
	traveller.velocity = Vector3.ZERO
	traveller.reset_physics_interpolation()
	var peak := 0.0
	var airborne := 0
	var hz := Engine.physics_ticks_per_second
	for frame in int(hz * 16.3 / speed):
		await physics_frame
		var y := traveller.velocity.y
		if not traveller.is_on_floor():
			y -= 18.0 / hz
		traveller.velocity = -axis * speed + Vector3.UP * y
		traveller.move_and_slide()
		peak = maxf(peak, traveller.position.y)
		airborne += int(not traveller.is_on_floor())
	var stop := traveller.position.dot(axis)
	var arrived := stop > 3.36 and stop < 3.61 if blocked else stop < -7.3
	_expect(arrived and airborne <= 2 and absf(peak - 0.455) < 0.025,
		"Path %s offset %.2f stopped %.3f, high %.3f, airborne %d" % [axis, offset, stop, peak, airborne])
