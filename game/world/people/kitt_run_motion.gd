extends RefCounted
## Mixamo Run sampled from the three.js Skeletal Animation Blending example.
## Each half is aligned to heel strike and adapted to Kitt’s shorter limbs.
## The island keeps the original foot contact and root movement.

# Upper arm pitch, forearm pitch, chest yaw, and chest lean in radians.
const POSES := [
	Vector4(-0.53798, 0.89686, -0.31668, 0.14888),
	Vector4(-0.34615, 1.05698, -0.1593, 0.1784),
	Vector4(-0.12146, 1.20126, 0.00441, 0.20318),
	Vector4(0.05848, 1.30548, 0.16249, 0.21196),
	Vector4(0.16714, 1.40615, 0.31059, 0.2079),
	Vector4(0.23879, 1.52109, 0.43725, 0.19377),
	Vector4(0.30041, 1.63221, 0.53468, 0.17501),
	Vector4(0.35478, 1.72061, 0.59897, 0.15543),
	Vector4(0.37714, 1.75747, 0.62577, 0.13866),
	Vector4(0.34487, 1.70339, 0.60813, 0.12716),
	Vector4(0.26118, 1.57053, 0.54773, 0.12442),
	Vector4(0.14211, 1.3988, 0.44979, 0.13065),
	Vector4(0.00421, 1.2178, 0.31668, 0.14888),
	Vector4(-0.13036, 1.0578, 0.1593, 0.1784),
	Vector4(-0.25806, 0.92843, -0.00441, 0.20318),
	Vector4(-0.39246, 0.81993, -0.16249, 0.21196),
	Vector4(-0.53188, 0.7293, -0.31059, 0.2079),
	Vector4(-0.64414, 0.65495, -0.43725, 0.19377),
	Vector4(-0.72672, 0.59534, -0.53468, 0.17501),
	Vector4(-0.78223, 0.55022, -0.59897, 0.15543),
	Vector4(-0.81033, 0.54, -0.62577, 0.13866),
	Vector4(-0.80613, 0.55383, -0.60813, 0.12716),
	Vector4(-0.76364, 0.62847, -0.54773, 0.12442),
	Vector4(-0.67577, 0.74759, -0.44979, 0.13065),
]

# Pelvis height adjustment in metres at the same phase.
const RISE := [
	-0.00224, -0.00585, -0.00789, -0.00748, -0.00473, -0.00084,
	0.00281, 0.00553, 0.00695, 0.00686, 0.0051, 0.0018,
	-0.00224, -0.00585, -0.00789, -0.00748, -0.00473, -0.00084,
	0.00281, 0.00553, 0.00695, 0.00686, 0.0051, 0.0018,
]


static func pose(phase: float) -> Vector4:
	var at := fposmod(phase, 1.) * POSES.size()
	var index := int(at)
	return POSES[index].lerp(POSES[(index + 1) % POSES.size()], at - index)


static func height(phase: float) -> float:
	var at := fposmod(phase, 1.) * RISE.size()
	var index := int(at)
	return lerpf(RISE[index], RISE[(index + 1) % RISE.size()], at - index)


# Forward and vertical shape of the recorded swing, scaled at the foot.
const SWING := [
	Vector2(-0, 0),
	Vector2(-0.00642, 0.02707),
	Vector2(-0.02795, 0.1866),
	Vector2(-0.02393, 0.47402),
	Vector2(0.04323, 0.75),
	Vector2(0.13861, 0.84459),
	Vector2(0.21643, 0.72323),
	Vector2(0.28795, 0.47958),
	Vector2(0.3106, 0.24993),
	Vector2(0.19769, 0.11587),
	Vector2(0.08101, 0.04055),
	Vector2(0.01292, 0.00409),
	Vector2(0, 0),
]


static func recovery(phase: float) -> Vector2:
	var at := clampf(phase, .0, 1.) * (SWING.size() - 1)
	var index := mini(int(at), SWING.size() - 2)
	return SWING[index].lerp(SWING[index + 1], at - index)
