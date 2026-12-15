extends SceneTree

const Sound = preload("res://audio/sound.gd")
var problems: int = 0
var checks: int = 0
var capture: AudioEffectCapture
var sound: Node


func _initialize():
	if DisplayServer.get_name() != "headless":
		printerr("Use --headless --audio-driver Dummy for this isolated mix test.")
		quit(2)
		return
	verify.call_deferred()


func require(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAILED ", label)
		problems += 1


func capture_span(sec: float):
	capture.clear_buffer()
	await create_timer(sec).timeout
	var n := capture.get_frames_available()
	if n < 1:
		return Vector3.ZERO
	var samples = capture.get_buffer(n)
	var peak = 0.
	var power = Vector2.ZERO
	for v: Vector2 in samples:
		power += v * v
		peak = maxf(peak, maxf(absf(v.x), absf(v.y)))
	return Vector3(sqrt(power.x / n), sqrt(power.y / n), peak)


func verify():
	capture = AudioEffectCapture.new()
	capture.buffer_length = 2.
	AudioServer.add_bus_effect(0, capture)
	var defaults=AudioServer.bus_count
	sound = Sound.new()
	root.add_child(sound)
	sound.setup()
	sound.setup()
	require(sound.get_child_count() == 17, "stable pool")
	require(AudioServer.bus_count==defaults+3, "three spatial effects buses")
	for player in sound.deck._players:
		require(player.bus==&"Master","music always bypasses panning")
	var first = await capture_span(.31)
	print("Default stereo RMS, peak ", first)
	require(first.x > .00001 and first.y > .00001, "audible ambience to dummy bus")
	require(not sound.deck.current, "no music until a station is selected")
	for i in sound._loops.size():
		var stream: AudioStreamOggVorbis = sound._loops[i].stream
		require(stream.loop and stream.get_length() >= (9. if i == 4 else 20.), "layer length")
	sound.set_coast(1.)
	sound.set_mix(1., 1., 1.)
	sound.set_night(1.)
	sound.set_places(1.,1.,1.)
	sound.deck.prime("island","day")
	var full = await capture_span(.82)
	print("All layers stereo RMS, peak ", full)
	for layer in sound._loops:
		require(layer.playing and not layer.stream_paused, "layer plays")
	require(full.z < .88 and full.x > .007 and full.y > .007, "mix level")
	require(sound.deck.ready() and sound.deck.position>.1, "island station plays")
	await direction()
	sound.set_mix(1., 0., 0.)
	await capture_span(1.98)
	for layer in sound._loops:
		require(layer.stream_paused or not layer.playing, "layer rests")
	require(sound.deck._players[sound.deck._active].stream_paused, "muted radio pauses")
	for tag in Sound._FX.keys() + ["stamp"]:
		var before: int = sound._cursor
		sound.cue(tag)
		var measured = await capture_span(.17)
		print(tag, " RMS/peak ", measured)
		require(measured.z < .92 and measured.x > .00025 and measured.y > .00025, "cue " + tag)
		require(sound._cursor != before, "voice " + tag)
	for tag in ["grass", "wood", "stone", "sand", "water", "unknown"]:
		var old: int = sound._cursor
		sound.step(tag)
		var measured = await capture_span(.15)
		require(sound._cursor != old, "step " + tag)
		require(measured.x > .0007 and measured.y > .0007, "walk " + tag)
	sound.set_night(0.)
	sound.set_mix(.78, .65, .33)
	sound.cue("bird")
	await capture_span(.22)
	require(sound._bird.playing, "birdsong")
	require(sound.deck._players[sound.deck._active].playing, "resume song")
	sound._bird.stop()
	sound.set_mix(0.,0.,.65)
	await create_timer(1.8).timeout
	for key in Sound.Deck.TRACKS:
		sound.deck.start(key,35.)
		await create_timer(1.32).timeout
		var actual = await capture_span(.31)
		var voice = sound.deck._players[sound.deck._active]
		print("Song ", key, " ", actual)
		require(sound.deck.ready() and sound.deck.current == key and voice.playing and not voice.stream.loop, "decode "+key)
		require(actual.z<.6 and actual.x>.00005 and actual.y>.00005, "music "+key)
	sound.deck.paused=true
	await create_timer(.53).timeout
	sound.deck.seek(31.)
	sound.deck.seek(16.)
	sound.deck.seek(21.)
	var rest=await capture_span(.4)
	require(rest.z<.0001 and absf(sound.deck.position-21.)<.1,"successive paused seeks produce no sound")
	sound.deck.paused=false
	await create_timer(.95).timeout
	var playing=await capture_span(.39)
	var actual_position=sound.deck._players[sound.deck._active].get_playback_position()
	require(playing.x>.0001 and playing.y>.0001,"play after seeking restores stereo")
	require(actual_position>21.5 and actual_position<23.5,"resume decodes the last requested position")
	sound.set_playback("browser",true)
	await create_timer(.52).timeout
	var quiet=await capture_span(.38)
	require(quiet.z<.0001,"silent during browser audio")
	sound.set_playback("browser",false)
	await create_timer(2.05).timeout
	require(sound.deck.media, "a brief speech pause holds the score")
	sound.set_playback("file",true)
	await create_timer(1.68).timeout
	require(sound.deck.media,"local playback still owns the mix")
	sound.set_playback("file",false)
	await create_timer(2.08).timeout
	var renewed=await capture_span(.36)
	require(renewed.x>.0001 and not sound.deck.media,"radio returns after second source stops")
	sound.set_mix(0., 0., 0.)
	var before: int = sound._cursor
	sound.step("grass")
	sound.cue("click")
	require(sound._cursor == before, "mute effects")
	AudioServer.remove_bus_effect(0, 0)
	sound.queue_free()
	await create_timer(.22).timeout
	require(AudioServer.bus_count==defaults,"release private buses")
	print(checks, " checks, ", problems, " failures")
	quit(1 if problems else 0)


func direction():
	var master=capture
	capture=AudioEffectCapture.new()
	capture.buffer_length=1.8
	var index=AudioServer.get_bus_index(sound._loops[4].bus)
	AudioServer.add_bus_effect(index,capture)
	sound.set_places(1.,1.,1.,Vector3(.3,-.61,.04))
	await create_timer(.57).timeout
	var left=await capture_span(.45)
	sound.set_places(1.,1.,1.,Vector3(-.3,.61,-.04))
	await create_timer(.57).timeout
	var right=await capture_span(.45)
	sound.placement.enabled=false
	await create_timer(.67).timeout
	var center=await capture_span(.45)
	print("Positioned printer L/R/disabled RMS ",left," ",right," ",center)
	require(left.x>.0002 and left.x>left.y*1.6,"stepper on the left")
	require(right.y>.0002 and right.y>right.x*1.6,"stepper on the right")
	require(center.x>.0002 and absf(center.x-center.y)<center.x*.03,"directional switch returns to centre")
	AudioServer.remove_bus_effect(index,1)
	sound.placement.enabled=true
	sound.set_places(1.,1.,1.)
	capture=master

