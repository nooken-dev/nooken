extends RefCounted
## Shoulder travel, elbow plane and wrist attitude for the built-in bearcat.
## The shared two-bone solve still owns the palm, keyboard and item targets.

var spread := .0
var _offset := Vector3.ZERO
var _angles := Vector3.ZERO
var _blend := .0


func _reach(weight: float, shoulder: Vector3, pole: float, wrist: Vector3) -> void:
	_offset += weight * shoulder
	spread += weight * pole
	_angles += weight * wrist
	_blend += weight


func prepare(actor, right: bool, upper: Node3D, hand: Node3D, lap: float) -> void:
	_offset = Vector3.ZERO
	_angles = Vector3.ZERO
	_blend = .0
	spread = .0
	var side := 1. if right else -1.
	# Bring the shoulder forward before the elbow closes. The target of a
	# low reach lies inside the haunch when approached straight down.
	var low: float = (actor._pickup + actor._place) * (1. - actor._carry)
	var tap: float = actor._tap if right else .0
	_reach(low, Vector3(.055, -.031, .057), .81, Vector3(.13, -.18, -.23))
	_reach(tap, Vector3(.039, -.009, .061), 1.07, Vector3(.02, .26, -.15))
	if actor._daily.active:
		var goal: Vector4 = actor._daily.palms[1 if right else 0]
		var high := smoothstep(.21, .41, goal.y / maxf(.001, goal.w))
		_offset += Vector3(.036, -.011 - .027 * high, .049 - .005 * high) * goal.w
		spread += lerpf(.98, .47, high) * goal.w
		_offset.x += .035 * actor._daily._hello[1 if right else 0]
	if right:
		_offset += Vector3(.053, -.006, -.024) * actor._stow
		_reach(lap, Vector3(.024, -.007, .015), 1.13, Vector3(.17, .0, -.18))
		var seated: float = actor._sit * actor._thinking
		_reach(actor._thinking - seated, Vector3(.033, -.005, .042), .82, Vector3(.27, .59, -.16))
		_reach(seated, Vector3(.048, -.003, .038), .525, Vector3(.26, .81, -.235))
		_reach(actor._sleepy, Vector3(.035, -.011, .057), .53, Vector3(.35, .11, .02))
	else:
		_reach(lap, Vector3(.020, -.003, .001), 1.16, Vector3(.22, -.12, .04))
		_reach(actor._thinking, Vector3(.031, -.008, .023), 1.02, Vector3(-.05, -.31, .06))
		_reach(actor._sleepy, Vector3(.036, -.012, .047), .59, Vector3(.16, .55, -.38))
		_reach(actor._checking, Vector3(.026, -.009, .059), 1.39, Vector3(.35, .02, .06))
	_reach(actor._phone, Vector3(.032, -.005, .045), 1.12 if right else .86, Vector3(.17, .27, -.25))
	_reach(actor._carry, Vector3(.036, -.022, .045), 1.19, Vector3(.16, .0, -.21))
	if not actor._desk.view:
		_reach(actor._work, Vector3(.024, -.005, .025), .96, Vector3(.13, .0, -.26))
	else:
		spread += 1.78 * actor._work
	spread *= side
	_offset.x *= side
	upper.position += _offset
	if _blend < .0001: return
	_angles.y *= side
	_angles.z *= side
	hand.basis = hand.basis.slerp(Basis.from_euler(_angles / _blend), minf(_blend, 1.))


# Keep the contact on the chin as the head turns. The opposite paw rests
# across the waist while thinking and cups the cheek when dozing off.
static func chin(head: Transform3D, right: bool, thinking: bool) -> Vector3:
	if thinking:
		return head * Vector3(.110, -.021, .207) if right else Vector3(-.106, .222, .296)
	var palm := Vector3(.100, -.004, .220) if right else Vector3(-.086, .019, .204)
	return head * palm


static func knee(right: bool) -> Vector3:
	return Vector3(.248, .14, .23) if right else Vector3(-.235, .117, .23)
