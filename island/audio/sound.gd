extends Node
## Local mix for the island. Volume inputs are linear (0 = silent, 1 = authored
## level). Directional layers use private buses scoped to this island.

const DEFAULT_MUSIC := .42
const Deck := preload("res://audio/deck.gd")
const RECORD_PATH := "res://audio/tidepool.ogg"
const _LAYERS := [
	preload("res://audio/meadow.ogg"),
	preload("res://audio/shore.ogg"),
	preload("res://audio/night.ogg"),
	preload("res://audio/foley/lap.ogg"),
	preload("res://audio/foley/stepper.ogg"),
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
	"click": preload("res://audio/fx/click.ogg"),
	"page": preload("res://audio/fx/page.ogg"),
	"door": preload("res://audio/fx/door.ogg"),
	"knock": preload("res://audio/fx/knock.ogg"),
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


func setup() -> void:
	if not _loops.is_empty():
		return
	_rng.randomize()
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
	for i in 8:
		_voices.append(_new_player("Effect%d" % i))
	_bird = _new_player("Birdsong")
	_accent = _new_player("Windchimes")
	placement.connect_sources([_loops[3],_loops[4],_accent])
	deck.setup(_new_player("DeckA"),_new_player("DeckB"))
	set_mix(_effects, _ambience, _music)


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
	placement.target=side.clampf(-.65,.65)
	near_water=clampf(water,0.,1.)
	near_motor=clampf(motor,0.,1.)
	_max_garden=clampf(garden,0.,1.)
	if _max_garden>.15 and _chime_in<=0. and not working and not deck.media:
		_chime_in=_rng.randf_range(59.,102.)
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
	if file_audio or web_audio:
		# Browser output detection can drop during a pause in speech. Keep
		# both the island and the most recent playhead quiet across that gap.
		_hang=3.25 if web_audio else 1.25
		if not deck.media:
			deck.media=true
			_rebalance()

func ambience_scale()->float:
	if deck.media:return .055
	return .085 if working else 1.

func inserted(kind:String)->void:
	match kind:
		"usb":cue("connect")
		"tape":cue("cassette")
		"disc":cue("disc")
		"photo":cue("print")
		"sheet","paper","mail","pdf":cue("paper")
		_:cue("drop")

func _rebalance() -> void:
	_targets[0] = _ambience * (1. - .47 * _coast) * (1. - .57 * _night)
	_targets[1] = _ambience * lerpf(.045, 1., pow(_coast, 1.3))
	_targets[2] = _ambience * _night * (1. - .39 * _coast)
	_targets[3] = _ambience * near_water * .54
	_targets[4] = _ambience * near_motor * .61
	var scale:=ambience_scale()
	for i in _targets.size():_targets[i]*=scale
	if is_instance_valid(_bird):
		_bird.volume_db = linear_to_db(maxf(.0001, _ambience * (1. - _night) * scale))
		_accent.volume_db = linear_to_db(maxf(.0001, _ambience * _max_garden * scale * .45))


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
	var fade := 1. - exp((-12. if deck.media else -3.9) * delta)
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
	_bird_delay = _rng.randf_range(9.1, 26.5)
	if working or deck.media or _night >= .87 or _ambience <= .001 or _bird.playing:
		return
	# The third call is a distant gull and belongs by the sea.
	_bird_sample = (_bird_sample + _rng.randi_range(1, _BIRDS.size() - 1)) % _BIRDS.size()
	if _bird_sample == 2 and _coast < .24:
		_bird_sample = 0
	_bird.pitch_scale = _rng.randf_range(.92, 1.065)
	_bird.stream = _BIRDS[_bird_sample]
	_bird.play()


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
	if key in ["drop", "open", "close", "page", "door", "camera", "click"]:
		pitch = _rng.randf_range(.945, 1.053)
	# Frequent actions should leave space for music and speech.
	var gain:=.70 if key in ["door","pickup","satchel","drop","print","dial","page"] else .86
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
	_step_delay = .068
	var key=surface if surface in SURFACES else "grass"
	var weight:=lerpf(.53,1.,smoothstep(.15,3.1,speed))*_rng.randf_range(.89,1.02)
	_play(_take(key), _rng.randf_range(.953, 1.055), weight, "feet")


func greet(visitor:String):
	if visitor not in GREETINGS or _effects<=.001 or _greet_gap>0. or deck.media:return
	_greet_gap=1.05
	_play(_take(visitor),_rng.randf_range(.961,1.046),.83)


func typing_enabled(corner:String)->bool:
	return switches.get(corner,"") in SWITCHES and _effects*key_level>.001


func keystroke(corner:String):
	if _key_gap>0. or deck.media or not typing_enabled(corner):return
	_key_gap=.032
	_play(_take(switches[corner]),_rng.randf_range(.957,1.041),1.,"keys")


func _apply_volume(voice:AudioStreamPlayer):
	var gain:float=voice.get_meta("gain",1.)
	match voice.get_meta("group",""):
		"feet":gain*=footsteps
		"keys":gain*=key_level
	voice.volume_db=linear_to_db(maxf(.0001,_effects*gain))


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


