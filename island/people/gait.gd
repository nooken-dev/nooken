extends RefCounted
## A step has a fixed footprint while weight is on it. During flight the heel
## and toe roll about the actual outline of each kind of shoe or paw.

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
	var side := 1.0
	var pitch := 0.0
	var in_air := .0

var feet: Array[Foot] = []
var landed := false
var speed := 0.0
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
var _previous: Transform3D
var _sole_yz := PackedVector2Array()
var _toe := .13
var _heel := -.08
var _bird := false
var _seat_depth := .009
var _hip := Vector3.ZERO


func setup(parts: Dictionary, species: String) -> void:
	_bird = species == "puffin"
	# Keep the courier's curls and the heels of the high-tops clear of the chair.
	_seat_depth = .065 if species == "player" else .009
	for suffix in ["L", "R"]:
		var foot := Foot.new()
		foot.thigh = parts["Thigh" + suffix]
		foot.calf = parts["Calf" + suffix]
		foot.shoe = parts["Foot" + suffix]
		foot.side = -1. if suffix == "L" else 1.
		feet.append(foot)
	# Reduce the entire sole to a convex 2D outline once at load. Its support
	# function gives exact height at arbitrary shoe pitch, even for webbed toes.
	var mesh: MeshInstance3D = parts["FootL"]
	var profile := PackedVector2Array()
	for vertex: Vector3 in mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if vertex.y < -.035:
			profile.append(Vector2(-vertex.y, vertex.z))
	_sole_yz = Geometry2D.convex_hull(profile)
	_toe = _pivot(.39)
	_heel = _pivot(-.23)


func _pivot(pitch: float) -> float:
	var edge := Vector2(cos(pitch), sin(pitch))
	var best := Vector2.ZERO
	for v in _sole_yz:
		if v.dot(edge) > best.dot(edge):
			best = v
	return best.y


func _clearance(pitch: float) -> float:
	if absf(pitch) < .00001:
		return SHIN
	var extent := 0.0
	var edge := Vector2(cos(pitch), sin(pitch))
	for p in _sole_yz:
		extent = maxf(extent, p.dot(edge))
	return extent


func update(frame: Transform3D, floor_height: Callable, pace: float, dt: float,
		seated: bool, dip: float, tiptoe: float, age: float) -> Vector3:
	var scale := frame.basis.y.length()
	var delta := frame.origin - _previous.origin
	var flat := Vector2(delta.x, delta.z).length()
	var heading := atan2(frame.basis.z.x, frame.basis.z.z)
	var yaw_step := wrapf(heading - atan2(_previous.basis.z.x, _previous.basis.z.z), -PI, PI)
	var follow := _initialized and flat > .00001 and flat < .50 and not seated
	_previous = frame
	_initialized = true
	var local_speed := .0 if seated else clampf(pace / scale, .0, 6.5)
	speed = lerpf(speed, local_speed, 1. - exp(-19. * dt))
	turn = lerpf(turn, clampf(yaw_step / maxf(dt, .001) * .105, -1., 1.) * float(follow), 1. - exp(-10. * dt))
	move = .0 if seated else smoothstep(.02, .66, speed)
	jog = smoothstep(1.08, 2.48, speed) * move
	run = smoothstep(2.53, 5.46, speed) * move
	var cadence := .80 + .515 * sqrt(speed) + .088 * speed
	var stride := speed / cadence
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
	var inverse := frame.affine_inverse()
	for i in 2:
		var foot := feet[i]
		var u := fposmod(_cycle + float(i) * .5 + support, 1.)
		var contact := u < duty
		if seated:
			foot.in_air = .0
			foot.planted = false
			continue
		# A foot already on the ground at rest cannot land a second time.
		if contact and foot.in_air > .0 and pace > .22 and _period > .114:
			landed = true
			_period = 0.
		_step(foot, u, duty, stride, contact, lock, heading, frame, inverse,
			floor_height, tiptoe, scale)
		foot.planted = contact and move > .04
	if seated:
		_hip = Vector3(.0, .458, _seat_depth)
	for foot in feet:
		_bend(foot, seated, age)
	return _hip


func _step(foot: Foot, u: float, duty: float, stride: float, contact: bool,
		lock: bool, heading: float, frame: Transform3D, inverse: Transform3D,
		floor_height: Callable, tiptoe: float, scale: float) -> void:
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
		lift = (.076 + .048 * jog + .046 * run) * move
		lift *= pow(sin(PI * t), 1.45) * (1.36 - .72 * t)
		pitch = behind + (.092 + .221 * run) * move * smoothstep(.0, .21, t)
		pitch = lerpf(pitch, heel, smoothstep(.22, .813, t))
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
	var roll := SHIN * sin(pitch) + (_toe if pitch > 0. else _heel) * (1. - cos(pitch))
	foot.target = footprint + yaw.z * roll
	foot.sole = yaw * Basis(Vector3.RIGHT, pitch)
	var clearance := _clearance(pitch)
	var normal := Vector3.UP
	if floor_height.is_valid():
		var xz := frame * foot.target
		var world := Vector2(xz.x, xz.z)
		var y: float = floor_height.call(world)
		var base := clampf((y - frame.origin.y) / scale, -.118, .132)
		var side := Vector2(frame.basis.x.x, frame.basis.x.z)
		var ahead := Vector2(frame.basis.z.x, frame.basis.z.z)
		var across: float = floor_height.call(world + side * .083)
		var along: float = floor_height.call(world + ahead * .123)
		var n := Vector3((y - across) / (.083 * scale), 1., (y - along) / (.123 * scale))
		# On the curved bank, support the heel as well as the toe. A flat
		# path needs only the three samples above. Ignore actual drop-offs.
		var rise := .0
		if n.length_squared() > 1.002:
			var inside: float = floor_height.call(world - side * .083)
			var rear: float = floor_height.call(world - ahead * .084)
			n.x = (inside - across) / (.166 * scale)
			n.z = (rear - along) / (.207 * scale)
			rise = maxf((inside + across) * .5, lerpf(rear, along, .084 / .207)) - y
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
			var edge := _heel if arriving else _toe
			point.z = span * (.5 if arriving else -.5)
			point.z += SHIN * sin(edge_angle) + edge * (1. - cos(edge_angle))
			point.y += _clearance(edge_angle) * normal.length() - lift - clearance
			point.y += normal.z * (foot.target.z - point.z)
		var dx := _hip.x + foot.side * .098 - point.x
		var dy := sqrt(maxf(.024, STRAIGHT * STRAIGHT - dx * dx - point.z * point.z))
		var limit := point.y + dy
		_hip.y = lerpf(_hip.y, minf(_hip.y, limit), effort if move > .04 else 1.)


func _bend(foot: Foot, seated: bool, age: float) -> void:
	var side := foot.side
	var hip := _hip + Vector3(side * .098, .0, .0)
	foot.thigh.position = hip
	if seated:
		var kick := sin(age * 3.25 + side * 1.57) * (.067 + .071 * sin(age * 1.5))
		foot.thigh.basis = Basis(Vector3.RIGHT, -1.53)
		# Ease the heel forward to clear the rolled front of a deep cushion.
		foot.calf.rotation.x = 1.025 + kick
		var point := Basis(Vector3.UP, side * .127) * Basis(Vector3.RIGHT, .025 + kick * .55)
		foot.shoe.basis = (foot.thigh.basis * foot.calf.basis).transposed() * point
		return
	var aim := foot.target - hip
	if foot.in_air > .0:
		# Reserve space for the rounded trouser cuff and for the sock as the
		# heel passes the opposite knee. This also keeps the ankle below the
		# hip on steep uphill steps where a fully folded leg could invert.
		var gap := sqrt(maxf(.005, .142 * .142 - aim.z * aim.z))
		aim.y = maxf(aim.y - foot.in_air, minf(aim.y, -gap))
	# Abduct along the hip-to-ankle axis. Rolling around the body frame
	# instead causes the knee to flip as an uphill heel approaches hip height.
	var plane := Vector2(aim.y, aim.z).length()
	var roll := atan2(aim.x, plane)
	var bend := acos(clampf((aim.length_squared() - A * A - B * B) / (2. * A * B), -.999, 1.))
	var pitch := atan2(-aim.z, -aim.y)
	var flex := .033885 - atan2(B * sin(bend), A + B * cos(bend))
	foot.thigh.basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, flex)
	foot.calf.rotation.x = bend - .072327
	foot.shoe.basis = (foot.thigh.basis * foot.calf.basis).transposed() * foot.sole
