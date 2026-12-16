extends Node
## Original samples are synthesized once by tools/soundscape.py. All sound
## nodes are children of the landscape and stop processing when it sleeps.
var pass_wind := AudioStreamPlayer.new()
var shoes := AudioStreamPlayer.new()
var desk := AudioStreamPlayer.new()
var stone := preload("res://sound/stone.wav")
var dust := preload("res://sound/dust.wav")
var _step := -1
var _landing := false
var _workspace := 0
var _random := RandomNumberGenerator.new()


func _ready() -> void:
	var wind: AudioStreamOggVorbis = preload("res://sound/pass.ogg")
	wind.loop = true
	pass_wind.stream = wind
	pass_wind.volume_db = -20.0
	add_child(pass_wind)
	pass_wind.play()
	shoes.volume_db = -17.0
	shoes.max_polyphony = 2
	add_child(shoes)
	desk.stream = preload("res://sound/brass.wav")
	desk.max_polyphony = 2
	desk.volume_db = -32.0
	add_child(desk)
	_random.seed = 2720


func location(index: int) -> void:
	if ending or _workspace == index:
		return
	_workspace = index
	desk.pitch_scale = [1.0,1.12246,1.4983][index]
	if can_process():
		desk.play()


func step(phase: float, speed: float, on_floor: bool, masonry: bool) -> void:
	if ending:
		return
	if not on_floor:
		_landing = true
		return
	var side := int(phase>=0.5)
	if _landing or (_step!=side and speed>0.69):
		shoes.stream = stone if masonry else dust
		shoes.pitch_scale = _random.randf_range(0.88,1.11)
		shoes.volume_db = -15.0 if _landing else (-21.0+0.64*speed)
		shoes.play()
	_step = side
	_landing = false


var ending := false


func finish(code := 0) -> void:
	if ending:
		return
	ending = true
	var live: Array[WeakRef] = []
	for player: AudioStreamPlayer in [pass_wind,shoes,desk]:
		if player.has_stream_playback():
			live.append(weakref(player.get_stream_playback()))
		player.stop()
		player.stream = null
	# The mixer can retain a playing stream across several frames, including
	# in the dummy driver. Wait for those references, with a wall-clock limit
	# for an unplugged or stalled sound device.
	var limit := Time.get_ticks_msec()+580
	while Time.get_ticks_msec()<limit and live.any(func(ref: WeakRef):return ref.get_ref()!=null):
		await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(code)
