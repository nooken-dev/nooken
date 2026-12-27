extends RefCounted
## A chair may slide in for a typing session. Only this temporary drawing
## moves. The room's original nodes, picking boxes and saved poses stay put.
const HIP_DISTANCE := .54
const SETTLE := .31

var view: Node3D
var keyboard: Node3D
var screen: Node3D
var _originals: Dictionary = {}
var _start: Transform3D
var _end: Transform3D
var _timer := .0
var _chair: Node3D

func enter(actor: Node3D, chair: Node3D, keys: Node3D, hips: Vector3, computer: Node3D, size := 1.) -> bool:
	leave()
	if not is_instance_valid(chair) or not is_instance_valid(keys):
		return false
	var local := chair.to_local(keys.global_position)
	var face := -keys.global_basis.z.normalized()
	# Do not turn round, reach to a keyboard on the floor or slide a
	# chair across the room to answer a nearby, unrelated station.
	if local.z < .33 or absf(local.y - .86) > .055 or chair.global_basis.z.dot(face) < .7:
		return false
	# Leave room behind the desk apron for the longer thighs.
	var at := keys.global_position - face * (HIP_DISTANCE + .27 * maxf(.0, size - 1.))
	at.y = chair.global_position.y + hips.y
	_end = Transform3D(Basis(Vector3.UP, atan2(face.x, face.z)), at)
	var delta := (_end * -hips) - chair.global_position
	if delta.length() > .46:
		return false
	_start = chair.global_transform.translated_local(hips)
	_timer = .0
	_chair = chair
	keyboard = keys
	screen = computer.get_node_or_null("Screen") if is_instance_valid(computer) else null
	# Keep the original chair in its owner hierarchy, including a swivel
	# chair whose root is itself the visible mesh. Share all mesh resources.
	view = chair.duplicate(0) as Node3D
	var shapes := chair.find_children("*", "GeometryInstance3D", true, false)
	if chair is GeometryInstance3D:
		shapes.append(chair)
	for shape: GeometryInstance3D in shapes:
		_originals[shape] = [shape.layers, shape.cast_shadow]
		shape.layers = 0
		shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	actor.add_child(view)
	view.name = "PulledChair"
	view.visible = true
	# A chair hidden by camera occlusion may still be fading back in.
	for shape in view.find_children("*", "GeometryInstance3D", true, false):
		shape.transparency = .0
	if view is GeometryInstance3D:
		view.transparency = .0
	view.transform = Transform3D(Basis.IDENTITY, -hips)
	actor.global_transform = _start
	return true

func update(actor: Node3D, dt: float, seated: bool, typing: float, spring_rate: float) -> void:
	if not view:
		return
	if not seated or not is_instance_valid(keyboard) or not is_instance_valid(_chair):
		leave()
		return
	_timer += dt
	var progress := smoothstep(.0, SETTLE, _timer)
	# The arms rise as the chair slides in. Subtract only the part of
	# that reach interrupted by another action, even halfway through
	# sitting down. This follows the same damped spring as the hands.
	var t := _timer * spring_rate
	var reach := 1. - (1. + t) * exp(-t)
	var pull := .26 * maxf(.0, reach * reach - typing * typing)
	var goal := _end.translated_local(Vector3.FORWARD * pull)
	var next := _start.interpolate_with(goal, progress) if progress < 1. else goal
	if actor.global_transform != next:
		actor.global_transform = next

func read_point(glance: float) -> Vector3:
	var aim := keyboard.to_global(Vector3(.0, .574, -.375))
	if is_instance_valid(screen) and screen.global_position.distance_squared_to(aim) < 1.:
		aim = screen.global_position
	return aim.lerp(keyboard.to_global(Vector3(.0, .08, .076)), glance)

func leave() -> void:
	for shape in _originals:
		if is_instance_valid(shape):
			shape.layers = _originals[shape][0]
			shape.cast_shadow = _originals[shape][1]
	_originals.clear()
	if is_instance_valid(view):
		view.free()
	view = null
	_chair = null
	screen = null
	keyboard = null

