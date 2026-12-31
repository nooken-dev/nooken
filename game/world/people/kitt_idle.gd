extends RefCounted
## Short, interruptible bits of business between player inputs. After a
## short stop, resume the sequence with the next beat, on the opposite side.
const PERIOD := 13.5
const STARTS := [0., 4.25, 8.75]

# Directed takes can disable background acting without changing the pose.
var enabled := true
var body := Vector3.ZERO
var head := Vector3.ZERO
var eyes := Vector2.ZERO
var brows := Vector2.ZERO
var shift := Vector3.ZERO
var wonder := .0
var stretch := .0
var study := .0
var ease := .0
var reach := .0
var _time := .0
var _side := 1.
var _weight := .0
var _next := 0


static func _beat(t: float, start: float, peak: float, end: float, release: float) -> float:
	return smoothstep(start, peak, t) * (1. - smoothstep(end, release, t))


func advance(dt: float, available: bool) -> void:
	if enabled and available:
		_time += dt
		if _time >= PERIOD:
			_time -= PERIOD
			_side = -_side
		_weight = move_toward(_weight, 1., dt * 4.)
	elif _weight > .0:
		_weight = move_toward(_weight, .0, dt * 5.5)
		if _weight == .0:
			_time = STARTS[_next]
			_side = -_side
	else:
		return

	var scale := smoothstep(.0, 1., _weight)
	# Notice something above one shoulder. The glance precedes the turn
	# and the eyes move on while the head catches up.
	var t := _time
	var glance := scale * _beat(t, 1.25, 1.41, 2.66, 2.92)
	wonder = scale * _beat(t, 1.36, 1.88, 2.72, 3.43)
	var tilt := scale * _beat(t, 1.98, 2.34, 2.69, 3.22)
	# Breathe in, roll the shoulders back and let the elbows go soft.
	var inhale := scale * _beat(t, 5.25, 5.63, 5.67, 6.08)
	stretch = scale * _beat(t, 5.54, 6.25, 6.66, 7.62)
	reach = _side * scale * _beat(t, 5.74, 6.38, 6.76, 7.52)
	ease = scale * _beat(t, 5.85, 6.38, 7.15, 7.98)
	# Shift weight over one shoe, squint, then check the other.
	study = scale * _beat(t, 9.80, 10.45, 11.79, 12.43)
	var peek := scale * _beat(t, 9.66, 9.87, 11.05, 11.29)
	var lean := study * (1. - 1.45 * smoothstep(10.93, 11.73, t))
	if available:
		if glance > .0: _next = 1
		if inhale > .0: _next = 2
		if study > .0: _next = 0

	eyes = Vector2(_side * (.53 * glance - .31 * wonder - .5 * peek + .21 * study),
		.27 * glance + .19 * tilt - .49 * study)
	brows = Vector2(.82, .36) * wonder + Vector2(.04, .58) * study + Vector2(.29, .29) * inhale
	if _side < .0: brows = Vector2(brows.y, brows.x)
	shift = Vector3(_side * (.025 * lean - .014 * wonder) + .013 * reach, -.016 * study - .014 * inhale, .0)
	body = Vector3(.063 * inhale - .079 * stretch + .128 * study,
		_side * (.144 * wonder - .11 * lean), _side * (.043 * wonder - .084 * lean) + .095 * reach)
	head = Vector3(-.15 * wonder + .071 * inhale - .088 * stretch + .449 * study,
		_side * (.48 * wonder - .26 * lean), _side * (-.17 * tilt + .097 * lean + .044 * ease) + .034 * reach)
