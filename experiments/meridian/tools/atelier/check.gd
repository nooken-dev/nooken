extends SceneTree
## Isolated screen and walking checks. After import, run from experiments/meridian
## godot --headless --fixed-fps 60 --path game --script "$PWD/tools/atelier/check.gd"

const Station := preload("res://atelier/station.gd")

var failures := 0
var checks := 0
var traveller := CharacterBody3D.new()


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		push_error(message)
		failures += 1


func _run() -> void:
	_ground()
	var pixels := Image.create_empty(320, 200, false, Image.FORMAT_RGBA8)
	pixels.fill(Color.SKY_BLUE)
	var texture := ImageTexture.create_from_image(pixels)
	var stations: Array[Station] = []
	for i in 3:
		var site := Station.new()
		site.position = Vector3(i * 8, 0, 0)
		site.rotation.y = [-0.62, -0.48, 0.91][i]
		site.tint = [Color("197772"), Color("b74e36"), Color("db8a25")][i]
		site.set_screen(texture)
		root.add_child(site)
		stations.append(site)
		var glass := site.display.get_active_material(0) as StandardMaterial3D
		_expect(site.display.mesh.size.is_equal_approx(Vector2(1.4, 0.875)), "Glass dimensions")
		_expect(site.display.position.is_equal_approx(Vector3(0, 1.505, -0.14)), "Glass pivot")
		_expect(glass.albedo_texture == texture and glass.disable_fog, "Preloaded app texture")
	await physics_frame
	stations[0].set_screen(null)
	for site in stations:
		var expected: Texture2D = Station.CHART if site == stations[0] else texture
		_expect(site.display.get_active_material(0).albedo_texture == expected, "Independent displays")
		_screen_rays(site)
		for x in [-1.5, 0.0, 1.5]:
			await _approach(site, x)
	print("Station checks passed ", checks - failures, "/", checks)
	quit(1 if failures else 0)


func _ground() -> void:
	var plane := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	plane.add_child(floor_shape)
	root.add_child(plane)

	var capsule := CapsuleShape3D.new()
	capsule.height = 1.74
	capsule.radius = 0.255
	var hit := CollisionShape3D.new()
	hit.shape = capsule
	hit.position.y = capsule.height * 0.5
	traveller.add_child(hit)
	traveller.floor_snap_length = 0.48
	traveller.floor_constant_speed = true
	traveller.collision_layer = 2
	root.add_child(traveller)


func _screen_rays(site: Station) -> void:
	var space := site.get_world_3d().direct_space_state
	var eye := site.to_global(Vector3(0.31, 1.59, 2.0))
	for x in [-0.69, 0.0, 0.69]:
		for y in [-0.43, 0.0, 0.43]:
			var target := site.display.to_global(Vector3(x, y, 0))
			var ray := PhysicsRayQueryParameters3D.create(eye, target, 1)
			_expect(space.intersect_ray(ray).is_empty(), "View of glass blocked")
			ray.to -= site.display.global_basis.z * 0.1
			_expect(not space.intersect_ray(ray).is_empty(), "Missing shell behind glass")


func _approach(site: Station, offset: float) -> void:
	traveller.position = site.to_global(Vector3(offset, 0.025, 2))
	traveller.reset_physics_interpolation()
	for step in int(0.95 * Engine.physics_ticks_per_second):
		await physics_frame
		traveller.velocity = -site.global_basis.z * 3.55 - Vector3.UP * 0.32
		traveller.move_and_slide()
	var z := site.to_local(traveller.global_position).z
	_expect(absf(z - 0.744) < 0.03 if offset == 0.0 else z < -1.2, "Approach at %s" % offset)
