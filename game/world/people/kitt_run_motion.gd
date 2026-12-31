extends RefCounted
## One cycle between consecutive mid-stance poses of the same foot. Both arms
## follow that clock even while the fraction spent on the ground changes.

# The fast walk still has a small jog component on the shared gait.
static func weight(run: float) -> float:
	return clampf((run - .055) / .945, .0, 1.)


# Upper and lower arm pitch in the sagittal plane, then lateral slopes.
static func arm(phase: float, run: float) -> Vector4:
	var drive := sin(phase + .08 + .23 * run)
	var follow := sin(phase - lerpf(.22, -.085, run))
	var front := smoothstep(.14, 1., follow)
	var upper := lerpf(-.17 + .46 * drive, -.46 + .96 * drive, run)
	var bend := 1.135 + .25 * front - .071 * cos(phase)
	var lower := lerpf(.18 + .49 * follow + .12 * front, upper + bend, run)
	# The elbow clears the ribs, then folds as the palm rises towards the
	# midline. Allow the wrist to settle back down just after the elbow.
	var flare := lerpf(.52, .54, run) + .042 * cos(2. * phase)
	var passing := (1. - smoothstep(.0, .67, absf(upper))) * run
	flare += .085 * passing
	var lateral := lerpf(.32 - .16 * front, .39 - .24 * smoothstep(.1, 1.85, lower), run)
	lateral += .06 * passing
	return Vector4(upper, lower, flare, lateral)


# Offsets from the shared rolling footprint. During support the sneaker
# rolls around its contact patch. The free ankle folds up behind the hips
# and comes through low while the opposite knee takes the weight.
static func sprint(stance: float, flight: float) -> Vector3:
	const PLANT := -.111
	var push := .935 * smoothstep(.061, 1.079, stance)
	if flight <= .0:
		return Vector3(push, PLANT, .0)
	var t := flight
	var heel := smoothstep(.0, .28, t)
	var pass_by := smoothstep(.31, .73, t)
	var down := smoothstep(.73, 1., t)
	var pitch := .935 * smoothstep(.061, 1.079, 1. + 3.9 * t)
	pitch += .28 * heel - 1.215 * smoothstep(.23, .79, t)
	var sweep := -.103 * heel + .189 * pass_by - .086 * down
	var drive := smoothstep(.49, .70, t) * (1. - smoothstep(.70, 1., t))
	var rise := .027 * heel * (1. - smoothstep(.25, .47, t)) + .059 * drive + .006 * sin(PI * t)
	return Vector3(pitch, sweep + PLANT, rise)
