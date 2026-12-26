extends RefCounted
## Short comic sounds for the Atrium's toilets, park and pitch, synthesized from maths like the
## Atrium's own: no recordings and no downloads. Gentle and silly, for a five-year-old.

const RATE := 24000
const KINDS := ["wee", "poo", "flush", "wheee", "kick", "goal", "pop", "splash"]
static var _cache := {}


## The sound as a ready AudioStreamWAV, rendered once.
static func stream(kind: String) -> AudioStreamWAV:
	if not _cache.has(kind): _cache[kind] = wav(samples(kind))
	return _cache[kind]


static func samples(kind: String) -> PackedFloat32Array:
	match kind:
		"wee": return _wee()
		"poo": return _poo()
		"flush": return _flush()
		"wheee": return _wheee()
		"kick": return _kick()
		"goal": return _goal()
		"pop": return _pop()
		"splash": return _splash()
	return PackedFloat32Array()


static func _blank(seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(roundi(RATE * seconds))
	return out


# A repeatable noise source: the Atrium's own linear congruential generator.
class Hiss:
	var state := 91
	func _init(start := 91) -> void: state = start
	func next() -> float:
		state = (state * 1664525 + 1013904223) & 0xffffffff
		return float(state) / 2147483648. - 1.


## A tinkly trickle: hissing water with bright drips on top, 2.2 s.
static func _wee() -> PackedFloat32Array:
	var out := _blank(2.2)
	var noise := Hiss.new(7)
	var low := 0.
	var lower := 0.
	var drip := 0.
	var phase := 0.
	var tone := 2000.
	for i in out.size():
		var t := float(i) / RATE
		var n := noise.next()
		low += (n - low) * .45
		lower += (low - lower) * .08
		var hiss := low - lower
		# A new drip every 70 ms or so, each at its own pitch.
		var cycle := fmod(t, .071)
		if cycle < 1. / RATE:
			tone = 1700. + 900. * (noise.next() * .5 + .5)
			drip = 1.
		drip *= exp(-38. / RATE)
		phase += (tone + 600. * drip) * TAU / RATE
		var envelope := minf(1., minf(t * 6., (2.2 - t) * 3.))
		var wobble := .75 + .25 * sin(TAU * 3.1 * t)
		out[i] = envelope * (.30 * hiss * wobble + .10 * sin(phase) * drip)
	return out


## A little raspberry toot, then plop and a smaller plip, 1.4 s.
static func _poo() -> PackedFloat32Array:
	var out := _blank(1.4)
	var phase := 0.
	for i in out.size():
		var t := float(i) / RATE
		var value := 0.
		if t < .42:
			# The toot: a buzzy low note that flutters and sags.
			var pitch := 118. - 40. * t + 9. * sin(TAU * 27. * t)
			phase += pitch * TAU / RATE
			var saw := fmod(phase / TAU, 1.) * 2. - 1.
			var envelope := minf(1., t * 30.) * minf(1., (.42 - t) * 12.)
			value += .26 * saw * envelope * (.7 + .3 * sin(TAU * 31. * t))
		value += _plop(t - .66, 950., .34)
		value += _plop(t - 1.02, 1400., .18)
		out[i] = value
	return out


# One drop into water: a fast falling sine, like a cartoon "plop".
static func _plop(t: float, start: float, level: float) -> float:
	if t < 0. or t > .22: return 0.
	# Integrated phase of a pitch falling from start to start/5 over 90 ms.
	var pitch_phase := TAU * start * (.2 * t + .024 * (1. - exp(-t / .03)))
	return level * sin(pitch_phase) * minf(1., t * 400.) * exp(-t * 19.)


## A whooshing swirl that gurgles down the pipe and ends in a gloop, 2.1 s.
static func _flush() -> PackedFloat32Array:
	var out := _blank(2.1)
	var noise := Hiss.new(23)
	var low := 0.
	var phase := 0.
	for i in out.size():
		var t := float(i) / RATE
		var n := noise.next()
		var cutoff := .05 + .22 * exp(-t * 1.3)
		low += (n - low) * cutoff
		var swell := minf(1., t * 5.) * exp(-maxf(0., t - .5) * 1.6)
		# Glugs: a bubbling tone that swirls lower and lower.
		var glug := 210. - 70. * t + 70. * sin(TAU * (5.5 - 1.5 * t) * t)
		phase += glug * TAU / RATE
		var bubbles := sin(phase) * (.5 + .5 * sin(TAU * 9. * t)) * minf(1., t * 3.) * exp(-maxf(0., t - 1.3) * 3.)
		out[i] = .55 * low * swell + .13 * bubbles + _plop(t - 1.78, 600., .22)
	return out


## A sing-song "wheee!" down the slide: an "ee" vowel that rises then swoops, 1.3 s.
static func _wheee() -> PackedFloat32Array:
	var out := _blank(1.3)
	var phase := 0.
	for i in out.size():
		var t := float(i) / RATE
		var rise := smoothstep(0., .28, t)
		var fall := smoothstep(.35, 1.3, t)
		var pitch := 430. + 470. * rise - 330. * fall + 14. * sin(TAU * 6. * t) * rise
		phase += pitch * TAU / RATE
		var value := 0.
		# An "ee": strong first partial and a bright band near 2.4 kHz.
		for k in range(1, 9):
			var f := pitch * k
			var weight := exp(-pow((f - 300.) / 260., 2.)) + .55 * exp(-pow((f - 2400.) / 500., 2.)) + .25 / k
			value += weight * sin(phase * k)
		var envelope := minf(1., t * 14.) * minf(1., (1.3 - t) * 4.)
		out[i] = .11 * value * envelope
	return out


## A soft rubber-ball thump, 0.25 s.
static func _kick() -> PackedFloat32Array:
	var out := _blank(.25)
	var noise := Hiss.new(5)
	var phase := 0.
	for i in out.size():
		var t := float(i) / RATE
		phase += (70. + 110. * exp(-t * 30.)) * TAU / RATE
		out[i] = .62 * sin(phase) * exp(-t * 17.) + .18 * noise.next() * exp(-t * 160.)
	return out


## A goal: a happy four-note chime over a short crowd "yay", 1.7 s.
static func _goal() -> PackedFloat32Array:
	var out := _blank(1.7)
	var noise := Hiss.new(41)
	var low := 0.
	var lower := 0.
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in out.size():
		var t := float(i) / RATE
		var n := noise.next()
		low += (n - low) * .3
		lower += (low - lower) * .03
		var crowd := (low - lower) * minf(1., t * 4.) * exp(-maxf(0., t - .4) * 2.2) * (.8 + .2 * sin(TAU * 7. * t))
		var chime := 0.
		for k in notes.size():
			var start := k * .12
			if t < start: continue
			var u := t - start
			var p := fmod(u * notes[k], 1.)
			chime += (4. * absf(p - .5) - 1.) * exp(-u * (3. if k == notes.size() - 1 else 7.)) * minf(1., u * 200.)
		out[i] = .32 * crowd + .16 * chime
	return out


## A bubbly "bloop" as the ball comes back, 0.2 s.
static func _pop() -> PackedFloat32Array:
	var out := _blank(.2)
	var phase := 0.
	for i in out.size():
		var t := float(i) / RATE
		phase += (320. + 900. * t / .2) * TAU / RATE
		out[i] = .34 * sin(phase) * minf(1., t * 300.) * exp(-t * 14.)
	return out


## Hands splashing in the fountain, 0.9 s.
static func _splash() -> PackedFloat32Array:
	var out := _blank(.9)
	var noise := Hiss.new(13)
	var low := 0.
	for i in out.size():
		var t := float(i) / RATE
		low += (noise.next() - low) * .35
		var value := .5 * low * minf(1., t * 60.) * exp(-t * 5.)
		value += _plop(t - .18, 1300., .12) + _plop(t - .37, 1700., .09) + _plop(t - .52, 1100., .08)
		out[i] = value
	return out


static func wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1., 1.) * 32767.))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = bytes
	return sound
