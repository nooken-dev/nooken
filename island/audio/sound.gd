extends Node
## Local mix for the island. Volume inputs are linear (0 = silent, 1 = authored
## level). Directional layers use private buses scoped to this island.

const DEFAULT_MUSIC := .42
const Config := preload("res://config/game_config.gd")
const Deck := preload("res://audio/deck.gd")
const RECORD_PATH := "res://audio/tidepool.ogg"
const _LAYERS := [
	preload("res://audio/meadow.ogg"),
	preload("res://audio/shore.ogg"),
	preload("res://audio/night.ogg"),
	preload("res://audio/foley/lap.ogg"),
	preload("res://plugins/snapmaker/assets/stepper.ogg"),
]
const _FX := {
	"build": preload("res://audio/fx/build.ogg"),
	"pickup": preload("res://audio/fx/pickup.ogg"),
	"drop": preload("res://audio/fx/drop.ogg"),
	"open": preload("res://audio/fx/open.ogg"),
	"close": preload("res://audio/fx/close.ogg"),
	"success": preload("res://audio/fx/success.ogg"),
	"error": preload("res://audio/fx/error.ogg"),
	"notification": preload("res://audio/fx/notification.ogg"),
	"attention_thunder": preload("res://audio/fx/lantern_thunder.ogg"),
	"attention_lantern": preload("res://audio/fx/click.ogg"),
	"attention_bell": preload("res://audio/fx/attention_bell.ogg"),
	"attention_bubble": preload("res://audio/fx/attention_bubble.ogg"),
	"attention_pop": preload("res://audio/fx/attention_pop.ogg"),
	"attention_swish": preload("res://audio/fx/page.ogg"),
	"attention_snap": preload("res://audio/foley/latch.ogg"),
	"attention_land": preload("res://audio/fx/drop.ogg"),
	"click": preload("res://audio/fx/click.ogg"),
	"page": preload("res://audio/fx/page.ogg"),
	"door": preload("res://audio/fx/door.ogg"),
	"knock": preload("res://audio/fx/knock.ogg"),
	"screen_knock": preload("res://audio/fx/screen_knock.ogg"),
	"doorbell": preload("res://audio/fx/doorbell.ogg"),
	"camera": preload("res://audio/foley/camera.ogg"),
	"connect": preload("res://audio/foley/connect.ogg"),
	"cassette": preload("res://audio/foley/cassette.ogg"),
	"disc": preload("res://audio/foley/disc.ogg"),
	"eject": preload("res://audio/foley/eject.ogg"),
	"latch": preload("res://audio/foley/latch.ogg"),
	"dial": preload("res://audio/foley/dial.ogg"),
	"switch": preload("res://audio/foley/switch.ogg"),
	"satchel": preload("res://audio/foley/satchel.ogg"),
	"print": preload("res://audio/foley/print.ogg"),
	"paper": preload("res://audio/foley/paper.ogg"),
	"hammer": preload("res://audio/foley/hammer.ogg"),
	"masonry": preload("res://audio/foley/masonry.ogg"),
	"plant": preload("res://audio/foley/plant.ogg"),
	"brush": preload("res://audio/foley/brush.ogg"),
}
const _BIRDS := [
	preload("res://audio/fx/bird0.ogg"),
	preload("res://audio/fx/bird1.ogg"),
	preload("res://audio/fx/bird2.ogg"),
	preload("res://audio/fx/bird3.ogg"),
]
const SURFACES:=["grass","sand","stone","wood","water","snow","dirt","rug","wet"]
const SWITCHES:=["felt","maple","porcelain","ink"]
const GREETINGS:=["otter","puffin"]
var switches:Dictionary={}
var footsteps:=1.
var key_level:=.66
var _takes:Dictionary={}
var _last:Dictionary={}
var _key_gap:=0.
var _greet_gap:=0.

const CHIMES:=preload("res://audio/foley/chimes.ogg")
var deck:=Deck.new()
var placement:=preload("res://audio/position.gd").new()
var near_water:=0.
var near_motor:=0.
var web_audio:=false
var file_audio:=false
var working:=false
var _hang:=0.
var _accent:AudioStreamPlayer
var _chime_in:=15.
var _max_garden:=0.
var _rng := RandomNumberGenerator.new()
var _loops: Array[AudioStreamPlayer] = []
var _voices: Array[AudioStreamPlayer] = []
var _bird: AudioStreamPlayer
var _gains := PackedFloat32Array([0., 0., 0., 0., 0.])
var _targets := PackedFloat32Array([0., 0., 0., 0., 0.])
var _cursor := 0
var _step_delay := .0
var _bird_sample := 0
var _bird_delay := 4.0
var _coast := .0
var _night := .0
var _effects := .78
var _ambience := .65
var _music := .0
var _max_pan := .65
var _pause_for_media := true
var _browser_hold := 3.25
var _recording_hold := 1.25
var _media_scale := .055
var _work_scale := .085
var _ambience_blend := 3.9
var _duck_blend := 12.
var _meadow_coast_reduction := .47
var _meadow_night_reduction := .57
var _shore_minimum := .045
var _shore_curve := 1.3
var _night_coast_reduction := .39
var _water_level := .54
var _motor_level := .61
var _chime_level := .45
var _chime_interval := Vector2(59., 102.)
var _bird_interval := Vector2(9.1, 26.5)
var _bird_night_cutoff := .87
var _common_cue_gain := .70
var _cue_gain := .86
var _step_interval := .068
var _key_interval := .032
var _greet_interval := 1.05


func setup() -> void:
	if not _loops.is_empty():
		return
	_rng.randomize()
	_apply_config()
	for label:String in SURFACES+SWITCHES+GREETINGS:
		var batch:Array[AudioStream]=[]
		for i in (3 if label in GREETINGS else 4):
			batch.append(load("res://audio/touch/%s%d.ogg"%[label,i]))
		_takes[label]=batch
	_bird_delay = _rng.randf_range(3.4, 7.7)
	for source: AudioStreamOggVorbis in _LAYERS:
		var local := source.duplicate() as AudioStreamOggVorbis
		local.loop = true
		var layer := _new_player(source.resource_path.get_file().get_basename())
		layer.stream = local
		_loops.append(layer)
	for i in Config.integer("audio.effects", "concurrent_voices", 8, 2, 32):
		_voices.append(_new_player("Effect%d" % i))
	_bird = _new_player("Birdsong")
	_accent = _new_player("Windchimes")
	placement.connect_sources([_loops[3],_loops[4],_accent])
	deck.setup(_new_player("DeckA"),_new_player("DeckB"))
	set_mix(_effects, _ambience, _music)
	Config.watch(self, ["audio.radio", "audio.ducking", "audio.ambience", "audio.effects", "audio.spatial"], _apply_config)


func _apply_config() -> void:
	deck.apply_config()
	_max_pan = Config.number("audio.spatial", "max_pan", .65, 0., 1.)
	placement.response_rate = Config.number("audio.spatial", "pan_response", 10., .1, 40.)
	_pause_for_media = Config.flag("audio.ducking", "pause_for_media", true)
	_browser_hold = Config.number("audio.ducking", "browser_hold_seconds", 3.25, 0., 20.)
	_recording_hold = Config.number("audio.ducking", "recording_hold_seconds", 1.25, 0., 20.)
	_media_scale = Config.number("audio.ducking", "media_ambience_fraction", .055, 0., 1.)
	_work_scale = Config.number("audio.ducking", "workspace_ambience_fraction", .085, 0., 1.)
	_duck_blend = Config.number("audio.ducking", "ambience_duck_response", 12., .1, 60.)
	_ambience_blend = Config.number("audio.ambience", "mix_response", 3.9, .1, 40.)
	_meadow_coast_reduction = Config.number("audio.ambience", "meadow_coast_reduction", .47, 0., 1.)
	_meadow_night_reduction = Config.number("audio.ambience", "meadow_night_reduction", .57, 0., 1.)
	_shore_minimum = Config.number("audio.ambience", "shore_minimum", .045, 0., 1.)
	_shore_curve = Config.number("audio.ambience", "shore_falloff_power", 1.3, .1, 4.)
	_night_coast_reduction = Config.number("audio.ambience", "night_coast_reduction", .39, 0., 1.)
	_water_level = Config.number("audio.ambience", "water_gain", .54, 0., 1.)
	_motor_level = Config.number("audio.ambience", "printer_gain", .61, 0., 1.)
	_chime_level = Config.number("audio.ambience", "chime_gain", .45, 0., 1.)
	_chime_interval = Config.vector2("audio.ambience", "chime_interval_seconds", Vector2(59, 102)).clamp(Vector2.ONE, Vector2(600, 600))
	_bird_interval = Config.vector2("audio.ambience", "bird_interval_seconds", Vector2(9.1, 26.5)).clamp(Vector2.ONE, Vector2(600, 600))
	_bird_night_cutoff = Config.number("audio.ambience", "bird_night_cutoff", .87, 0., 1.)
	_common_cue_gain = Config.number("audio.effects", "common_action_gain", .70, 0., 1.)
	_cue_gain = Config.number("audio.effects", "action_gain", .86, 0., 1.)
	_step_interval = Config.number("audio.effects", "footstep_min_interval_seconds", .068, 0., 1.)
	_key_interval = Config.number("audio.effects", "key_min_interval_seconds", .032, 0., 1.)
	_greet_interval = Config.number("audio.effects", "greeting_min_interval_seconds", 1.05, 0., 10.)
	placement.target = placement.target.clampf(-_max_pan, _max_pan)
	if not _pause_for_media:
		deck.media = false
		_hang = 0.
	elif web_audio or file_audio:
		deck.media = true
		_hang = _browser_hold if web_audio else _recording_hold
	_rebalance()


func _new_player(label: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.volume_db = -80.
	add_child(player)
	return player


func set_mix(effects: float, ambience: float, music: float) -> void:
	_effects = clampf(effects, .0, 1.)
	_ambience = clampf(ambience, .0, 1.)
	_music = clampf(music, .0, 1.)
	deck.volume = _music
	for player in _voices:
		_apply_volume(player)
	_rebalance()


func set_coast(value: float) -> void:
	var next := clampf(value, .0, 1.)
	if not is_equal_approx(next, _coast):
		_coast = next
		_rebalance()


func set_night(value: float) -> void:
	var next := clampf(value, .0, 1.)
	if not is_equal_approx(next, _night):
		_night = next
		_rebalance()


func set_places(water:float, motor:float, garden:float, side:=Vector3.ZERO):
	placement.target=side.clampf(-_max_pan,_max_pan)
	near_water=clampf(water,0.,1.)
	near_motor=clampf(motor,0.,1.)
	_max_garden=clampf(garden,0.,1.)
	if _max_garden>.15 and _chime_in<=0. and not working and not deck.media:
		_chime_in=_rng.randf_range(_chime_interval.x,_chime_interval.y)
		_accent.pitch_scale=_rng.randf_range(.82,1.05)
		_accent.stream=CHIMES
		if _ambience>.01:_accent.play()
	_rebalance()

func set_focus(at_work:bool,allow_music:bool):
	var rest=at_work and not allow_music
	if at_work!=working or rest!=deck.desk:
		working=at_work
		deck.desk=rest
		_rebalance()

func set_playback(source:String,on:bool):
	if source=="browser":web_audio=on
	elif source=="file":file_audio=on
	if _pause_for_media and (file_audio or web_audio):
		# Browser output detection can drop during a pause in speech. Keep
		# both the island and the most recent playhead quiet across that gap.
		_hang=_browser_hold if web_audio else _recording_hold
		if not deck.media:
			deck.media=true
			_rebalance()

func ambience_scale()->float:
	if deck.media:return _media_scale
	return _work_scale if working else 1.

func inserted(kind:String)->void:
	match kind:
		"usb":cue("connect")
		"tape":cue("cassette")
		"disc":cue("disc")
		"photo":cue("print")
		"sheet","paper","mail","pdf":cue("paper")
		_:cue("drop")

func _rebalance() -> void:
	_targets[0] = _ambience * (1. - _meadow_coast_reduction * _coast) * (1. - _meadow_night_reduction * _night)
	_targets[1] = _ambience * lerpf(_shore_minimum, 1., pow(_coast, _shore_curve))
	_targets[2] = _ambience * _night * (1. - _night_coast_reduction * _coast)
	_targets[3] = _ambience * near_water * _water_level
	_targets[4] = _ambience * near_motor * _motor_level
	var scale:=ambience_scale()
	for i in _targets.size():_targets[i]*=scale
	if is_instance_valid(_bird):
		_bird.volume_db = linear_to_db(maxf(.0001, _ambience * (1. - _night) * scale))
		_accent.volume_db = linear_to_db(maxf(.0001, _ambience * _max_garden * scale * _chime_level))


func _process(delta: float) -> void:
	if _loops.is_empty():
		return
	if not web_audio and not file_audio and deck.media:
		_hang-=delta
		if _hang<=0.:
			deck.media=false
			_rebalance()
	deck.tick(delta)
	placement.blend(delta)
	_chime_in=maxf(0.,_chime_in-delta)
	var fade := 1. - exp(-(_duck_blend if deck.media else _ambience_blend) * delta)
	for i in _loops.size():
		var level := lerpf(_gains[i], _targets[i], fade)
		var track := _loops[i]
		if level < .0005:
			if track.playing and not track.stream_paused:
				track.stream_paused = true
			_gains[i] = .0
			continue
		if absf(_gains[i] - _targets[i]) > .00001 or not track.playing:
			_gains[i] = level
			track.volume_db = linear_to_db(level)
			if track.stream_paused:
				track.stream_paused = false
			elif not track.playing:
				track.play()
	_step_delay = maxf(.0, _step_delay - delta)
	_key_gap = maxf(.0, _key_gap - delta)
	_greet_gap = maxf(.0, _greet_gap - delta)
	_bird_delay -= delta
	if _bird_delay <= .0:
		_sing()


func _sing() -> void:
	_bird_delay = _rng.randf_range(_bird_interval.x, _bird_interval.y)
	if working or deck.media or _night >= _bird_night_cutoff or _ambience <= .001 or _bird.playing:
		return
	# The third call is a distant gull and belongs by the sea.
	_bird_sample = (_bird_sample + _rng.randi_range(1, _BIRDS.size() - 1)) % _BIRDS.size()
	if _bird_sample == 2 and _coast < .24:
		_bird_sample = 0
	_bird.pitch_scale = _rng.randf_range(.92, 1.065)
	_bird.stream = _BIRDS[_bird_sample]
	_bird.play()


# Audition the chosen fader without starting playback, changing stations or
# relying on an outdoor bird call being available at this time of day.
func preview_level(channel: String) -> void:
	if not can_process(): return
	setup()
	match channel:
		"master": _play(_FX.click,1.,1.,"preview_master")
		"effects": cue("click")
		"ambience": _play(_BIRDS[0],1.,1.,"preview_ambience")
		"music":
			if deck.quiet(): _play(_FX.success,1.,1.,"preview_music")


func cue(kind: String) -> void:
	if not can_process():return
	setup()
	if kind == "bird":
		_sing()
		return
	var key := "build" if kind == "stamp" else kind
	if not _FX.has(key) or _effects <= .001:
		return
	# Leave musical intervals in tune with the record. Small pitch
	# differences keep repeatable mechanical gestures from sounding identical.
	var pitch := 1.
	if key in ["drop", "open", "close", "page", "door", "camera", "click", "screen_knock", "attention_lantern"]:
		pitch = _rng.randf_range(.945, 1.053)
	# Frequent actions should leave space for music and speech.
	var gain:=_common_cue_gain if key in ["door","pickup","satchel","drop","print","dial","page","attention_thunder"] else _cue_gain
	if key == "attention_lantern": gain = _common_cue_gain * .55
	if key in ["attention_bell", "attention_bubble", "attention_pop", "attention_swish", "attention_snap", "attention_land"]:
		gain = _common_cue_gain * (.41 if key == "attention_bell" else .58)
		pitch = _rng.randf_range(.95, 1.06)
	_play(_FX[key], pitch, gain)


func gust(seconds: float) -> void:
	if _effects > .001 and can_process():
		setup()
		_play(preload("res://audio/fx/gust.ogg"), 1.84 / seconds, .72)


func _take(label:String)->AudioStream:
	var group:Array=_takes[label]
	var pick:=_rng.randi_range(0,group.size()-1)
	if _last.get(label)==pick:
		pick=(pick+_rng.randi_range(1,group.size()-1))%group.size()
	_last[label]=pick
	return group[pick]


func step(surface: String, speed:=2.8) -> void:
	setup()
	if _step_delay > .0 or _effects * footsteps <= .001:
		return
	_step_delay = _step_interval
	var key=surface if surface in SURFACES else "grass"
	var weight:=lerpf(.53,1.,smoothstep(.15,3.1,speed))*_rng.randf_range(.89,1.02)
	_play(_take(key), _rng.randf_range(.953, 1.055), weight, "feet")


func greet(visitor:String):
	if visitor not in GREETINGS or _effects<=.001 or _greet_gap>0. or deck.media:return
	_greet_gap=_greet_interval
	_play(_take(visitor),_rng.randf_range(.961,1.046),.83)


func typing_enabled(corner:String)->bool:
	return switches.get(corner,"") in SWITCHES and _effects*key_level>.001


func keystroke(corner:String):
	if _key_gap>0. or deck.media or not typing_enabled(corner):return
	_key_gap=_key_interval
	_play(_take(switches[corner]),_rng.randf_range(.957,1.041),1.,"keys")


func _apply_volume(voice:AudioStreamPlayer):
	var gain:float=voice.get_meta("gain",1.)
	var level := _effects
	match voice.get_meta("group",""):
		"feet":gain*=footsteps
		"keys":gain*=key_level
		"preview_master":level=1.
		"preview_ambience":level=_ambience
		"preview_music":level=_music
	voice.volume_db=linear_to_db(maxf(.0001,level*gain))


func _play(stream: AudioStream, pitch: float, gain:=1., group:="") -> void:
	if not can_process():return
	for i in _voices.size():
		var slot := (_cursor + i) % _voices.size()
		var voice := _voices[slot]
		if voice.playing:
			continue
		voice.set_meta("gain",gain)
		voice.set_meta("group",group)
		_apply_volume(voice)
		voice.stream = stream
		voice.pitch_scale = pitch
		voice.play()
		_cursor = (slot + 1) % _voices.size()
		break

func _exit_tree() -> void:
	deck.close()
	placement.close()


