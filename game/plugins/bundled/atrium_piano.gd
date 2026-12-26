extends Node
## Any Builder piano from a shared collection can be played, as in the Gideon Atrium:
## walk up and press E, or press P anywhere near one to walk to its bench. The player sits
## on the bench with both hands on the keys, and an on-screen keyboard shows the letters:
## A W S E D F T G Y H U J K play one octave from middle C, and each key lights as it
## sounds. The tune from the Atrium plays by itself as you sit down (T starts or stops it).
## Escape, P, Space, the arrow keys or walking away stands up. A character standing nearby
## sits down beside the player and answers each phrase an octave lower.

const ID := "puffin.atrium_piano"
const MANIFEST := {"id": ID, "name": "Playable piano", "version": "1.0.0", "min_game_version": "1.6.0",
	"description": "Walk up to a Builder piano and press E (or P) to sit and play it with your keyboard.",
	"permissions": []}
const BADGE := "radio"

const KEYS := "awsedftgyhujk"
const RATE := 22050
const VOICES := 14
const REACH := 3.2
## The Builder piano's bench top, and where the palms rest on its keys, in the keys' frame:
## the white key tops, how far in from their front edge, and half the gap between the hands.
const BENCH := .388
const KEY_TOP := .655
const KEY_REACH := .1
const HAND := .13
## Partials of a struck string: frequency multiple, level and decay time in seconds.
const PARTIALS := [[1., .46, 2.6], [2.002, .24, 1.6], [3.006, .097, .93], [4.014, .06, .6], [6.032, .04, .23]]

var _app
var _manager
var playing := ""
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var notes_played := 0
static var _notes: Array[AudioStreamWAV] = []
var _rendering := -1
## Where the player sits: the bench of a Builder piano, or a place's Spot_piano marker.
var seat := Transform3D()
## The keys' frame (+Z towards the bench) and the bench top above the floor, in metres.
var keys_frame := Transform3D()
var _framed := false
var bench := BENCH
var _from := Vector3.ZERO
var _sit := 0.
var _keys: Node3D
var _held: Array[float] = []
## A character playing along, the notes waiting for their answer, and how many they played.
var partner: Node3D
var _partner_rest := Transform3D()
var _phrase: Array[Dictionary] = []
var _answer: Array[Dictionary] = []
var _quiet := 0.
var echoes := 0
const BLACK := [1, 3, 6, 8, 10]
const NAMES := ["C4", "C♯4", "D4", "D♯4", "E4", "F4", "F♯4", "G4", "G♯4", "A4", "A♯4", "B4", "C5"]
## The Atrium's tune (music.ts): one note every STEP seconds, -1 a rest.
const MELODY := [0, 4, 7, 9, 7, 4, 2, -1, 5, 9, 12, 11, 7, 5, 4, -1, 2, 5, 9, 7, 4, 2, 0, -1]
const STEP := .275
const LIT := .19
## Whether the tune is playing, the next step, and how many tunes have finished.
var tune := false
var _tune_step := 0
var _tune_wait := 0.
var tunes := 0
## Notes the tune has played since it last started.
var tune_notes := 0
## The on-screen keyboard while seated, and its key buttons in note order.
var overlay: PanelContainer
var key_buttons: Array[Button] = []
var _tune_button: Button
var _styles := {}
const WHITE_INDEX := [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6, 7]


static func is_piano(kind: String) -> bool:
	return kind.begins_with("shared.") and kind.ends_with(".piano")


static func note_for(key: Key) -> int:
	var name := OS.get_keycode_string(key).to_lower()
	return KEYS.find(name) if name.length() == 1 else -1


static func frequency(note: int) -> float:
	return 440. * pow(2., (note - 9) / 12.)


func activate(app, manager) -> void:
	process_priority = 10
	_app = app
	_manager = manager
	manager.add_hook(ID, &"object_action", _object_action)
	manager.add_hook(ID, &"take_keys", _shortcut)
	manager.add_hook(ID, &"hold_walking", func() -> bool: return playing != "")
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = -6.
		add_child(voice)
		_pool.append(voice)

func deactivate() -> void:
	stop()


func _object_action(id: String) -> Dictionary:
	var item: Dictionary = _app.db.objects.get(id, {})
	if not is_piano(item.get("kind", "")): return {}
	# The player is near a piano: prepare the notes now, so the first keys played are heard.
	_warm()
	if playing == id: return {"world_label": "Stand up", "use": stop}
	return {"world_label": "Play piano", "use": start.bind(id)}


func start(id: String) -> void:
	if not _app.stage.nodes.has(id): return
	var data: Dictionary = _app.stage.boxes.get(id, {})
	var frame := Transform3D(Basis(), _app.stage.nodes[id].global_position)
	var box := AABB(Vector3(-.97, 0., -.62), Vector3(1.94, 1.4, 1.25))
	if data.has("inv"):
		frame = (data.inv as Transform3D).affine_inverse()
		box = data.box
	# The model is 1.94 m wide with its bench at the front (+Z), as in the Atrium. Two people
	# fit on the bench: the player sits right of centre, a second player on the left.
	var s := box.size.x / 1.94
	var middle := box.get_center()
	var bench := frame * Vector3(middle.x - .17 * s, box.position.y, middle.z + .49 * s)
	_begin(id, Transform3D(frame.basis.orthonormalized() * Basis(Vector3.UP, PI), bench),
		frame * Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(middle.x, box.position.y, middle.z)), BENCH * s)


## Play a piano that is part of a place, sitting at its Spot_piano marker. The keys are
## taken to be half a metre ahead of the marker.
func start_at(marker: Transform3D) -> void:
	var basis := marker.basis.orthonormalized()
	var keys := Transform3D(basis * Basis(Vector3.UP, PI), marker.origin + basis * Vector3(.1, 0., .45))
	_begin("@spot", marker, keys, BENCH)


func _begin(id: String, sit_at: Transform3D, keys: Transform3D, bench_height: float) -> void:
	stop()
	playing = id
	seat = sit_at
	keys_frame = keys
	bench = bench_height
	var player: Node3D = _app.stage.player
	_from = player.global_position
	# Rest the hips on the bench, whatever the character's height, with the feet on the floor.
	if player.has_method("perch"): seat.origin.y += player.perch(bench)
	_sit = 0.
	_framed = false
	_warm()
	_app.stage.player_action = "sit"
	player.set_interest(keys.origin + keys.basis * Vector3(0., .9, 0.))
	_build_keys(keys)
	_build_overlay()
	_invite()
	play_tune(true)


func stop() -> void:
	if not playing: return
	playing = ""
	tune = false
	if is_instance_valid(overlay): overlay.queue_free()
	overlay = null
	key_buttons.clear()
	_phrase.clear()
	_answer.clear()
	if is_instance_valid(_keys): _keys.queue_free()
	_keys = null
	if is_instance_valid(partner):
		_release(partner)
		partner.transform = _partner_rest
	partner = null
	if _app and _app.stage.player:
		_release(_app.stage.player)
		if _app.stage.player.has_method("perch"): _app.stage.player.perch(0.)
		_app.stage.player.set_interest()
		_app.stage.player_action = ""
		var at: Vector2 = _app.db.player
		_app.stage.player.position = Vector3(at.x, _app.stage.altitude(at), at.y)


# Thirteen glowing key tops over the piano's own keys, from middle C. Each lights and
# dips while it sounds.
func _build_keys(frame: Transform3D) -> void:
	_keys = Node3D.new()
	_keys.name = "PianoKeys"
	_held.clear()
	var accent := StandardMaterial3D.new()
	accent.albedo_color = Color("f4b74c")
	accent.emission_enabled = true
	accent.emission = Color("f4b74c")
	accent.emission_energy_multiplier = .6
	var white := .057
	for note in 13:
		var black: bool = note in BLACK
		var key := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = Vector3(white * (.55 if black else .9), .012, .1 if black else .17)
		key.mesh = shape
		key.material_override = accent
		var x: float = -.17 + WHITE_INDEX[note] * white + (white * .5 if black else 0.)
		key.position = Vector3(x, .64 if black else .61, .07 if black else .11)
		key.visible = false
		key.set_meta("rest", key.position)
		_keys.add_child(key)
		_held.append(0.)
	_app.stage.add_child(_keys)
	_keys.global_transform = frame


## Rest both palms on the keys in front of a seated body; `press` dips them a little.
func _hands(body: Node3D, amount: float, press: float) -> void:
	if not "ride" in body: return
	body.ride_grip = grip(body, press)
	body.ride = amount
	body.ride_lean = .08 * amount


## Where a seated body's hands rest on the keys, in its own torso frame as ride_grip takes it:
## half the gap between the palms, the height and the reach.
func grip(body: Node3D, press := 0.) -> Vector3:
	var fallback := Vector3(.17, .29 - .03 * press, .37)
	if not "_part" in body or not body._part.has(&"Body") or not body.get("_model"): return fallback
	var front := keys_frame.affine_inverse() * body.global_position
	var to_body: Transform3D = (body.global_transform * body._model.transform * body._part[&"Body"].transform).affine_inverse()
	var right: Vector3 = to_body * (keys_frame * Vector3(front.x - HAND, KEY_TOP - .025 * press, KEY_REACH))
	var left: Vector3 = to_body * (keys_frame * Vector3(front.x + HAND, KEY_TOP - .025 * press, KEY_REACH))
	var middle := (right + left) * .5
	return Vector3(absf(right.x - left.x) * .5, middle.y, middle.z) if middle.is_finite() else fallback


func _release(body: Node3D) -> void:
	if not is_instance_valid(body) or not "ride" in body: return
	body.ride = 0.
	body.ride_lean = 0.
	if body.has_method("perch"): body.perch(0.)


func key_down(note: int) -> bool:
	return is_instance_valid(_keys) and note >= 0 and note < _held.size() and _held[note] > 0.


# A character standing near the piano sits beside the player and plays along.
func _invite() -> void:
	if not _manager or not _manager.has_method("character_spots"): return
	var spots: Dictionary = _manager.character_spots()
	var best := ""
	var reach := 5.
	for base: String in spots:
		var entry: Dictionary = spots[base]
		if entry.get("area") != _app.db.area: continue
		var d := Vector2(entry.x - seat.origin.x, entry.z - seat.origin.z).length()
		if d < reach:
			reach = d
			best = base
	if best: join(_manager.idle_character(best))


func join(body: Node3D) -> void:
	if not is_instance_valid(body) or not playing: return
	partner = body
	_partner_rest = body.transform
	var basis := seat.basis.orthonormalized()
	var at := seat.origin + basis * Vector3(-.41 * keys_frame.basis.get_scale().x, 0., 0.)
	at.y = keys_frame.origin.y + (body.perch(bench) if body.has_method("perch") else 0.)
	partner.global_transform = Transform3D(basis, at)


func strike(note: int, by_tune := false) -> void:
	if note < 0 or note > 12 or not playing: return
	_warm()
	if _notes.size() < 13: return
	_sound(note, 1.)
	notes_played += 1
	if note < _held.size(): _held[note] = LIT
	if is_instance_valid(partner) and not by_tune:
		_phrase.append({"note": note, "at": _quiet})
		_quiet = 0.
	var keys: Vector3 = _keys.global_position + Vector3.UP * .6 if is_instance_valid(_keys) else Vector3.INF
	_app.stage.player.gesture("tap", keys)


func _sound(note: int, pitch: float) -> void:
	var voice := _pool[_next]
	_next = (_next + 1) % _pool.size()
	voice.stream = _notes[note]
	voice.pitch_scale = pitch
	voice.play()


## Render the notes on a worker thread the first time a piano is played.
func _warm() -> void:
	if _notes.size() == 13: return
	if _rendering < 0:
		_rendering = WorkerThreadPool.add_task(func(): _set_notes.call_deferred(render_notes()))


func _set_notes(notes: Array[AudioStreamWAV]) -> void:
	_notes = notes
	_rendering = -1


## One octave of struck-string notes from middle C, rendered once as 16-bit mono.
static func render_notes() -> Array[AudioStreamWAV]:
	var notes: Array[AudioStreamWAV] = []
	var length := int(RATE * 2.)
	for note in 13:
		var f := frequency(note)
		var data := PackedByteArray()
		data.resize(length * 2)
		for i in length:
			var t := float(i) / RATE
			var sample := 0.
			var attack := minf(1., t / .006)
			for partial: Array in PARTIALS:
				sample += partial[1] * attack * exp(-t * 6.9 / partial[2]) * sin(TAU * f * partial[0] * t)
			data.encode_s16(i * 2, int(clampf(sample * .7, -1., 1.) * 32767.))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = RATE
		wav.data = data
		notes.append(wav)
	return notes


func _shortcut(event: InputEventKey) -> bool:
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return false
	if not playing:
		if event.echo or not _bound(event, "atrium_piano", KEY_P): return false
		return go_to_piano()
	if event.keycode in [KEY_SPACE, KEY_ESCAPE, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_P]:
		stop()
		return true
	if event.keycode == KEY_T:
		if not event.echo: play_tune(not tune)
		return true
	var note := note_for(event.keycode)
	if note < 0: return false
	if not event.echo: strike(note)
	return true


func _exit_tree() -> void:
	if _rendering >= 0: WorkerThreadPool.wait_for_task_completion(_rendering)


func _process(delta: float) -> void:
	if not playing: return
	var gone := false
	if playing == "@spot": gone = Vector2(_app.db.player.x - seat.origin.x, _app.db.player.y - seat.origin.z).length() > REACH
	else:
		gone = not _app.db.objects.has(playing) or not _app.stage.nodes.has(playing) \
			or _from.distance_to(_app.stage.nodes[playing].global_position) > REACH
	if _app.mode != "" or gone or _app.stage.driving.active:
		stop()
		return
	# Sit on the bench, facing the keys.
	var player: Node3D = _app.stage.player
	_sit = minf(1., _sit + delta * 2.55)
	player.global_position = _from.lerp(seat.origin, smoothstep(0., 1., _sit))
	player.rotation.y = seat.basis.get_euler().y
	_app.stage.player_action = "sit"
	# Once seated the camera comes round to the keys, as the Atrium's piano view does.
	if _sit >= 1. and not _framed:
		_framed = true
		frame_camera()
	# Hands on the keys, dipping as each note sounds.
	var press := 0.
	for held in _held: press = maxf(press, held / LIT)
	_hands(player, smoothstep(.4, 1., _sit), press)
	_tune_tick(delta)
	_paint_overlay()
	if is_instance_valid(_keys):
		for note in _held.size():
			_held[note] = maxf(0., _held[note] - delta)
			var key: MeshInstance3D = _keys.get_child(note)
			key.visible = _held[note] > 0.
			key.position = key.get_meta("rest") - Vector3.UP * (.008 if key.visible else 0.)
	if is_instance_valid(partner):
		_hands(partner, 1., clampf(_quiet * 4., 0., 1.) if _answer else 0.)
		if partner.has_method("pose"): partner.pose(0., "sit", delta, true, 1.)
		_quiet += delta
		if _answer.is_empty() and _phrase and _quiet > 1.:
			_answer = _phrase.slice(-8)
			_answer[0].at = .2
			_phrase.clear()
		if _answer:
			_answer[0].at -= delta
			if _answer[0].at <= 0.:
				var echo: Dictionary = _answer.pop_front()
				if _notes.size() == 13: _sound(echo.note, .5)
				echoes += 1
				if partner.has_method("gesture"): partner.gesture("tap", _keys.global_position if is_instance_valid(_keys) else Vector3.INF)


## Look at the player and the keys from in front and to one side, close enough to see the hands.
## Turning the view or standing up hands the camera back.
func frame_camera() -> void:
	var stage = _app.stage
	if not stage.has_method("frame_screens"): return
	var s := keys_frame.basis.get_scale().x
	var toward := (keys_frame.basis.orthonormalized() * Vector3(sin(.8), 0., cos(.8))).normalized()
	var focus := keys_frame * Vector3(0., .82, .22)
	frame_view(atan2(toward.x, toward.z), focus, 2.9 * s, 21.)


## Hold the camera on `focus`. The stage puts the walking body back on its standing spot
## each frame before the seat moves it, so the view is kept for that spot.
func frame_view(angle: float, focus: Vector3, distance: float, pitch: float) -> void:
	var stage = _app.stage
	stage.frame_screens(angle, focus, distance, pitch)
	var at: Vector2 = _app.db.player
	if stage.screen_view: stage.screen_view.at = Vector3(at.x, stage.altitude(at), at.y)


## Whether `event` is the shortcut `id`, following the player's own Keyboard settings.
func _bound(event: InputEventKey, id: String, key: Key) -> bool:
	var keys = _app.monitors.workspace.keys if _app and _app.feeds.nested else null
	if keys and keys.bindings and keys.bindings.rows.has(id):
		return keys.bindings.lookup(event) == id
	return event.keycode == key and not event.shift_pressed


## The nearest piano in this place: a Builder piano's id, or "" when there is none.
func nearest_piano() -> String:
	var db = _app.db
	var best := ""
	var reach := INF
	for id: String in db.objects:
		var item: Dictionary = db.objects[id]
		if item.get("area") != db.area or item.get("holder") or item.get("packed", false): continue
		if not is_piano(item.get("kind", "")) or not _app.stage.nodes.has(id): continue
		var d := Vector2(item.x, item.z).distance_to(db.player)
		if d < reach:
			reach = d
			best = id
	return best


## P, as in the Atrium: walk to the piano's bench and sit down. A place's own piano
## (a Spot_piano marker) is used where you stand. False when there is no piano here.
func go_to_piano() -> bool:
	var stage = _app.stage
	if stage.driving.active or not stage.player.visible or _app.mode != "": return false
	var id := nearest_piano()
	if id:
		_app.use_world(id)
		return true
	var world = _manager.plugin("puffin.atrium_world") if _manager else null
	if world:
		for part: Dictionary in world.spots:
			if part.kind == "piano" and is_instance_valid(part.node):
				start_at(part.node.global_transform)
				return true
	return false


## Start or stop the Atrium's tune. It plays one note per step and lights each key.
func play_tune(on: bool) -> void:
	tune = on and playing != ""
	_tune_step = 0
	tune_notes = 0
	_tune_wait = 0.


func _tune_tick(delta: float) -> void:
	if not tune: return
	# Wait for the notes to be rendered, so the tune starts with its first note.
	if _notes.size() < 13:
		_warm()
		return
	_tune_wait -= delta
	if _tune_wait > 0.: return
	_tune_wait += STEP
	if _tune_step >= MELODY.size():
		tune = false
		tunes += 1
		return
	var note: int = MELODY[_tune_step]
	_tune_step += 1
	if note >= 0:
		strike(note, true)
		tune_notes += 1


# The on-screen keyboard from the Atrium: Play tune and Stand up over one octave of keys,
# each labelled with its letter. Keys can be clicked as well as typed.
func _build_overlay() -> void:
	const U := preload("res://ui/paint.gd")
	if is_instance_valid(overlay): overlay.queue_free()
	key_buttons.clear()
	if not _app.ui or not _app.ui.play_top: return
	overlay = U.sheet(_app.ui.play_top, U.PAPER, U.R_GROUP, U.MD, U.SM)
	overlay.name = "PianoKeys"
	var body := U.col(overlay, U.SM)
	var top := U.row(body, U.SM)
	_tune_button = U.button(top, L10n.text("Play tune  T"), func(): play_tune(not tune), U.FOG, U.INK, "play", U.COMPACT)
	_tune_button.name = "PianoTune"
	var gap := Control.new()
	top.add_child(gap)
	U.stretch(gap)
	var up := U.button(top, L10n.text("Stand up  Esc"), stop, U.FOG, U.INK, "", U.COMPACT)
	up.name = "PianoStandUp"
	var octave := Panel.new()
	octave.name = "PianoOctave"
	var width := 392.
	var height := 104.
	octave.custom_minimum_size = Vector2(width, height)
	octave.add_theme_stylebox_override("panel", _key_style(Color("182230"), 6))
	body.add_child(octave)
	var white := width / 8.
	var whites := 0
	for note in 13:
		var black: bool = note in BLACK
		var key := Button.new()
		key.name = "PianoKey_" + KEYS[note].to_upper()
		key.text = KEYS[note].to_upper()
		key.tooltip_text = "%s  (%s)" % [NAMES[note], KEYS[note].to_upper()]
		key.focus_mode = Control.FOCUS_NONE
		key.vertical_icon_alignment = VERTICAL_ALIGNMENT_BOTTOM
		key.alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.button_down.connect(strike.bind(note))
		key.set_meta("black", black)
		if black:
			key.size = Vector2(white * .62, height * .58)
			key.position = Vector2(whites * white - key.size.x * .5, 2.)
		else:
			key.size = Vector2(white - 2., height - 4.)
			key.position = Vector2(whites * white + 1., 2.)
			whites += 1
		U.type_size(key, U.CAPTION)
		octave.add_child(key)
		key_buttons.append(key)
	# Black keys sit over the white ones.
	for key in key_buttons:
		if key.get_meta("black"): octave.move_child(key, -1)
	_paint_overlay(true)
	_place_overlay.call_deferred()


func _place_overlay() -> void:
	const U := preload("res://ui/paint.gd")
	if not is_instance_valid(overlay): return
	var band: Control = overlay.get_parent()
	var size := overlay.get_combined_minimum_size()
	overlay.size = size
	# Above the pockets bar when it sits at the bottom, as the Atrium's keys sit above its dock.
	var bottom: float = band.size.y - U.px(U.XL)
	var bar: Control = _app.ui.get("quickbar")
	if is_instance_valid(bar) and bar.is_visible_in_tree():
		var rect: Rect2 = band.get_global_transform().affine_inverse() * bar.get_global_rect()
		if rect.position.y > band.size.y * .5: bottom = minf(bottom, rect.position.y - U.px(U.MD))
	overlay.position = Vector2(roundf((band.size.x - size.x) * .5), roundf(bottom - size.y))


func _key_style(colour: Color, radius := 7, black := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.corner_radius_bottom_left = radius
	box.corner_radius_bottom_right = radius
	box.content_margin_bottom = 6
	box.border_color = Color("182230")
	box.set_border_width_all(1)
	if black: box.shadow_size = 2
	return box


func lit(note: int) -> bool:
	return note >= 0 and note < _held.size() and _held[note] > 0.


func _paint_overlay(force := false) -> void:
	if not is_instance_valid(overlay): return
	if is_instance_valid(_tune_button):
		var words := L10n.text("Stop tune  T") if tune else L10n.text("Play tune  T")
		if _tune_button.text != words:
			_tune_button.text = words
			const U := preload("res://ui/paint.gd")
			U.glyph_icon(_tune_button, "stop" if tune else "play", U.INK)
	if is_instance_valid(overlay) and overlay.get_parent() and not force: _place_overlay()
	for note in key_buttons.size():
		var key := key_buttons[note]
		var black: bool = key.get_meta("black")
		var on := lit(note)
		if not force and key.get_meta("on", false) == on: continue
		key.set_meta("on", on)
		var fill := Color("f4b74c") if on else (Color("182230") if black else Color("fffaf0"))
		var ink := Color("182230") if on or not black else Color("fffaf0")
		for state in ["normal", "hover", "pressed", "focus"]:
			key.add_theme_stylebox_override(state, _key_style(fill if state != "hover" or on else fill.lerp(Color("d6e5ec"), .5), 7, black))
		for colour in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			key.add_theme_color_override(colour, ink)
