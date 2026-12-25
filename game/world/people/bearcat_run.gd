extends RefCounted
## Blender supplies the rotary gallop, including the two flights and the
## change in spine length. Fit each weight-bearing paw to the moving stage.
const CLIP: Animation = preload("res://world/people/courier_run.tres")
const LIMBS := [
	[&"ArmL", &"ForearmL", &"HandL"], [&"ArmR", &"ForearmR", &"HandR"],
	[&"ThighL", &"CalfL", &"FootL"], [&"ThighR", &"CalfR", &"FootR"]]

class Paw:
	var profile: PackedVector2Array
	var contact := false
	var mark: Vector3
	var pitch := .0

var weight := .0
var time := .0
var paws: Array[Paw] = []
var chest: Transform3D
var neck: Transform3D
var belly: Transform3D
var _tracks := {}
var _strikes: PackedFloat32Array = CLIP.get_meta(&"contacts")
var _stance: float = CLIP.get_meta(&"stance")
var _stride: float = CLIP.get_meta(&"stride")
var _ramp := .0
var _ground := Basis.IDENTITY
var _previous := Vector3.ZERO
var _lock := false


func _init() -> void:
	for i in CLIP.get_track_count():
		if CLIP.track_get_type(i) == Animation.TYPE_ROTATION_3D: continue
		_tracks[StringName(str(CLIP.track_get_path(i)))] = i
	for i in LIMBS.size():
		var paw := Paw.new()
		if i < 2: paw.profile = CLIP.get_meta(LIMBS[i][2])
		paws.append(paw)


func advance(actor, running: bool, dt: float) -> void:
	var gait = actor._gait
	time = CLIP.length * gait._cycle
	if actor.playable_scene:
		_ramp = .0
	var target: bool = running and not actor.playable_scene and gait.speed > .57
	_ramp = move_toward(_ramp, float(target), dt * (4.8 if target else 5.7))
	weight = smoothstep(.0, 1., _ramp)
	if weight == .0:
		for paw in paws: paw.contact = false


func expression(key: StringName) -> float:
	return CLIP.blend_shape_track_interpolate(_tracks[key], time)


func _sample(key: StringName) -> Transform3D:
	var i: int = _tracks[key]
	return Transform3D(_ground * Basis(CLIP.rotation_track_interpolate(i + 1, time)),
		_ground * CLIP.position_track_interpolate(i, time))


func _height(actor, local: Vector3) -> float:
	if not actor.floor_height.is_valid(): return .0
	var world: Vector3 = actor._frame * local
	var height: float = actor.floor_height.call(Vector2(world.x, world.z))
	return clampf((height - actor._frame.origin.y) / actor._frame.basis.y.length(), -.29, .29)


func _slope(actor) -> Basis:
	if not actor.floor_height.is_valid(): return Basis.IDENTITY
	var across := _height(actor, Vector3.LEFT * .19) - _height(actor, Vector3.RIGHT * .19)
	var along := _height(actor, Vector3.FORWARD * .32) - _height(actor, Vector3.BACK * .32)
	var n := Vector3(across / .38, 1., along / .64)
	return Basis(Quaternion(Vector3.UP, n.normalized())) if n.length_squared() < 2.21 else Basis.IDENTITY


func _place(actor, i: int, tip: Transform3D) -> Transform3D:
	var paw := paws[i]
	var phase := fposmod(actor._gait._cycle - _strikes[i], 1.)
	var contact := phase < _stance
	var pitch := _ground.transposed() * tip.basis
	# The hands turn inward by a quarter turn to present the pads.
	var axis := -pitch.y if i < 2 else pitch.z
	paw.pitch = atan2(-axis.y, axis.z)
	var edge := Vector2(cos(paw.pitch), sin(paw.pitch))
	var clearance := .0
	for v in paw.profile: clearance = maxf(clearance, v.dot(edge))
	var lift := maxf(.0, tip.origin.dot(_ground.y) - clearance)
	var frame: Transform3D = actor._frame
	# Match the artist's nominal stride to actual travel. Start easing into
	# the next footprint during late flight and release after toe-off.
	var u := wrapf(phase, -.36, .64)
	var hold := smoothstep(-.16, .0, u) * (1. - smoothstep(_stance, _stance + .16, u))
	var stride: float = actor._gait.stride
	tip.origin += _ground.z * ((stride - _stride) * (.5 * _stance - u) * hold)
	if contact and paw.contact and _lock:
		var error := frame.affine_inverse() * paw.mark - tip.origin
		error.y = .0
		tip.origin += error.limit_length(.092) * (1. - smoothstep(.12, .34, error.length()))
	elif contact:
		paw.mark = frame * tip.origin
	if weight >= .5 and contact and not paw.contact and i in [1, 2]:
		actor.footfall = true
	paw.contact = contact
	var surface := _height(actor, tip.origin)
	tip.origin.y = surface + (clearance + (.0 if contact else lift)) / _ground.y.y
	return tip


func _aim(joint: Transform3D, from: Vector3, to: Vector3) -> Transform3D:
	joint.basis = Basis(Quaternion(from.normalized(), to.normalized())) * joint.basis
	return joint


func _leg(actor, i: int, upright: Transform3D, hips: Transform3D) -> void:
	var keys: Array = LIMBS[i]
	var upper: Node3D = actor._part[keys[0]]
	var lower: Node3D = actor._part[keys[1]]
	var end: Node3D = actor._part[keys[2]]
	var a := _sample(keys[0])
	var b := _sample(keys[1])
	var c := _sample(keys[2])
	if i >= 2: paws[i].profile = actor._gait.feet[i - 2].profile
	var placed := _place(actor, i, c)
	# Distribute the correction over both links, retaining the authored
	# elbow plane and roll through a full reach or a very tight fold.
	var shift := placed.origin - c.origin
	var hinge := b.origin + shift * .52
	a = _aim(a, b.origin - a.origin, hinge - a.origin)
	b = _aim(b, c.origin - b.origin, placed.origin - hinge)
	b.origin = hinge
	var parent := upright if i < 2 else Transform3D.IDENTITY
	if weight < 1.:
		var arm := parent * upper.transform
		var elbow := arm * lower.transform
		a = arm.interpolate_with(a, weight)
		b = elbow.interpolate_with(b, weight)
		placed = (elbow * end.transform).interpolate_with(placed, weight)
	upper.transform = hips.affine_inverse() * a if i < 2 else a
	lower.transform = a.affine_inverse() * b
	end.transform = b.affine_inverse() * placed


func pose(actor) -> void:
	if weight <= .0: return
	_ground = _slope(actor)
	var origin: Vector3 = actor._frame.origin
	var distance := origin.distance_to(_previous)
	_lock = distance > .00001 and distance < .5
	_previous = origin
	var upright: Transform3D = actor._part.Body.transform
	var look: Transform3D = upright * actor._part.Head.transform
	var hips := upright.interpolate_with(_sample(&"Body"), weight)
	var head := _sample(&"Head")
	head.basis *= Basis.from_euler(Vector3(actor._glance.y * .38, actor._glance.x * .57, -.088 * actor._gait.turn))
	head = look.interpolate_with(head, weight)
	# Bring the head forward on a shallow arc as the forepaws come down.
	head.origin.z += .097 * sin(PI * weight)
	actor._part.Body.transform = hips
	actor._part.Head.transform = hips.affine_inverse() * head
	chest = _sample(&"Chest")
	neck = _sample(&"Neck")
	belly = _sample(&"Belly")
	if weight >= .5: actor.footfall = false
	for i in LIMBS.size():
		_leg(actor, i, upright, hips)
