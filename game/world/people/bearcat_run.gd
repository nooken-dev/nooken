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

	func support(angle: float) -> float:
		var edge := Vector2(cos(angle), sin(angle))
		var clearance := .0
		for v in profile:
			clearance = maxf(clearance, v.dot(edge))
		return clearance

	# As a paw rolls, its ankle travels along the ground by the length
	# of the arc. Integrate the support radius over the changing pitch.
	func roll(clearance: float) -> float:
		return pitch * (support(.0) + 4. * support(.5 * pitch) + clearance) / 6.

var weight := .0
var time := .0
var paws: Array[Paw] = []
var upright: Transform3D
var _rise: Transform3D
var _dive: Transform3D
var look: Transform3D
var chest: Transform3D
var neck: Transform3D
var ruff: Transform3D
var bib: Transform3D
var belly: Transform3D
var fringe: Transform3D
var _tracks := {}
var _strikes: PackedFloat32Array = CLIP.get_meta(&"contacts")
var _stance: float = CLIP.get_meta(&"stance")
var _stride: float = CLIP.get_meta(&"stride")
var _ramp := .0
var _handoff := .0
var scoop := .0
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
		_handoff = .0
	var target: bool = running and not actor.playable_scene and gait.speed > .57
	# Collect the parcel before freeing the front paws. Reverse the
	# handoff on braking, even if the player changes direction mid-arc.
	var carrying: bool = actor._carry > .01 and not actor.playable_scene
	if target and carrying:
		_handoff = move_toward(_handoff, 1., 3.08 * dt)
		target = _handoff == 1.
	elif not carrying or _ramp <= .0:
		_handoff = move_toward(_handoff, .0, 3.26 * dt)
	scoop = smoothstep(.0, 1., _handoff)
	var pace := (3.48 if target else 4.05) if carrying else (4.8 if target else 5.7)
	_ramp = move_toward(_ramp, float(target), dt * pace)
	weight = smoothstep(.0, 1., _ramp)
	if weight == .0:
		for paw in paws: paw.contact = false


func sample_shape(key: StringName) -> float:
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


# A stair lip can reach a toe before the ankle crosses the riser. Most
# steps are on a single plane, where the support radius alone is exact.
func _support_height(actor, paw: Paw, at: Vector3, clearance: float) -> float:
	var floor_y := _height(actor, at)
	var height := floor_y + clearance / _ground.y.y
	if not actor.floor_height.is_valid(): return height
	var ahead := _ground.z * .25
	var front := _height(actor, at + ahead) - ahead.y
	var back := _height(actor, at - ahead) + ahead.y
	if maxf(absf(front - floor_y), absf(back - floor_y)) < .001: return height
	var edge := Vector2(cos(paw.pitch), sin(paw.pitch))
	var along := Vector2(-edge.y, edge.x)
	height = -INF
	var last := Vector3.ZERO
	var previous := .0
	for v in paw.profile:
		var offset := _ground.z * v.dot(along) - _ground.y * v.dot(edge)
		var floor_at_pad := _height(actor, at + offset)
		height = maxf(height, floor_at_pad - offset.y)
		# Find the lip if one segment of the sole straddles a step.
		if last != Vector3.ZERO and absf(floor_at_pad - previous) > .018:
			var upper := offset if floor_at_pad > previous else last
			var lower := last if floor_at_pad > previous else offset
			var threshold := (floor_at_pad + previous) * .5
			for i in 6:
				var middle := (lower + upper) * .5
				var probe := _height(actor, at + middle)
				height = maxf(height, probe - middle.y)
				if probe >= threshold: upper = middle
				else: lower = middle
		previous = floor_at_pad
		last = offset
	return height


func _place(actor, i: int, tip: Transform3D) -> Transform3D:
	var paw := paws[i]
	var phase := fposmod(actor._gait._cycle - _strikes[i], 1.)
	var contact := phase < _stance
	var pitch := _ground.transposed() * tip.basis
	# The hands turn inward by a quarter turn to present the pads.
	var axis := -pitch.y if i < 2 else pitch.z
	paw.pitch = atan2(-axis.y, axis.z)
	var clearance := paw.support(paw.pitch)
	var lift := maxf(.0, tip.origin.dot(_ground.y) - clearance)
	var frame: Transform3D = actor._frame
	# Match the artist's nominal stride to actual travel. Start easing into
	# the next footprint during late flight and release after toe-off.
	var u := wrapf(phase, -.36, .64)
	var hold := smoothstep(-.16, .0, u) * (1. - smoothstep(_stance, _stance + .16, u))
	var stride: float = actor._gait.stride_length
	tip.origin += _ground.z * ((stride - _stride) * (.5 * _stance - u) * hold)
	# Lock the footprint, letting the ankle follow the heel and toe.
	var footprint := tip.origin
	if contact: footprint -= _ground.z * paw.roll(clearance) + _ground.y * clearance
	if contact and paw.contact and _lock:
		var error := frame.affine_inverse() * paw.mark - footprint
		error.y = .0
		tip.origin += error.limit_length(.092) * (1. - smoothstep(.12, .34, error.length()))
	elif contact:
		paw.mark = frame * footprint
	if weight >= .5 and contact and not paw.contact and i in [1, 2]:
		actor.footfall = true
	paw.contact = contact
	tip.origin.y = _support_height(actor, paw, tip.origin, clearance)
	if not contact: tip.origin.y += lift / _ground.y.y
	return tip


func _aim(joint: Transform3D, from: Vector3, to: Vector3) -> Transform3D:
	joint.basis = Basis(Quaternion(from.normalized(), to.normalized())) * joint.basis
	return joint


# Bend around the pelvis. A straight line between the vertical and
# horizontal shoulders would collapse the chest halfway through a bound.
func around_hip(from: Transform3D, to: Transform3D) -> Transform3D:
	if weight >= 1.: return to
	return Transform3D(from.basis.slerp(to.basis, weight),
		(_rise * from.origin).lerp(_dive * to.origin, weight))


func _leg(actor, i: int, hips: Transform3D) -> void:
	var keys: Array = LIMBS[i]
	var upper: Node3D = actor._part[keys[0]]
	var lower: Node3D = actor._part[keys[1]]
	var end: Node3D = actor._part[keys[2]]
	var a := _sample(keys[0])
	var b := _sample(keys[1])
	var c := _sample(keys[2])
	if i >= 2: paws[i].profile = actor._gait.feet[i - 2].profile
	var placed := _place(actor, i, c)
	var upper_length := a.origin.distance_to(b.origin)
	var lower_length := b.origin.distance_to(c.origin)
	if weight < 1.:
		var parent := upright if i < 2 else Transform3D.IDENTITY
		var arm := parent * upper.transform
		var elbow := arm * lower.transform
		var start := elbow * end.transform
		upper_length = lerpf(arm.origin.distance_to(elbow.origin), upper_length, weight)
		lower_length = lerpf(elbow.origin.distance_to(start.origin), lower_length, weight)
		a = around_hip(arm, a) if i < 2 else arm.interpolate_with(a, weight)
		b = elbow.interpolate_with(b, weight)
		placed = start.interpolate_with(placed, weight)
		if i < 2:
			# Sweep outside the rising knees as the paws unfold.
			var arc := sin(PI * weight)
			var side := 1. if i else -1.
			placed.origin += Vector3(.094 * side, .013, .124) * arc
			if scoop > .0:
				var release := smoothstep(.0, .3, _ramp) * (1. - smoothstep(.39, .82, _ramp))
				var paw := a.origin + Vector3(.099 * side, -.246, .078)
				var tiny := 1. - smoothstep(.04, .2, minf(actor.held_size.y, actor.held_size.z))
				var float_up := tiny * (1. - smoothstep(.192, .409, _ramp))
				paw.y += .174 * float_up
				paw.z += .158 * float_up
				placed.origin = placed.origin.lerp(paw, release * scoop)
				var loose := Basis.from_euler(Vector3(-.42, side * .11, side * .19))
				placed.basis = placed.basis.slerp(loose, release * scoop)
			b.origin += Vector3(.089 * side, .018, .056) * arc
		else:
			var normal := _ground.y
			var edge := Vector2(normal.dot(placed.basis.y), -normal.dot(placed.basis.z))
			var paw := paws[i]
			paw.pitch = edge.angle()
			var surface := _support_height(actor, paw, placed.origin, paw.support(paw.pitch))
			placed.origin.y = maxf(placed.origin.y, surface)
	# A straight blend between a hanging and a tucked leg shortens
	# both bones. Keep the paw trajectory and swing the elbow or knee
	# around the reach axis instead, following its authored bend plane.
	var span := placed.origin - a.origin
	var axis := span.normalized()
	var reach := maxf(.001, span.length())
	var projection := (upper_length ** 2 - lower_length ** 2 + reach ** 2) / (2. * reach)
	var height := sqrt(maxf(.0, upper_length ** 2 - projection ** 2))
	var bend := b.origin - a.origin
	var outside := Vector3(-.35 if i % 2 == 0 else .35, .0, -1. if i < 2 else 1.)
	var pole := (bend + outside * (.066 * weight * (1. - weight))).slide(axis).normalized()
	var hinge := a.origin + axis * projection + pole * height
	a = _aim(a, bend, hinge - a.origin)
	b = _aim(b, placed.origin - b.origin, placed.origin - hinge)
	b.origin = hinge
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
	upright = actor._part.Body.transform
	look = upright * actor._part.Head.transform
	var sprint := _sample(&"Body")
	var hips := upright.interpolate_with(sprint, weight)
	if weight < 1.:
		_rise = hips * upright.affine_inverse()
		_dive = hips * sprint.affine_inverse()
	var head := _sample(&"Head")
	head.basis *= Basis.from_euler(Vector3(actor._glance.y * .38, actor._glance.x * .57, -.088 * actor._gait.turn))
	head = around_hip(look, head)
	# Bring the head forward on a shallow arc as the forepaws come down.
	head.origin.z += .026 * sin(PI * weight)
	actor._part.Body.transform = hips
	actor._part.Head.transform = hips.affine_inverse() * head
	chest = _sample(&"Chest")
	neck = _sample(&"Neck")
	ruff = _sample(&"Ruff")
	bib = _sample(&"Bib")
	belly = _sample(&"Belly")
	fringe = _sample(&"Fringe")
	if weight >= .5: actor.footfall = false
	for i in LIMBS.size():
		_leg(actor, i, hips)
