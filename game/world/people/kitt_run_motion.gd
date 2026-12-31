extends RefCounted
## One cycle between consecutive mid-stance poses of the same foot. Both arms
## follow that clock even while the fraction spent on the ground changes.

# The fast walk still has a small jog component on the shared gait.
static func weight(run: float) -> float:
	return clampf((run - .055) / .945, .0, 1.)


# Upper and lower arm pitch in the sagittal plane, then lateral slopes.
static func arm(phase: float, run: float) -> Vector4:
	# Hold the two open silhouettes a little longer and move briskly
	# through the passing pose. The palm follows the elbow.
	var drive := sin(phase + .08 + .18 * run)
	var follow := sin(phase - lerpf(.22, -.085, run))
	var front := smoothstep(.14, 1., follow)
	var pump := drive + .26 * drive * (1. - drive * drive)
	var upper := lerpf(-.17 + .46 * drive, -.562 + 1.126 * pump, run)
	var bend := .86 + .56 * front - .191 * cos(phase)
	var lower := lerpf(.18 + .49 * follow + .12 * front, upper + bend, run)
	# The elbow clears the ribs, then folds as the palm rises towards the
	# midline. Allow the wrist to settle back down just after the elbow.
	var flare := lerpf(.52, .505, run) + .042 * cos(2. * phase)
	var passing := (1. - smoothstep(.0, .67, absf(upper))) * run
	flare += .085 * passing
	var lateral := lerpf(.32 - .16 * front, .38 - .21 * smoothstep(.1, 1.85, lower), run)
	lateral += .06 * passing
	return Vector4(upper, lower, flare, lateral)


# Offsets from the shared rolling footprint. During support the sneaker
# rolls around its contact patch. The free ankle folds up behind the hips
# and comes through low while the opposite knee takes the weight.
static func sprint(stance: float, flight: float) -> Vector3:
	const PLANT := -.111
	var toe := 1. + 3.9 * flight if flight > .0 else stance
	var pitch := .935 * smoothstep(.048, 1.19, toe)
	if flight <= .0:
		return Vector3(pitch, PLANT, .0)
	var t := flight
	# Snap the heel up behind the shorts. Pass the support shoe low
	# and send the opposite knee ahead before opening out for landing.
	var heel := smoothstep(.0, .214, t)
	var pass_by := smoothstep(.278, .734, t)
	var down := smoothstep(.742, 1., t)
	pitch += .445 * heel - 1.38 * smoothstep(.171, .734, t)
	pitch -= .169 * smoothstep(.66, .872, t) * (1. - smoothstep(.872, 1., t))
	var sweep := -.136 * heel + .267 * pass_by - .131 * down
	var rear := smoothstep(.0, .198, t) * (1. - smoothstep(.198, .409, t))
	var front := smoothstep(.498, .725, t) * (1. - smoothstep(.725, 1., t))
	var rise := .096 * rear + .105 * front + .004 * sin(PI * t)
	return Vector3(pitch, sweep + PLANT, rise)
