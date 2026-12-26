extends RefCounted
## A step has a fixed footprint while weight is on it. During flight the heel
## and toe roll about the actual outline of each kind of shoe or paw.

const Config := preload("res://config/game_config.gd")
# Leg proportions come from the rig. Built-in crew share one set; a
# plugin character may bring longer or shorter thighs, shins and ankles.
var _thigh := .177101666
var _calf := .156115341
var _shin := .104
var _straight := _thigh + _calf - .00002
var hip_width := .098
var _thigh_lean := .033885
var _knee_rest := .072327

class Foot:
	var thigh: Node3D
	var calf: Node3D
	var shoe: Node3D
	var planted := true
	var mark := Vector3.ZERO
	var heading := 0.0
	var target := Vector3.ZERO
	var sole := Basis.IDENTITY
	var profile := PackedVector2Array()
	var toe: float
	var heel: float
	var side := 1.0
	var pitch := 0.0
	var in_air := .0
	# The visible shoes and the shared attachment targets have different
	# ankle pivots. Expose the same rolling footprint to both.
	var footprint := Vector3.ZERO
	var incline := Vector3.UP
	var flight := .0

static var _animation_revision := -1
static var _cadence_scale := 1.

var feet: Array[Foot] = []
var landed := false
var speed := 0.0
var cadence := .8
var move := 0.0
var jog := 0.0
var run := 0.0
var swing := 0.0
var sway := 0.0
var bounce := 0.0
var turn := 0.0
var _cycle := 0.0
var support := .0
var _period := .0
var _initialized := false
var _previous_origin := Vector3.ZERO
var _previous_heading := .0
var _bird := false
var _courier := false
var seat_pelvis := Vector3(.0, .458, .009)
## The seated knee bend; below zero, the chair default. A low seat (a piano bench, a toilet)
## folds the shins back so the feet stay on the floor.
var seat_knee := -1.
var _hip := Vector3.ZERO
var _calf_rest := Vector3(.0, -.177, .0)
var _ankle_rest := Vector3(.0, -.156, .0)


func setup(parts: Dictionary, species: String) -> void:
	_bird = species == "auk"
	_courier = species == "player"
	if _courier:
		# Keep the courier's hair and heels clear of the chair.
		seat_pelvis = Vector3(.0, .462, .065)
	var calf: Vector3 = parts["CalfL"].position
	var ankle: Vector3 = parts["FootL"].position
	_calf_rest = calf
	_ankle_rest = ankle
	_thigh = calf.length()
	_calf = ankle.length()
	_shin = parts["ThighL"].position.y + calf.y + ankle.y
	_straight = _thigh + _calf - .00002
	hip_width = absf(parts["ThighL"].position.x)
	_thigh_lean = atan2(calf.z, -calf.y)
	_knee_rest = _thigh_lean + atan2(-ankle.z, -ankle.y)
	for suffix in ["L", "R"]:
		var foot := Foot.new()
		foot.thigh = parts["Thigh" + suffix]
		foot.calf = parts["Calf" + suffix]
		foot.shoe = parts["Foot" + suffix]
		foot.side = -1. if suffix == "L" else 1.
		# The two shoes have independently fitted soles. Sample
		# each once so the lower edge stays on the ground throughout a roll.
		var shoe := foot.shoe as MeshInstance3D
		var outline := PackedVector2Array()
		for vertex: Vector3 in shoe.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if vertex.y < -.035 / .104 * _shin:
				outline.append(Vector2(-vertex.y, vertex.z))
		foot.profile = Geometry2D.convex_hull(outline)
		foot.toe = _pivot(foot, .39)
		foot.heel = _pivot(foot, -.23)
		feet.append(foot)


## The knee bend that rests the soles `drop` below the seated hip joint, in rig units: the
## chair bend when the feet hang above the floor there, else the shins fold back under the seat.
func fold_for(drop: float) -> float:
	var thigh := Basis(Vector3.RIGHT, -1.53)
	for i in 64:
		var knee := lerpf(1.045, 2.5, i / 63.)
		var ankle := thigh * (_calf_rest + Basis(Vector3.RIGHT, knee) * _ankle_rest)
		if -ankle.y + _shin <= drop: return knee
	return 2.5


func _pivot(foot: Foot, pitch: float) -> float:
	var edge := Vector2(cos(pitch), sin(pitch))
	var best := Vector2.ZERO
	for v in foot.profile:
		if v.dot(edge) > best.dot(edge):
			best = v
	return best.y


func _clearance(foot: Foot, pitch: float) -> float:
	if absf(pitch) < .00001:
		return _shin
	var extent := 0.0
	var edge := Vector2(cos(pitch), sin(pitch))
	for p in foot.profile:
		extent = maxf(extent, p.dot(edge))
	return extent


func update(frame: Transform3D, floor_height: Callable, pace: float, dt: float,
		seat: float, dip: float, tiptoe: float, age: float, flat_floor: Callable = Callable()) -> Vector3:
	seat = clampf(seat, .0, 1.)
	var scale := frame.basis.y.length()
	var delta := frame.origin - _previous_origin
	var flat := Vector2(delta.x, delta.z).length()
	var heading := atan2(frame.basis.z.x, frame.basis.z.z)
	var follow := _initialized and (flat > .00001 or move > .04) and flat < .50 and seat < .01
	var yaw_step := wrapf(heading - _previous_heading, -PI, PI) if follow else .0
	_previous_origin = frame.origin
	_previous_heading = heading
	_initialized = true
	var local_speed := clampf(pace / scale, .0, 6.5) * (1. - seat)
	speed = lerpf(speed, local_speed, 1. - exp(-19. * dt))
	turn = lerpf(turn, clampf(yaw_step / maxf(dt, .001) * .105, -1., 1.), 1. - exp(-10. * dt))
	# Plant the courier's feet and blend the running action at the island's
	# walking/running speeds. Leg reach and stride stay in skeleton space.
	var action_speed := speed * scale if _courier else speed
	move = smoothstep(.02, .86, action_speed) * (1. - seat)
	jog = smoothstep(1.08, 2.48, action_speed) * move
	run = smoothstep(2.53, 5.46, action_speed) * move
	cadence = .80 + .515 * sqrt(speed) + .088 * speed + .12 * jog * (1. - run)
	if _animation_revision != Config.revision:
		_cadence_scale = Config.number("world.animation", "footstep_cadence", 1., .8, 1.6)
		_animation_revision = Config.revision
	cadence *= _cadence_scale
	var rate := smoothstep(.02, .18, speed)
	var stride := speed * rate / cadence
	# Two steps per cycle. Keep the planted stride within leg reach.
	# Faster travel shortens contact and adds an aerial interval.
	var support_span := .354 + .044 * jog - .008 * run
	if _courier:
		support_span = .354 + .072 * jog - .035 * run
	var duty := minf(.572, support_span / maxf(stride, .001))
	if speed < .02:
		# Start the next stride under the hip, even after braking mid-swing.
		_cycle = roundf(_cycle * 2.) * .5
	_cycle = fposmod(_cycle + dt * cadence * rate, 1.)
	var phase := _cycle * TAU
	swing = sin(phase) * move
	sway = cos(phase) * move
	if _courier:
		# The courier's high shoulders and large head amplify side motion.
		sway *= .65
		swing *= lerpf(.75, 1., run)
	bounce = cos(2. * phase) * move
	support = .5 * duty
	# Walk tall over the support foot. Shift the peak into flight as the
	# stride opens into a run without losing the bounce between speeds.
	var height := -.026 * move - .008 * jog - .009 * run + dip
	height += (.009 + .006 * run) * cos(2. * phase - PI * run) * move
	var weight := .040 if _bird else .018
	_hip = Vector3(-weight * sway - .012 * turn, .437 + height, .0)
	landed = false
	_period += dt
	var lock := follow and speed > .08
	var inverse := frame.affine_inverse() if lock else Transform3D.IDENTITY
	for i in 2:
		var foot := feet[i]
		var u := fposmod(_cycle + float(i) * .5 + support, 1.)
		var contact := u < duty
		if seat >= 1.:
			foot.in_air = .0
			foot.planted = false
			continue
		# A foot already on the ground at rest cannot land a second time.
		if contact and foot.in_air > .0 and pace > .22 and seat < .01 and _period > .114:
			landed = true
			_period = 0.
		_step(foot, u, duty, stride, contact, lock, heading, frame, inverse,
			floor_height, flat_floor, tiptoe, scale)
		foot.planted = contact and move > .04
	for foot in feet:
		_bend(foot, seat, age)
	return _hip.lerp(seat_pelvis, seat)


func _roll(u: float, duty: float, heel: float, toe: float) -> float:
	# Roll into and out of support. Start lowering the toe before impact
	# and let the heel continue to rise past toe-off.
	var push := .51 if _courier else .64
	return heel * (1. - smoothstep(-.04, .32 * duty, u)) + toe * smoothstep(push * duty, duty + .035, u)


func _step(foot: Foot, u: float, duty: float, stride: float, contact: bool,
		lock: bool, heading: float, frame: Transform3D, inverse: Transform3D,
		floor_height: Callable, flat_floor: Callable, tiptoe: float, scale: float) -> void:
	var span := stride * duty
	var lift := 0.
	var behind := (.26 + .052 * jog + .096 * run) * move
	var heel := (-.27 - .10 * jog - .095 * run) * move
	if _courier:
		behind = (.28 + .11 * jog + .017 * run) * move
		heel = (-.24 - .046 * jog - .055 * run) * move
	foot.flight = .0
	var pitch := _roll(u, duty, heel, behind)
	var z: float
	var effort := 1.
	var arriving := false
	if contact:
		var t := u / duty
		z = span * (.5 - t)
	else:
		var t := (u - duty) / (1. - duty)
		# Ease downhill before the heel meets the bank, and unload the
		# trailing toe gradually. The support constraint remains exact on land.
		foot.flight = t
		arriving = t > .5
		effort = 1. - smoothstep(.0, .28, t) + smoothstep(.66, .986, t)
		z = span * (smoothstep(0., 1., t) - .5)
		# Match the ground's backward velocity at both ends of the swing.
		var arrival := 18. if _courier else 11.
		z -= stride * (1. - duty) * (t * pow(1. - t, 8.) - (1. - t) * pow(t, arrival))
		lift = (.030 + .014 * jog + .032 * run) * move
		lift *= pow(sin(PI * t), 1.7) * (1.25 - .5 * t)
		pitch += (.05 + .09 * run) * move * smoothstep(.0, .21, t)
		pitch = lerpf(pitch, _roll(u - 1., duty, heel, behind), smoothstep(.18, .853, t))
	pitch += tiptoe
	foot.pitch = pitch
	var foot_yaw := foot.side * (.106 - .063 * move)
	var footprint := Vector3(foot.side * hip_width, 0., z)
	if lock and contact and foot.planted:
		var local := inverse * foot.mark
		# Release a planted shoe during an abrupt reversal or side collision.
		var change := wrapf(foot.heading - heading, -PI, PI)
		# A longer stride also holds contact longer in a slow turn.
		var keep := move * (1. - smoothstep(.28, .91, absf(change) / maxf(1., scale))) * (1. - smoothstep(.67, 1., u / duty))
		local.y = .0
		var offset := (local - footprint).limit_length(.038) * keep
		footprint += offset
		footprint.x = foot.side * maxf(hip_width - .004, footprint.x * foot.side)
		foot_yaw += clampf(change, -.24, .24) * keep
	else:
		foot.mark = frame * footprint
		foot.heading = heading
	var yaw := Basis(Vector3.UP, foot_yaw)
	var roll := _shin * sin(pitch) + (foot.toe if pitch > 0. else foot.heel) * (1. - cos(pitch))
	foot.target = footprint + yaw.z * roll
	foot.sole = yaw * Basis(Vector3.RIGHT, pitch)
	var clearance := _clearance(foot, pitch)
	var normal := Vector3.UP
	if floor_height.is_valid():
		var xz := frame * foot.target
		var world := Vector2(xz.x, xz.z)
		var side := Vector2(frame.basis.x.x, frame.basis.x.z)
		var ahead := Vector2(frame.basis.z.x, frame.basis.z.z)
		# Sample the actual length of the sole. The toe extends
		# well beyond the ankle on the curved ground near the water.
		var front := maxf(.123, foot.toe)
		var outer := world + side * .083
		var toe := world + ahead * front
		var y: float = flat_floor.call(world, outer, toe) if flat_floor.is_valid() else NAN
		var across := y
		var along := y
		if is_nan(y):
			y = floor_height.call(world)
			across = floor_height.call(outer)
			along = floor_height.call(toe)
		var base := clampf((y - frame.origin.y) / scale, -.118, .132)
		# Equal samples leave the sole aligned with its existing pitch.
		if across != y or along != y:
			var n := Vector3((y - across) / (.083 * scale), 1., (y - along) / (front * scale))
			# On the curved bank, support the heel as well as the toe.
			# Ignore actual drop-offs.
			var rise := .0
			if n.length_squared() > 1.002:
				var back := maxf(.084, -foot.heel)
				var inside: float = floor_height.call(world - side * .083)
				var rear: float = floor_height.call(world - ahead * back)
				n.x = (inside - across) / (.166 * scale)
				n.z = (rear - along) / ((front + back) * scale)
				rise = maxf((inside + across) * .5, lerpf(rear, along, back / (front + back))) - y
			if n.length_squared() <= 2.21:
				base += maxf(.0, rise / scale)
				normal = n
				foot.sole = Basis(Quaternion(Vector3.UP, n.normalized())) * foot.sole
				clearance *= n.length()
		foot.target.y = base
	if not contact:
		# Through mid-swing the ankle follows an arc instead of tracing
		# every corner of the sole. Retain at least half the foot clearance.
		var rise := maxf(.0, clearance - _shin)
		lift -= rise * lift / (lift + 2. * rise + .00001) * (1. - effort)
	# Undo the target shoe's roll on the fitted plane. The dressed rig
	# rolls around a different point on the same plane.
	foot.footprint = footprint
	foot.footprint.y = normal.dot(foot.target - footprint) + lift
	foot.incline = normal
	foot.in_air = lift
	foot.target.y += lift + clearance
	# Both hips follow the lower of the two support constraints. Never scale
	# the legs or let a planted ankle float when a hill falls away.
	if effort > .0 or move < .04:
		var point := foot.target
		if not contact and move > .04:
			var edge_angle := _roll(.0 if arriving else duty, duty, heel, behind) + tiptoe
			var edge := foot.heel if arriving else foot.toe
			point.z = span * (.5 if arriving else -.5)
			point.x = foot.side * hip_width
			point += yaw.z * (_shin * sin(edge_angle) + edge * (1. - cos(edge_angle)))
			point.y += _clearance(foot, edge_angle) * normal.length() - lift - clearance
			point.y += normal.x * (foot.target.x - point.x) + normal.z * (foot.target.z - point.z)
		var dx := _hip.x + foot.side * hip_width - point.x
		var limit := point.y + _drop(dx, point.z)
		# Ease into the reach limit instead of locking the knee on a downhill step.
		var band := .008 * move
		var ease := maxf(.0, band - absf(limit - _hip.y))
		var allowed := minf(_hip.y, limit) - .25 * ease * ease / maxf(.00001, band)
		_hip.y = lerpf(_hip.y, allowed, effort if move > .04 else 1.)


func _drop(dx: float, dz: float) -> float:
	# Reserve a little knee flex on both sides of heel strike. At full
	# extension the two-bone solve snaps through its straight-leg pose.
	var reach := _straight - .004 * move
	return sqrt(maxf(.024, reach * reach - dx * dx - dz * dz))


func dangle(weight: float, elapsed: float) -> void:
	# Keep the ordinary grounded solve at either end of the flight. The
	# heels trail the knees independently once the last toe has lifted.
	for foot in feet:
		var kick := sin(3.9 * elapsed + 1.42 * foot.side)
		var hip := Basis.from_euler(Vector3(-.35 - .18 * kick, .08 * foot.side, .18 * foot.side))
		foot.thigh.basis = foot.thigh.basis.slerp(hip, weight)
		foot.calf.basis = foot.calf.basis.slerp(Basis(Vector3.RIGHT, .86 - .24 * kick), weight)
		foot.shoe.basis = foot.shoe.basis.slerp(Basis(Vector3.RIGHT, .12 + .13 * kick), weight)


func _bend(foot: Foot, seat: float, age: float) -> void:
	var side := foot.side
	var offset := Vector3(side * hip_width, .0, .0)
	var hip := _hip + offset
	var thigh := Basis.IDENTITY
	var knee := .0
	var sole := foot.sole
	if seat < 1.:
		var aim := foot.target - hip
		if foot.in_air > .0:
			# Keep the cuff clear of the opposite heel and the ankle below
			# the hip, even on steep slopes.
			var gap := sqrt(maxf(.005, .142 * .142 - aim.z * aim.z))
			aim.y = maxf(aim.y - foot.in_air, minf(aim.y, -gap))
			aim.y = maxf(aim.y, -_drop(aim.x, aim.z))
		# Abduct along the hip-to-ankle axis to keep the knee from flipping.
		var roll := atan2(aim.x, Vector2(aim.y, aim.z).length())
		var bend := acos(clampf((aim.length_squared() - _thigh * _thigh - _calf * _calf) / (2. * _thigh * _calf), -.999, 1.))
		var pitch := atan2(-aim.z, -aim.y)
		var flex := _thigh_lean - atan2(_calf * sin(bend), _thigh + _calf * cos(bend))
		thigh = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, flex)
		knee = bend - _knee_rest
	if seat > .0:
		# Small independent ankle movements once the weight is on the seat.
		var kick := .032 * sin(age * 2.7 + side * 1.4)
		var seated_thigh := Basis(Vector3.RIGHT, -1.53)
		var seated_sole := Basis(Vector3.UP, side * .107) * Basis(Vector3.RIGHT, .03 + kick * .5)
		thigh = thigh.slerp(seated_thigh, seat)
		knee = lerpf(knee, (seat_knee if seat_knee > .0 else 1.045) + kick, seat)
		sole = sole.slerp(seated_sole, seat)
	foot.thigh.transform = Transform3D(thigh, hip.lerp(seat_pelvis + offset, seat))
	var calf := Basis(Vector3.RIGHT, knee)
	foot.calf.basis = calf
	foot.shoe.basis = (thigh * calf).transposed() * sole
