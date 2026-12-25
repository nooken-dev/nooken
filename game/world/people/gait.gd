extends RefCounted
## A step has a fixed footprint while weight is on it. During flight the heel
## and toe roll about the actual outline of each kind of shoe or paw.

const Config := preload("res://config/game_config.gd")
const A := .177101666
const B := .156115341
const SHIN := .104
const STRAIGHT := A + B - .00002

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

var feet: Array[Foot] = []
var landed := false
var speed := 0.0
var stride := .0
var move := 0.0
var jog := 0.0
var run := 0.0
var swing := 0.0
var sway := 0.0
var bounce := 0.0
var turn := 0.0
var _cycle := 0.0
var _period := .0
var _initialized := false
var _previous_origin := Vector3.ZERO
var _previous_heading := .0
var _bird := false
var _player := false
var seat_pelvis := Vector3(.0, .458, .009)
var _hip := Vector3.ZERO


func setup(parts: Dictionary, species: String) -> void:
	_bird = species == "puffin"
	_player = species == "player"
	if _player:
		seat_pelvis = Vector3(.0, .462, .0)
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
			if vertex.y < -.035:
				outline.append(Vector2(-vertex.y, vertex.z))
		foot.profile = Geometry2D.convex_hull(outline)
		foot.toe = _pivot(foot, .39)
		foot.heel = _pivot(foot, -.23)
		feet.append(foot)


func _pivot(foot: Foot, pitch: float) -> float:
	var edge := Vector2(cos(pitch), sin(pitch))
	var best := Vector2.ZERO
	for v in foot.profile:
		if v.dot(edge) > best.dot(edge):
			best = v
	return best.y


func _clearance(foot: Foot, pitch: float) -> float:
	if absf(pitch) < .00001:
		return SHIN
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
	var follow := _initialized and flat > .00001 and flat < .50 and seat < .01
	var yaw_step := wrapf(heading - _previous_heading, -PI, PI) if follow else .0
	_previous_origin = frame.origin
	_previous_heading = heading
	_initialized = true
	var local_speed := clampf(pace / scale, .0, 6.5) * (1. - seat)
	speed = lerpf(speed, local_speed, 1. - exp(-19. * dt))
	turn = lerpf(turn, clampf(yaw_step / maxf(dt, .001) * .105, -1., 1.), 1. - exp(-10. * dt))
	move = smoothstep(.02, .66, speed) * (1. - seat)
	jog = smoothstep(1.08, 2.48, speed) * move
	run = smoothstep(2.53, 5.46, speed) * move
	var cadence := (.80 + .515 * sqrt(speed) + .088 * speed) * Config.number("world.animation","footstep_cadence",1.,.8,1.6)
	stride = speed / cadence
	# Two steps per cycle. The stance covers the same ground at walk and
	# sprint. Faster travel shortens contact and adds an aerial interval.
	var duty := minf(.572, (.356 + .027 * jog + .013 * run) / maxf(stride, .001))
	var rate := smoothstep(.02, .18, speed)
	_cycle = fposmod(_cycle + dt * cadence * rate, 1.)
	var phase := _cycle * TAU
	swing = sin(phase) * move
	sway = cos(phase) * move
	bounce = cos(2. * phase) * move
	var wave := absf(wrapf(_cycle, -.25, .25))
	var support := .5 * duty
	var height := -.018 * move + .014 * bounce
	var spring := -.055 + .014 * smoothstep(.0, support, wave)
	spring += (.029 + .031 * run) * smoothstep(minf(.224, .84 * support), .25, wave)
	height = lerpf(height, spring, jog) + dip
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


func _step(foot: Foot, u: float, duty: float, stride: float, contact: bool,
		lock: bool, heading: float, frame: Transform3D, inverse: Transform3D,
		floor_height: Callable, flat_floor: Callable, tiptoe: float, scale: float) -> void:
	var span := stride * duty
	var lift := 0.
	var behind := (.32 + .105 * jog + .058 * run) * move
	var heel := (-.19 - .035 * jog) * move
	var pitch: float
	var z: float
	var effort := 1.
	var arriving := false
	if contact:
		var t := u / duty
		z = span * (.5 - t)
		pitch = heel * (1. - smoothstep(.0, .32, t)) + behind * smoothstep(.56, 1., t)
	else:
		var t := (u - duty) / (1. - duty)
		# Ease downhill before the heel meets the bank, and unload the
		# trailing toe gradually. The support constraint remains exact on land.
		arriving = t > .5
		effort = 1. - smoothstep(.0, .28, t) + smoothstep(.66, .986, t)
		z = span * (smoothstep(0., 1., t) - .5)
		# Match the ground's backward velocity at both ends of the swing.
		z -= stride * (1. - duty) * (t * pow(1. - t, 7.) - (1. - t) * pow(t, 12.))
		if _player:
			# Kick the trailing heel back in flight. Keep position and velocity
			# at toe-off and landing so the planted phase stays unchanged.
			var flight := 4. * t * (1. - t)
			z += run * flight * flight * (t - .58) * (1.16 - .8 * t * t)
		lift = (.076 + .048 * jog + .046 * run) * move
		lift *= pow(sin(PI * t), 1.45) * (1.36 - .72 * t)
		pitch = behind + (.092 + .221 * run) * move * smoothstep(.0, .21, t)
		pitch = lerpf(pitch, heel, smoothstep(.22, .813, t))
		if _player:
			pitch += .203 * run * smoothstep(.0, .217, t) * (1. - smoothstep(.26, .65, t))
	pitch += tiptoe
	foot.pitch = pitch
	var foot_yaw := foot.side * (.106 - .063 * move)
	var footprint := Vector3(foot.side * .098, 0., z)
	if lock and contact and foot.planted:
		var local := inverse * foot.mark
		# Release a planted shoe during an abrupt reversal or side collision.
		var change := wrapf(foot.heading - heading, -PI, PI)
		var keep := (1. - smoothstep(.28, .91, absf(change))) * (1. - smoothstep(.73, 1., u / duty))
		local.y = .0
		var offset := (local - footprint).limit_length(.064) * keep
		footprint += offset
		footprint.x = foot.side * maxf(.094, footprint.x * foot.side)
		foot_yaw += clampf(change, -.24, .24) * keep
	else:
		foot.mark = frame * footprint
		foot.heading = heading
	var yaw := Basis(Vector3.UP, foot_yaw)
	var roll := SHIN * sin(pitch) + (foot.toe if pitch > 0. else foot.heel) * (1. - cos(pitch))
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
	foot.in_air = lift
	foot.target.y += lift + clearance
	# Both hips follow the lower of the two support constraints. Never scale
	# the legs or let a planted ankle float when a hill falls away.
	if contact or move < .04 or (effort > .0 and normal != Vector3.UP):
		var point := foot.target
		if not contact and move > .04:
			var edge_angle := heel if arriving else behind
			var edge := foot.heel if arriving else foot.toe
			point.z = span * (.5 if arriving else -.5)
			point.z += SHIN * sin(edge_angle) + edge * (1. - cos(edge_angle))
			point.y += _clearance(foot, edge_angle) * normal.length() - lift - clearance
			point.y += normal.z * (foot.target.z - point.z)
		var dx := _hip.x + foot.side * .098 - point.x
		var dy := sqrt(maxf(.024, STRAIGHT * STRAIGHT - dx * dx - point.z * point.z))
		var limit := point.y + dy
		_hip.y = lerpf(_hip.y, minf(_hip.y, limit), effort if move > .04 else 1.)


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
	var offset := Vector3(side * .098, .0, .0)
	var hip := _hip + offset
	var thigh := Basis.IDENTITY
	var knee := .0
	var sole := foot.sole
	if seat < 1.:
		var aim := foot.target - hip
		if foot.in_air > .0:
			# Keep the cuff clear of the opposite heel and the ankle below
			# the hip, even on steep slopes.
			var radius := .142 + .077 * run if _player else .142
			var gap := sqrt(maxf(.005, radius * radius - aim.z * aim.z))
			aim.y = maxf(aim.y - foot.in_air, minf(aim.y, -gap))
			# Ease into full extension. A hard limit makes the knee pop at
			# speed as the broad toes sweep through the top of the arc.
			var flexion := .055 * run * smoothstep(.0, .072, foot.in_air) if _player else 0.
			var length := aim.length()
			var excess := length - (STRAIGHT - flexion)
			if flexion > 0. and excess > 0.:
				aim *= (STRAIGHT - flexion * flexion / (flexion + excess)) / length
		# Abduct along the hip-to-ankle axis to keep the knee from flipping.
		var roll := atan2(aim.x, Vector2(aim.y, aim.z).length())
		var bend := acos(clampf((aim.length_squared() - A * A - B * B) / (2. * A * B), -.999, 1.))
		var pitch := atan2(-aim.z, -aim.y)
		var flex := .033885 - atan2(B * sin(bend), A + B * cos(bend))
		thigh = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, flex)
		knee = bend - .072327
	if seat > .0:
		# Small independent ankle movements once the weight is on the seat.
		var kick := .032 * sin(age * 2.7 + side * 1.4)
		# Let the heavy paws hang below the apron of a writing desk.
		var seated_thigh := Basis(Vector3.RIGHT, -1.39 if _player else -1.53)
		var seated_sole := Basis(Vector3.UP, side * .107) * Basis(Vector3.RIGHT, .03 + kick * .5)
		thigh = thigh.slerp(seated_thigh, seat)
		knee = lerpf(knee, (.9 if _player else 1.045) + kick, seat)
		sole = sole.slerp(seated_sole, seat)
	foot.thigh.transform = Transform3D(thigh, hip.lerp(seat_pelvis + offset, seat))
	var calf := Basis(Vector3.RIGHT, knee)
	# Restore the walking link lengths after the stretched gallop.
	foot.calf.transform = Transform3D(calf, Vector3(.0, -.177, .006))
	foot.shoe.transform = Transform3D((thigh * calf).transposed() * sole, Vector3(.0, -.156, -.006))
