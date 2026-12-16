extends Node3D

const Lamps := preload("res://field/lamplight.gd")
const Lighting := preload("res://field/light.gd")
const Terrain := preload("res://field/terrain.gd")
const Instrument := preload("res://observatory/observatory.gd")
const Surveyor := preload("res://surveyor/surveyor.gd")

var lights := Lighting.new()
var mix := preload("res://sound/mix.gd").new()
var hill := Terrain.new()
var bridge := preload("res://field/viaduct.gd").new()
var sites := preload("res://field/sites.gd").new()
var plants := preload("res://field/botany.gd").new()
var grass := preload("res://field/sward.gd").new()
var actor := Surveyor.new()
var body := CharacterBody3D.new()
var camera := Camera3D.new()
var yaw := 0.0
var pitch := -0.132
var distance := 6.08
var enabled := true
var keys := {}
var orbiting := false
var zoom := distance
var _home := Vector3.ZERO
var _aim := 0.0
var lamps: Lamps


func set_evening(on: bool) -> void:
	lights.set_evening(on)
	if on and not lamps:
		lamps = Lamps.new()
		lamps.arrange(self)
		add_child(lamps)
	if lamps:
		lamps.visible = on


func _ready() -> void:
	name = "MeridianRange"
	var start := Time.get_ticks_usec()
	add_child(lights)
	hill.ground(self, lights.earth, lights.sea)
	grass.build(hill)
	lights.sea.set_shader_parameter("bottom",grass.paint.get_shader_parameter("contour"))
	add_child(grass)
	var observatory := Instrument.new()
	observatory.position = hill.point(hill.TOWER.x, hill.TOWER.y)
	add_child(observatory)
	preload("res://field/banks.gd").new().build(self,hill,lights.rock)
	plants.build(self,hill)
	bridge.build(self,lights.rock)
	preload("res://field/swifts.gd").new().build(self)
	add_child(sites)
	sites.build(hill)
	_spawn()
	add_child(mix)
	print("Landscape ready in %.1f ms" % ((Time.get_ticks_usec() - start)/1000.0))


func _spawn() -> void:
	var hit := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.255
	shape.height = 1.74
	hit.shape = shape
	hit.position.y = shape.height * 0.5
	body.name = "Traveller"
	body.add_child(hit)
	body.add_child(actor)
	body.floor_max_angle = 0.95
	body.floor_snap_length = 0.48
	body.floor_constant_speed = true
	_home = hill.point(0.0, 9.0, 0.055)
	body.position = _home
	body.collision_layer = 2
	add_child(body)
	camera.name = "Shoulder"
	camera.near = 0.075
	camera.far = 550.0
	camera.fov = 56.0
	add_child(camera)
	camera.current = true
	_rig(0.0)
	reset_physics_interpolation()


func _rig(dt: float) -> void:
	distance = lerpf(distance,zoom,1.0-exp(-dt*16.0))
	var basis_y := Basis(Vector3.UP,yaw)
	var face := basis_y * Basis(Vector3.RIGHT,pitch)
	var eye := body.global_position + Vector3.UP * 1.90
	var offset := face.z * distance + face.x * (0.16*distance)
	var target := eye + offset
	# Block only the character camera. Native app surfaces still receive
	# their own rays, independent of the third-person collision layer.
	var cast := PhysicsRayQueryParameters3D.create(eye, target, 1)
	var result := get_world_3d().direct_space_state.intersect_ray(cast)
	if result.has("position"):
		var obstruction: Vector3 = result.position
		target = obstruction - 0.14 * offset.normalized()
	camera.global_transform = Transform3D(face, target)
	actor.visible = eye.distance_to(target) > 0.72


func reset_controls() -> void:
	keys.clear()
	if orbiting:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		orbiting = false


func relocate(place: Vector3, angle: float = 0.0) -> void:
	reset_controls()
	body.velocity = Vector3.ZERO
	body.global_position = place + Vector3.UP * 0.12
	_aim = angle
	actor.rotation.y = _aim
	yaw = _aim
	pitch = -0.132
	zoom = 6.08
	distance = zoom
	_rig(0.0)
	reset_physics_interpolation()


func control(event: InputEvent) -> void:
	if event is InputEventKey:
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if event.pressed and not event.echo:
			keys[code] = true
			if code == KEY_SPACE and body.is_on_floor():
				body.velocity.y = 6.1
			if code == KEY_HOME:
				relocate(_home)
		elif not event.pressed:
			keys.erase(code)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			orbiting = event.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if orbiting else Input.MOUSE_MODE_VISIBLE
		elif event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				zoom = maxf(1.15, zoom-0.50)
			if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				zoom = minf(10.0, zoom+0.50)
	elif event is InputEventMouseMotion and orbiting:
		yaw -= event.relative.x * 0.0033
		pitch = clampf(pitch - event.relative.y * 0.0031, -1.12, 0.45)


func _physics_process(dt: float) -> void:
	var move := Vector3.ZERO
	if enabled:
		var side := float(keys.has(KEY_D))-float(keys.has(KEY_A))
		var along := float(keys.has(KEY_S))-float(keys.has(KEY_W))
		move = Basis(Vector3.UP,yaw) * Vector3(side,0,along).normalized()
		yaw += (float(keys.has(KEY_LEFT))-float(keys.has(KEY_RIGHT)))*dt*1.8
	var speed := 6.8 if keys.has(KEY_SHIFT) else 3.55
	body.velocity.x = move_toward(body.velocity.x,move.x*speed,26.0*dt)
	body.velocity.z = move_toward(body.velocity.z,move.z*speed,26.0*dt)
	if not body.is_on_floor():
		body.velocity.y -= 18.0*dt
	if move.length_squared() > 0.0:
		_aim = atan2(-move.x, -move.z)
	actor.rotation.y = lerp_angle(actor.rotation.y,_aim,1.0-exp(-14.0*dt))
	var next := body.global_position + Vector3(body.velocity.x,0,body.velocity.z)*dt
	if maxf(absf(next.x),absf(next.z+10.0)) > 63.0 or (hill.level(next.x,next.z)<hill.LAKE+0.12 and not bridge.above(next)):
		body.velocity.x = 0.0
		body.velocity.z = 0.0
	body.move_and_slide()
	if body.global_position.y < hill.LAKE-1.0:
		relocate(_home)
	var walked := Vector2(body.get_real_velocity().x,body.get_real_velocity().z).length()
	actor.move_pose(walked,dt,body.is_on_floor())
	var stone := bridge.above(body.position) or Vector2(body.position.x,body.position.z).distance_to(hill.TOWER)<6.25
	mix.step(actor._stride,walked,body.is_on_floor(),stone)
	_rig(dt)
