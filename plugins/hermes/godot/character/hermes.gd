extends Node3D
## Feet stay planted at the origin. The host controls heading (+Z forward).
var gesture_speed := 1.0

@onready var _body: Node3D = $Messenger/Feet/Torso
@onready var _head: Node3D = _body.get_node("Head")
@onready var _right: Node3D = _body.get_node("Right")
@onready var _left: Node3D = _body.get_node("Left")
@onready var _slate: Node3D = _body.get_node("Slate")
@onready var _mouth: Node3D = _head.get_node("Smile")
@onready var _eye_l: Node3D = _head.get_node("EyeL")
@onready var _eye_r: Node3D = _head.get_node("EyeR")

# Blend the task, speech and wave weights to return continuously to rest.
var _target := Vector3.ZERO
var _pose := Vector3.ZERO
var _time := 0.0
var _reduced := false
var _walking := 0.0


func _ready() -> void:
	_settle()


func set_activity(state: String) -> void:
	match state:
		"working": _target = Vector3.RIGHT
		"speaking": _target = Vector3.UP
		"attention": _target = Vector3.BACK
		_: _target = Vector3.ZERO
	if _reduced and is_node_ready():
		_settle()


func set_reduced_motion(enabled: bool) -> void:
	if _reduced == enabled:
		return
	_reduced = enabled
	if is_node_ready():
		_settle()


func set_walking(amount: float) -> void:
	_walking = amount


func _settle() -> void:
	_pose = _target
	_time = 0.0
	_apply_pose()
	set_process(not _reduced)


func _process(delta: float) -> void:
	var step := delta * gesture_speed
	_time += step
	_pose = _pose.move_toward(_target, 5.0 * step)
	_apply_pose()


func _apply_pose() -> void:
	var walk := 0.0 if _reduced else _walking
	var stationary := 1.0 - walk
	var work := _pose.x * stationary
	var talk := _pose.y * stationary
	var wave := _pose.z * stationary
	var breath := sin(_time * 2.3)
	var syllable := sin(_time * 13.0 + sin(_time * 7.0))
	var tap := sin(_time * 8.0)
	var step := sin(_time * 11.0)
	var bob := .009 * breath + .014 * wave * sin(_time * 6.0) + .034 * walk * absf(step)
	_body.position.y = .39 + bob
	_body.rotation.z = .055 * walk * step
	_head.position.y = .664 + .3 * bob
	_head.rotation = Vector3(
		-.02 + .37 * work - .025 * wave + .075 * talk * sin(_time * 6.5),
		.095 * sin(_time * 1.25) + .07 * work * tap,
		.022 * breath + .045 * wave + .08 * talk * sin(_time * 4.0))
	var blink := smoothstep(.0, .091, absf(fmod(_time, 3.9) - 3.5))
	_eye_l.scale.y = (.09 + .91 * blink) * (1.0 - .18 * work)
	_eye_r.scale.y = _eye_l.scale.y
	_mouth.scale.y = .18 + talk * (.78 + .54 * syllable)

	# Swing out from below the bob and let the hand swing forward in the wave.
	var swing := sin(_time * 7.2)
	var shoulder_rest := (1.0 - wave) * (1.0 - work)
	_left.rotation = Vector3(-1.23 * work - .35 * talk + .28 * walk * step, 0, .19 * (1.0 - work) + .04 * breath)
	_right.position = Vector3(-.169 - .022 * wave,
		.263 - .083 * wave - .041 * shoulder_rest,
		.078 * wave + .035 * shoulder_rest)
	_right.rotation = Vector3(
		(-1.25 + .14 * tap) * work - (.78 + .24 * sin(_time * 5.0)) * talk - (.55 + .17 * swing) * wave - .28 * walk * step,
		-.2 * swing * wave, -.19 * (1.0 - work) - .04 * breath - .52 * talk - (.79 + .13 * swing) * wave)
	_slate.visible = work > .01
	_slate.scale = Vector3.ONE * maxf(.01, work)
	_slate.rotation.x = -.47
	_slate.position = Vector3(0, .16, .15 + .17 * work)
