extends Node3D
## A wind observatory. The model's origin is the center of the paving at grade.
## All decoration is batched into the fixed stonework or a moving part.

# Intersection of the machined ring planes, in Equator's local space.
const ECLIPTIC_AXIS := Vector3(0.738285, 0.174763, -0.651455)
const MODEL := preload("res://observatory/armillary.glb")
const PAINT := preload("res://observatory/pigment.gdshader")
const SILK := preload("res://observatory/silk.gdshader")

var _equator: MeshInstance3D
var _ecliptic: MeshInstance3D
var _satellites: MeshInstance3D
var _elapsed := 0.0


func _ready() -> void:
	var model := MODEL.instantiate()
	add_child(model)
	_equator = model.get_node("Equator")
	_ecliptic = model.get_node("Ecliptic")
	_satellites = model.get_node("Orbit")
	var stone := ShaderMaterial.new()
	stone.shader = PAINT
	for part: MeshInstance3D in [model.get_node("Belvedere"), _equator, _ecliptic, _satellites]:
		part.material_override = stone

	var banners := model.get_node("Streamers") as MeshInstance3D
	var cloth := ShaderMaterial.new()
	cloth.shader = SILK
	banners.material_override = cloth
	banners.extra_cull_margin = 0.7
	banners.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	_build_footing()


func _process(delta: float) -> void:
	# All rotations return to their original phases at the wrap, even during
	# a long desktop session. The three bearings have a common world pivot.
	_elapsed = fmod(_elapsed + delta, TAU * 100.0)
	_equator.rotation.y = _elapsed * 0.09
	_ecliptic.basis = _equator.basis * Basis(ECLIPTIC_AXIS, _elapsed * -0.13)
	_satellites.rotation = Vector3(0.0, _elapsed * 0.24, 0.28 * sin(_elapsed * 0.09))


func _build_footing() -> void:
	var body := StaticBody3D.new()
	body.name = "Footing"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	# A single shallow ramp covers the three concentric steps. A vertical
	# cylinder edge here would stop a walking CharacterBody3D at the first step.
	var rim := PackedVector3Array()
	for i in 48:
		var angle := float(i) * TAU / 48.0
		var d := Vector3(cos(angle), 0.0, sin(angle))
		rim.append(d * 6.16 - Vector3.UP * 0.025)
		rim.append(d * 5.13 + Vector3.UP * 0.455)
	var plinth := ConvexPolygonShape3D.new()
	plinth.points = rim
	_add_collision(body, plinth, Vector3.ZERO)

	# Each pier tapers from its plinth. Keep both passageways open.
	var points := PackedVector3Array()
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			points.append(Vector3(x * 0.795, 0.45, z * 0.795))
			points.append(Vector3(x * 0.795, 0.79, z * 0.795))
			points.append(Vector3(x * 0.62, 5.72, z * 0.62))
	var pier := ConvexPolygonShape3D.new()
	pier.points = points
	for x in [-2.39, 2.39]:
		for z in [-2.39, 2.39]:
			_add_collision(body, pier, Vector3(x, 0.0, z))
	var vault := _archway()
	for side in 4:
		_add_collision(body, vault, Vector3.ZERO, side * PI * 0.5)
	var deck := BoxShape3D.new()
	deck.size = Vector3(6.58, 0.97, 6.58)
	_add_collision(body, deck, Vector3.UP * 6.17)


# The shoulder camera can swing higher than a jumping character. Reuse a
# shallow shell of the actual opening for its rays instead of boxing it in.
func _archway() -> ConcavePolygonShape3D:
	var faces := PackedVector3Array()
	var depth := Vector3.BACK * 0.605
	var a := Vector3(1.78, 3.385, 2.39)
	for i in range(1, 16):
		var angle := i * PI / 15.0
		var radius := 1.68 if i == 7 or i == 8 else 1.78
		var b := Vector3(radius * cos(angle), 3.385 + radius * sin(angle), a.z)
		var left := Vector3(a.x, 5.72, a.z)
		var right := Vector3(b.x, 5.72, b.z)
		for d: Vector3 in [depth, -depth]:
			faces.append_array([a + d, b + d, left + d, left + d, b + d, right + d])
		faces.append_array([a + depth, a - depth, b + depth, b + depth, a - depth, b - depth])
		a = b
	var vault := ConcavePolygonShape3D.new()
	vault.backface_collision = true
	vault.set_faces(faces)
	return vault


func _add_collision(body: StaticBody3D, shape: Shape3D, offset: Vector3, yaw := 0.0) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = offset
	collider.rotation.y = yaw
	body.add_child(collider)
