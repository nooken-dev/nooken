extends SceneTree

const Sound = preload("res://audio/sound.gd")
const RECORDS := "res://audio/records/songs"
var problems: int = 0
var checks: int = 0
var capture: AudioEffectCapture
var sound: Node
var record := AudioStreamPlayer.new()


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
	require(sound.get_child_count() == 15, "stable effects pool")
	# Files now play through the native media transport (playback_test.gd).
	# Use the bundled recordings directly to measure the dummy stereo bus.
	root.add_child(record)
	require(AudioServer.bus_count==defaults+3, "three spatial effects buses")
	require(record.bus==&"Master","music bypasses positional effects")
	var first = await capture_span(.31)
	print("Default stereo RMS, peak ", first)
	require(first.x > .00001 and first.y > .00001, "audible ambience to dummy bus")
	require(not record.playing, "no music until a recording is selected")
	for i in sound._loops.size():
		var stream: AudioStreamOggVorbis = sound._loops[i].stream
		require(stream.loop and stream.get_length() >= (9. if i == 4 else 20.), "layer length")
	sound.set_coast(1.)
	sound.set_mix(1., 1.)
	sound.set_night(1.)
	sound.set_places(1.,1.,1.)
	record.stream = AudioStreamOggVorbis.load_from_file(RECORDS.path_join("cove.ogg"))
	record.volume_linear = .33
	record.play()
	var full = await capture_span(.82)
	print("All layers stereo RMS, peak ", full)
	for layer in sound._loops:
		require(layer.playing and not layer.stream_paused, "layer plays")
	require(full.z < .88 and full.x > .007 and full.y > .007, "mix level")
	require(record.playing and record.get_playback_position()>.1, "island recording plays")
	await direction()
	sound.set_mix(1., 0.)
	record.stream_paused = true
	await capture_span(1.98)
	for layer in sound._loops:
		require(layer.stream_paused or not layer.playing, "layer rests")
	require(record.stream_paused, "the recording stays paused while effects play")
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
	sound.set_mix(.78, .65)
	record.stream_paused = false
	sound.cue("bird")
	await capture_span(.22)
	require(sound._bird.playing, "birdsong")
	require(record.playing and not record.stream_paused, "resume recording")
	sound._bird.stop()
	sound.set_mix(0.,0.)
	await create_timer(1.8).timeout
	await check_recordings()
	await check_ducking()
	sound.set_mix(0., 0.)
	var before: int = sound._cursor
	sound.step("grass")
	sound.cue("click")
	require(sound._cursor == before, "mute effects")
	AudioServer.remove_bus_effect(0, 0)
	record.queue_free()
	sound.queue_free()
	await create_timer(.22).timeout
	require(AudioServer.bus_count==defaults,"release private buses")
	print(checks, " checks, ", problems, " failures")
	quit(1 if problems else 0)


func check_recordings():
	var count := 0
	for file in DirAccess.get_files_at(RECORDS):
		if not file.ends_with(".ogg"): continue
		var stream := AudioStreamOggVorbis.load_from_file(RECORDS.path_join(file))
		require(stream != null and not stream.loop and stream.get_length() > 35., "decode " + file)
		if stream == null: continue
		count += 1
		record.stream = stream
		record.play(35.)
		var actual = await capture_span(.31)
		require(record.playing and actual.z<.6 and actual.x>.00005 and actual.y>.00005, "music " + file)
	require(count > 0, "the staged project contains recordings")
	record.stream_paused = true
	# A pause request starts a fade. A mix can already be in progress, so
	# observe two completed mixes before seeking the same decoder directly.
	capture.clear_buffer()
	var deadline := Time.get_ticks_msec() + 1500
	for _mix in 2:
		var previous := capture.get_pushed_frames()
		while previous == capture.get_pushed_frames():
			if Time.get_ticks_msec() >= deadline:
				require(false, "audio mixer settles the paused recording")
				record.stop()
				return
			await process_frame
	# AudioStreamPlayer.seek ignores requests on a paused player. Exercise
	# the decoder's seek while the transport remains paused.
	var playback := record.get_stream_playback()
	for target in [31., 16., 21.]:
		playback.seek(target)
	await create_timer(.2).timeout
	var rest = await capture_span(.4)
	require(rest.z<.0001 and absf(record.get_playback_position()-21.)<.1, "successive paused seeks produce no sound")
	record.stream_paused = false
	await create_timer(.95).timeout
	var playing = await capture_span(.39)
	var position = record.get_playback_position()
	require(playing.x>.0001 and playing.y>.0001, "play after seeking restores stereo")
	require(position>21.5 and position<23.5, "resume decodes the last requested position")
	record.stop()


func check_ducking():
	sound.set_mix(0., .65)
	sound.set_focus(true)
	var workspace_level: float = sound.ambience_scale()
	require(workspace_level > 0. and workspace_level < 1., "Work Focus lowers the ambience")
	sound.set_playback(true)
	await create_timer(.8).timeout
	var quiet = await capture_span(.38)
	require(sound.media_ducked and sound.ambience_scale() < workspace_level, "media takes precedence over Work Focus")
	sound.set_playback(false)
	await create_timer(.3).timeout
	require(sound.media_ducked, "a brief speech pause keeps the mix quiet")
	sound.set_playback(true)
	sound.set_focus(false)
	await create_timer(1.68).timeout
	require(sound.media_ducked, "leaving Work Focus keeps active media in control")
	sound.set_playback(false)
	await create_timer(2.08).timeout
	var renewed = await capture_span(.36)
	require(renewed.x>quiet.x and renewed.y>quiet.y and not sound.media_ducked, "ambience returns after media stops")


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

