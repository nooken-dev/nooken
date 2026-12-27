extends RefCounted
## Clearance envelopes in the fitted Rabbit mesh's rest coordinates.

const HEAD_CENTER := Vector3(-.011, 1.127, -.030)
const HEAD_RADII := Vector3(.415, .256, .334)
const TORSO_CENTER := Vector3(-.005, .661, -.024)
const TORSO_RADII := Vector3(.239, .218, .213)
const HIP_CENTER := Vector3(-.006, .454, -.029)
const HIP_RADII := Vector3(.254, .144, .211)
const HEAD_PADS := [.115, .119, .151, .133, .105, .080, .061, .055]
const BODY_PADS := [.0, .0, .0, .089, .090, .084, .081, .066]


static func turns(shoulder: Vector3, elbow: Vector3, wrist: Vector3, palm: Vector3, fingertips: Vector3,
		head: Transform3D, body: Transform3D, side: float) -> Array[Quaternion]:
	var sleeve := elbow - shoulder
	var cuff := wrist - elbow
	var probes := PackedVector3Array([cuff * .29, cuff * .62, cuff, palm - elbow, fingertips - elbow])
	var face_space := head.affine_inverse().translated_local(shoulder)
	var torso_space := body.affine_inverse().translated_local(shoulder)
	if _clear(sleeve, Quaternion.IDENTITY, probes, face_space, torso_space):
		return []

	# Ease both segments towards the same clear arc on every frame. The
	# shoulder stays mounted and each joint keeps its fitted segment length.
	var upper_goal := body.basis * Vector3(.908 * side, -.401, .119)
	var lower_goal := body.basis * Vector3(.860 * side, -.376, .345)
	var upper := Quaternion(sleeve.normalized(), upper_goal.normalized())
	var lower := Quaternion(cuff.normalized(), lower_goal.normalized())
	var lo := .0
	var hi := 1.
	for _refine in 9:
		var middle := (lo + hi) * .5
		var turn_upper := Quaternion.IDENTITY.slerp(upper, middle)
		var turn_lower := Quaternion.IDENTITY.slerp(lower, middle)
		if _clear(turn_upper * sleeve, turn_lower, probes, face_space, torso_space):
			hi = middle
		else:
			lo = middle
	return [Quaternion.IDENTITY.slerp(upper, hi), Quaternion.IDENTITY.slerp(lower, hi)]


static func _clear(sleeve: Vector3, cuff: Quaternion, probes: PackedVector3Array,
		face_space: Transform3D, torso_space: Transform3D) -> bool:
	for i in HEAD_PADS.size():
		var offset := sleeve * minf(1., .54 + .23 * i)
		if i >= 3:
			offset += cuff * probes[i - 3]
		var pad := Vector3.ONE * float(HEAD_PADS[i])
		var from_head := (face_space * offset - HEAD_CENTER) / (HEAD_RADII + pad)
		if from_head.length_squared() < 1.:
			return false
		# The upper sleeve is sewn into the sweater. The cuff and paw
		# should clear it when they swing across the front of the body.
		if i >= 3:
			var point := torso_space * offset
			var width := Vector3.ONE * float(BODY_PADS[i])
			var from_torso := (point - TORSO_CENTER) / (TORSO_RADII + width)
			if from_torso.length_squared() < 1.:
				return false
			var from_hip := (point - HIP_CENTER) / (HIP_RADII + width)
			if from_hip.length_squared() < 1.:
				return false
	return true
