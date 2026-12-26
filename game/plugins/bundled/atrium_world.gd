extends Node
## The moving details of a place, as in the Gideon Atrium. A place or Builder model marks
## its parts by name (see the place parts contract in the plugin guide):
##   Spin_<axis>_<rate>[_<n>]      turns at rate/100 rad/s; the optional _<n> tells apart
##                                 like parts, such as four wheels. On a vehicle it runs with
##                                 the engine: wheels with the speed, rotors spin up and down
##   Swing_<axis>_<freq>_<amp>     swings sin(t × freq/100) × amp/100 rad
##   Slide_<id>_<axis>_<dist>      slides dist/100 m open while someone is within 2.5 m
##   Lamp_<id>                     gets its own glowing material, on or off
##   Spot_<kind>_<id>              an empty marker: wc, piano, roof, bay or fuel
##   Ride_<id>                     an empty marker where a ride is boarded
## Numbers are whole hundredths and a leading m means minus. Missing parts are skipped.
## WCs can be used (E), with a busy lamp, water and flush; toilets and basins from a
## Shared Objects collection work the same way. Vehicles get a horn (H), headlights (L),
## turning rotors and wheels, bays to park in and a garage picker (G).

const ID := "puffin.atrium_world"
const MANIFEST := {"id": ID, "name": "Place details", "version": "1.0.0", "min_game_version": "1.6.0",
	"description": "Sliding doors, working toilets, rides, rotors, horns and headlights in places that mark them.",
	"permissions": []}
const BADGE := "travel"

const DOOR_REACH := 2.5
const SPOT_REACH := 1.3
## Use a toilet: sit for SIT_TIME seconds, then it flushes and you step out.
const SIT_TIME := 5.8
const RATE := 24000
const FREE := Color("5ceac3")
const BUSY := Color("ff7547")
const WARM := Color("ffe2a8")
const AXES := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}
const GROUND_KINDS := ["car", "bike", "quad"]
## WC sounds: a comic wee once seated, a poo at POO_AT seconds, and a gurgling flush.
const ComicSounds := preload("res://plugins/bundled/atrium_park/comic_sounds.gd")
const POO_AT := 2.7

var _app
var _manager
## Parsed parts of the current place and its objects.
var spins: Array[Dictionary] = []
var swings: Array[Dictionary] = []
var slides: Array[Dictionary] = []
var lamps: Array[Dictionary] = []
var spots: Array[Dictionary] = []
var rides: Array[Dictionary] = []
var clock := 0.
## What the player is using now: a WC, a basin or a ride. Empty while walking.
var using: Dictionary = {}
var flushes := 0
var horns := 0
var door_sounds := 0
var last_sound := ""
## Why the last fleet car could not take its bay, for QA.
var park_problem := ""
var sword_drawn := false
var _scan_key := ""
var _scan_wait := 0.
## Aircraft engine levels by vehicle id, eased each frame, so rotors spin up and down.
var _engines: Dictionary = {}
var _engines_stepped: Dictionary = {}
var _voice: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _door: AudioStreamPlayer
var _headlights := {}
var _sword: Node3D
static var _sounds := {}


static func number(text: String) -> float:
	var negative := text.begins_with("m")
	var digits := text.substr(1) if negative else text
	if digits.is_empty() or not digits.is_valid_int(): return NAN
	return (-1. if negative else 1.) * int(digits) / 100.


## Read one contract name. Returns {} for anything that is not a part.
static func parse(node_name: String) -> Dictionary:
	var bits := node_name.split("_")
	if bits.size() < 2: return {}
	match bits[0]:
		"Spin":
			# A fourth bit only tells apart parts of the same kind, such as four wheels.
			if bits.size() not in [3, 4] or not AXES.has(bits[1]) or is_nan(number(bits[2])): return {}
			return {"type": "spin", "axis": AXES[bits[1]], "rate": number(bits[2])}
		"Swing":
			if bits.size() != 4 or not AXES.has(bits[1]) or is_nan(number(bits[2])) or is_nan(number(bits[3])): return {}
			return {"type": "swing", "axis": AXES[bits[1]], "freq": number(bits[2]), "amp": number(bits[3])}
		"Slide":
			if bits.size() < 4 or not AXES.has(bits[-2]) or is_nan(number(bits[-1])): return {}
			return {"type": "slide", "id": "_".join(bits.slice(1, -2)), "axis": AXES[bits[-2]], "dist": number(bits[-1])}
		"Lamp":
			return {"type": "lamp", "id": "_".join(bits.slice(1))}
		"Spot":
			if bits.size() < 3: return {}
			return {"type": "spot", "kind": bits[1].to_lower(), "id": "_".join(bits.slice(2))}
		"Ride":
			return {"type": "ride", "id": "_".join(bits.slice(1))}
	return {}


## The key that ties a WC's door, lamp and spot together: "wc_1", "wc1" and "WC_1" all read wc1.
static func link(text: String) -> String:
	return text.to_lower().replace("_", "")


func activate(app, manager) -> void:
	_app = app
	_manager = manager
	process_priority = 10
	manager.add_hook(ID, &"object_action", _object_action)
	manager.add_hook(ID, &"take_keys", _key)
	manager.add_hook(ID, &"hold_walking", func() -> bool: return not using.is_empty())
	manager.register_page(ID, "garage", _garage)
	manager.add_hook(ID, &"player_changed", _dress_sword)
	_dress_sword.call_deferred(app.stage.player if app.stage else null)
	for i in 3:
		var player := AudioStreamPlayer.new()
		player.volume_db = -4.
		add_child(player)
		match i:
			0: _voice = player
			1: _horn = player
			2: _door = player
	_door.volume_db = -12.


func deactivate() -> void:
	_stop_using(false)
	_clear()
	for light: Node in _headlights.values():
		if is_instance_valid(light): light.queue_free()
	_headlights.clear()
	if is_instance_valid(_sword): _sword.queue_free()
	if _app and _app.stage: _app.stage.driving.hint = ""


func _clear() -> void:
	for list: Array in [spins, swings, slides, lamps, spots, rides]: list.clear()


## Collect the parts under `root`. `owner` is the Builder object id they belong to, or "".
func scan(root: Node, owner := "") -> void:
	if not is_instance_valid(root): return
	var queue: Array[Node] = [root]
	while queue:
		var node: Node = queue.pop_back()
		queue.append_array(node.get_children())
		if not node is Node3D: continue
		var part := parse(String(node.name))
		if part.is_empty(): continue
		part.node = node
		part.owner = owner
		part.rest = (node as Node3D).transform
		match part.type:
			"spin": spins.append(part)
			"swing": swings.append(part)
			"slide":
				part.open = 0.
				part.home = (node as Node3D).global_position
				slides.append(part)
			"lamp":
				part.paint = _glow(node)
				part.on = true
				lamps.append(part)
			"spot":
				spots.append(part)
			"ride": rides.append(part)


# Give every mesh under the lamp its own glowing material.
func _glow(node: Node) -> Array[StandardMaterial3D]:
	var paints: Array[StandardMaterial3D] = []
	var found: Array = [node]
	found.append_array(node.find_children("*", "MeshInstance3D", true, false))
	for item in found:
		var mesh := item as MeshInstance3D
		if not mesh or not mesh.mesh: continue
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as BaseMaterial3D
			var paint := (source.duplicate() if source else StandardMaterial3D.new()) as StandardMaterial3D
			if not paint: paint = StandardMaterial3D.new()
			paint.emission_enabled = true
			paint.emission = WARM
			paint.emission_energy_multiplier = 1.6
			mesh.set_surface_override_material(surface, paint)
			paints.append(paint)
	return paints


func set_lamp(part: Dictionary, on: bool, colour := WARM) -> void:
	part.on = on
	for paint: StandardMaterial3D in part.paint:
		paint.emission_enabled = on
		paint.emission = colour


## Whether the WC with this link key is taken.
func busy(key: String) -> bool:
	return using.get("kind", "") == "wc" and using.get("key", "") == key


## Move every part for `dt` seconds. `people` are the points that open doors.
func animate(dt: float, people: Array) -> void:
	clock += dt
	var driving = _app.stage.driving if _app and _app.stage else null
	_engines_stepped.clear()
	# Each vehicle's engine eases toward its goal: rotors run up on boarding and take-off
	# and wind down after landing and getting out, as in the Gideon Atrium.
	for owner: String in _engines.keys():
		# Out of the seat the rotors coast down: quick at speed, slow near the end,
		# so even a rotor left at idle visibly turns a moment longer before it stops.
		if owner and owner != driving_id(driving):
			_engines[owner] *= exp(-.95 * dt)
			if _engines[owner] < .02: _engines[owner] = 0.
	for part in spins:
		if not is_instance_valid(part.node):
			# Its model was just rebuilt (boarded or parked): find the new parts next frame.
			_scan_wait = 0.
			continue
		var level := _engine_level(part.owner, driving, dt)
		var rate: float = part.rate * level
		if rate: part.node.rotate_object_local(part.axis, rate * dt)
	for part in swings:
		if not is_instance_valid(part.node): continue
		var t: Transform3D = part.rest
		part.node.transform = Transform3D(t.basis * Basis(part.axis, sin(clock * part.freq) * part.amp), t.origin)
	for part in slides:
		if not is_instance_valid(part.node): continue
		var near := false
		var home: Vector3 = part.home
		if not busy(link(part.id)):
			for point: Vector3 in people:
				if Vector2(point.x - home.x, point.z - home.z).length() < DOOR_REACH and absf(point.y - home.y) < 3.:
					near = true
					break
		var was: float = part.open
		part.open = lerpf(part.open, 1. if near else 0., 1. - exp(-7. * dt))
		if near and was < .05: _play_door()
		var t: Transform3D = part.rest
		part.node.transform = Transform3D(t.basis, t.origin + t.basis * (part.axis * part.dist * part.open))
	for part in lamps:
		var key := link(part.id)
		if key.begins_with("wc"):
			set_lamp(part, true, BUSY if busy(key) else FREE)


# How fast a vehicle's turning parts spin: still when parked, idling on the ground,
# full in the air, and wheels with the road speed.
func _engine_level(owner: String, driving, dt: float) -> float:
	if owner.is_empty(): return 1.
	var goal := _engine(owner, driving)
	if not driving or driving.kind not in ["helicopter", "plane"] or driving_id(driving) != owner:
		# Wheels follow the road at once; idle rotors keep the level they wound down to.
		if _engines.has(owner): return _engines[owner]
		return goal
	var now: float = _engines.get(owner, 0.)
	if not _engines_stepped.has(owner):
		now = lerpf(goal, now, exp(-(1.1 if goal > now else .7) * dt))
		_engines[owner] = now
		_engines_stepped[owner] = true
	return now


static func driving_id(driving) -> String:
	return driving.id if driving and driving.active else ""


func _engine(owner: String, driving) -> float:
	if owner.is_empty(): return 1.
	if not driving or not driving.active or driving.id != owner: return 0.
	match driving.kind:
		"helicopter": return 1. if driving.airborne() else .1
		"plane": return 1. if driving.airborne() else maxf(.3, driving.speed / maxf(driving.top_speed, 1.))
	return driving.speed / maxf(driving.top_speed, 1.)


func _process(delta: float) -> void:
	if not _app or not _app.stage: return
	var stage = _app.stage
	_scan_wait -= delta
	if _scan_wait <= 0.:
		_scan_wait = .5
		_rescan()
	animate(delta, _people())
	_use_step(delta)
	_follow_lights()
	if not using.is_empty() or stage.driving.active: return
	var spot := nearest_spot()
	stage.driving.hint = _label(spot) if spot else ""


## Find the place's parts again when the scenery or the Builder objects change.
func _rescan() -> void:
	var stage = _app.stage
	var key := "%s|%d|%d" % [_app.db.area, stage.room_shell.get_child_count(), stage.nodes.size()]
	if stage.room_shell.get_child_count(): key += "|%d" % stage.room_shell.get_child(0).get_instance_id()
	# Boarding and parking rebuild a vehicle's model with the same count, so the
	# node instances themselves are part of the key, or the new rotors never turn.
	var built := 0
	for node in stage.nodes.values():
		if is_instance_valid(node): built = hash([built, node.get_instance_id()])
	key += "|%d" % built
	if key == _scan_key: return
	_scan_key = key
	_clear()
	scan(stage.room_shell)
	for id: String in stage.nodes:
		if is_instance_valid(stage.nodes[id]): scan(stage.nodes[id], id)
	_publish()


# Tell the vehicles where the rooftop pads and fuel are, and park the fleet once.
func _publish() -> void:
	var driving = _app.stage.driving
	driving.pads = []
	driving.fuel_points.clear()
	var bays: Array[Dictionary] = []
	for part in spots:
		if not is_instance_valid(part.node): continue
		var at: Vector3 = part.node.global_position
		match part.kind:
			"roof": driving.pads.append({"at": Vector2(at.x, at.z), "height": at.y, "radius": 4.})
			"bay":
				driving.fuel_points.append(Vector2(at.x, at.z))
				bays.append(part)
			"fuel": driving.fuel_points.append(Vector2(at.x, at.z))
	if bays and _app.db.location_areas.has(_app.db.area): park_fleet(bays)


## Put each car, bike and quad of this place in a bay, once per place, so the fleet
## starts parked as in the Gideon Atrium. Later moves by the player are kept.
func park_fleet(bays: Array[Dictionary]) -> int:
	var db = _app.db
	var done: Dictionary = db.settings.get("atrium_bays", {})
	if done.get(db.area, false): return 0
	bays.sort_custom(func(a, b): return String(a.node.name).naturalnocasecmp_to(String(b.node.name)) < 0)
	var fleet: Array[String] = []
	for id: String in db.objects:
		var item: Dictionary = db.objects[id]
		if item.get("area") != db.area or item.get("holder") or item.get("packed", false): continue
		if _app.stage.driving.spec_of(db, id).get("kind", "") in GROUND_KINDS: fleet.append(id)
	fleet.sort()
	var parked := 0
	for index in mini(fleet.size(), bays.size()):
		var at: Vector3 = bays[index].node.global_position
		var item: Dictionary = db.objects[fleet[index]].duplicate(true)
		item.x = at.x
		item.z = at.z
		item.yaw = wrapf((bays[index].node as Node3D).global_rotation.y, -PI, PI)
		park_problem = db.change({"put": [item]})
		if park_problem.is_empty(): parked += 1
	done[db.area] = true
	db.settings.atrium_bays = done
	db.persist("settings", db.settings)
	return parked


# Everyone who opens a door: the player on foot, visitors and idle characters here.
func _people() -> Array:
	var stage = _app.stage
	var points: Array = []
	if stage.player.visible and not stage.driving.active: points.append(stage.player.global_position)
	for guest: Dictionary in stage.visitors.values():
		if is_instance_valid(guest.get("actor")) and guest.actor.visible: points.append(guest.actor.global_position)
	for entry: Dictionary in _manager.character_spots().values():
		if entry.get("area") == _app.db.area: points.append(Vector3(entry.x, 0., entry.z))
	return points


## The usable marker within reach of the player, or {}.
func nearest_spot() -> Dictionary:
	var stage = _app.stage
	if not stage.player.visible: return {}
	var at: Vector3 = stage.player.global_position
	var best := {}
	var reach := SPOT_REACH
	for part in spots + rides:
		if not is_instance_valid(part.node) or (part.type == "spot" and part.kind not in ["wc", "piano"]): continue
		var p: Vector3 = part.node.global_position
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if d < reach and absf(p.y - at.y) < 1.6:
			reach = d
			best = part
	return best


func _label(part: Dictionary) -> String:
	if part.type == "ride": return "E · Ride"
	if part.kind == "piano": return "E · Play the piano"
	return "E · Use the toilet" + ("  ·  busy" if busy(link("wc" + part.id)) else "")


func _key(event: InputEventKey) -> bool:
	if event.echo or event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return false
	var piano = _manager.plugin("puffin.atrium_piano")
	if piano and piano.playing: return false
	var stage = _app.stage
	var driving = stage.driving
	match event.keycode:
		KEY_E:
			if not using.is_empty():
				_stop_using(true)
				return true
			if driving.active: return false
			var spot := nearest_spot()
			if spot.is_empty(): return false
			use_spot(spot)
			return true
		KEY_H:
			if not driving.active or driving.gliding: return false
			# A plane has no horn: H flies it to the airstrip, as the Gideon Atrium's return did.
			if driving.kind == "plane":
				driving.notice = driving.fly_to_strip(stage)
				return true
			horn(driving.kind, _seats(driving.id))
			return true
		KEY_L:
			if not driving.active or driving.gliding or driving.kind == "plane": return false
			toggle_lights(driving.id)
			return true
		KEY_G:
			if driving.active or not using.is_empty() or garage_list().is_empty(): return false
			_app.open("garage")
			return true
		KEY_K:
			if driving.active or not using.is_empty() or not is_ari(stage.player): return false
			toggle_sword()
			return true
	return false


func _seats(id: String) -> int:
	return int(_app.db.spec(id).get("vehicle", {}).get("seats", 4)) if _app.db.objects.has(id) else 4


## Use a WC spot, a piano spot or a ride.
func use_spot(part: Dictionary) -> void:
	if part.type == "ride":
		_begin({"kind": "ride", "node": part.node, "key": link(part.id)})
		return
	if part.kind == "piano":
		var piano = _manager.plugin("puffin.atrium_piano")
		if piano: piano.start_at(part.node.global_transform)
		return
	var key := link("wc" + part.id)
	if busy(key): return
	var seat: Node3D = part.node
	_begin({"kind": "wc", "key": key, "seat": seat.global_position, "yaw": seat.global_rotation.y})


func _begin(what: Dictionary) -> void:
	var stage = _app.stage
	stage.footpath.cancel()
	stage.velocity = Vector2.ZERO
	what.elapsed = 0.
	what.from = stage.player.global_position
	what.sound = "wee" if what.kind == "wc" else ""
	what.poo = what.kind == "wc"
	using = what
	stage.player_action = "sit"
	stage.driving.hint = "E · Flush and get up" if what.kind == "wc" else "E · Get off"


func _use_step(dt: float) -> void:
	if using.is_empty(): return
	var stage = _app.stage
	if stage.driving.active or _app.mode not in ["", null]:
		_stop_using(false)
		return
	using.elapsed += dt
	var player: Node3D = stage.player
	match using.kind:
		"wc":
			var t := smoothstep(0., 1., minf(1., using.elapsed * 1.65))
			player.global_position = (using.from as Vector3).lerp(using.seat, t)
			player.rotation.y = using.yaw
			if t >= 1. and using.sound:
				play(using.sound)
				using.sound = ""
			if using.poo and using.elapsed > POO_AT:
				play("poo")
				using.poo = false
			if using.elapsed > SIT_TIME: _stop_using(true)
		"ride":
			if not is_instance_valid(using.node):
				_stop_using(false)
				return
			var t := smoothstep(0., 1., minf(1., using.elapsed * 2.))
			var seat: Node3D = using.node
			player.global_position = (using.from as Vector3).lerp(seat.global_position, t)
			player.rotation.y = seat.global_rotation.y
	stage.player_action = "sit"


## Get up: a WC flushes, and the player is back where they walked in.
func _stop_using(flush: bool) -> void:
	if using.is_empty(): return
	var was := using
	using = {}
	if not _app or not _app.stage: return
	var stage = _app.stage
	stage.player_action = ""
	stage.driving.hint = ""
	stage.player.position = Vector3(stage.db.player.x, stage.altitude(stage.db.player), stage.db.player.y)
	if was.kind == "wc" and flush:
		flushes += 1
		play("flush")


func _object_action(id: String) -> Dictionary:
	var kind: String = _app.db.objects.get(id, {}).get("kind", "")
	if not kind.begins_with("shared."): return {}
	var piece := kind.get_slice(".", kind.get_slice_count(".") - 1)
	if piece == "toilet" or piece.begins_with("stall"):
		return {"world_label": "Use toilet", "use": use_toilet.bind(id)}
	if piece == "basin" or piece == "sink":
		return {"world_label": "Wash hands", "use": wash.bind(id)}
	return {}


## Sit on a Builder toilet: the seat is at the front of its box, facing out.
func use_toilet(id: String) -> void:
	var stage = _app.stage
	var item: Dictionary = _app.db.objects.get(id, {})
	if item.is_empty() or busy("@" + id): return
	var box: Dictionary = stage.boxes.get(id, {})
	var yaw: float = item.get("yaw", 0.)
	var centre: Vector3 = box.get("center", Vector3(item.x, 0., item.z))
	var depth: float = (box.box as AABB).size.z if box.has("box") else .6
	var seat := Vector3(centre.x, 0., centre.z) + Vector3(sin(yaw), 0., cos(yaw)) * minf(depth * .25, .3)
	_begin({"kind": "wc", "key": "@" + id, "seat": seat, "yaw": yaw})


func wash(id: String) -> void:
	var stage = _app.stage
	var centre: Vector3 = stage.boxes.get(id, {}).get("center", stage.player.global_position)
	stage.player.set_interest(centre)
	stage.player.gesture("tap", centre)
	play("water")


func play(kind: String) -> void:
	last_sound = kind
	if not _voice: return
	_voice.stream = sound(kind)
	_voice.play()


func _play_door() -> void:
	door_sounds += 1
	if _door and not _door.playing:
		_door.stream = sound("door")
		_door.play()


## Two-tone horn, higher on a bike. Planes have none.
func horn(kind: String, seats := 4) -> bool:
	if kind == "plane": return false
	horns += 1
	last_sound = "horn"
	if _horn:
		_horn.stream = sound("horn_high" if seats == 1 else "horn")
		_horn.play()
	return true


func toggle_lights(id: String) -> bool:
	var stage = _app.stage
	if _headlights.has(id):
		if is_instance_valid(_headlights[id]): _headlights[id].queue_free()
		_headlights.erase(id)
		_vehicle_lamps(id, false)
		return false
	var node: Node3D = stage.nodes.get(id)
	if not is_instance_valid(node): return false
	var beam := SpotLight3D.new()
	beam.name = "Headlights"
	beam.light_color = Color("fff3d6")
	beam.light_energy = 6.
	beam.spot_range = 24.
	beam.spot_angle = 32.
	beam.shadow_enabled = false
	var length: float = float(_app.db.spec(id).get("size", [1., 1., 4.])[1]) if _app.db.objects.has(id) else 4.
	stage.add_child(beam)
	_headlights[id] = beam
	beam.set_meta("length", length)
	_vehicle_lamps(id, true)
	_follow_lights()
	return true


func lights_on(id: String) -> bool:
	return _headlights.has(id) and is_instance_valid(_headlights[id])


func _vehicle_lamps(owner: String, on: bool) -> void:
	for part in lamps:
		if part.owner == owner: set_lamp(part, on)


func _follow_lights() -> void:
	for id: String in _headlights.keys():
		var beam = _headlights[id]
		var node = _app.stage.nodes.get(id)
		if not is_instance_valid(beam) or not is_instance_valid(node):
			if is_instance_valid(beam): beam.queue_free()
			_headlights.erase(id)
			continue
		var length: float = beam.get_meta("length", 4.)
		var basis: Basis = (node as Node3D).global_basis.orthonormalized()
		beam.global_transform = Transform3D(basis * Basis(Vector3.RIGHT, -.12),
			node.global_position + basis * Vector3(0., .7, length * .5 + .05))
		# SpotLight3D shines down its -Z; vehicles face +Z.
		beam.rotate_object_local(Vector3.UP, PI)


## The vehicles in this place, nearest first, for the garage picker.
func garage_list() -> Array[Dictionary]:
	var db = _app.db
	var list: Array[Dictionary] = []
	for id: String in db.objects:
		var item: Dictionary = db.objects[id]
		if item.get("area") != db.area or item.get("holder") or item.get("packed", false): continue
		var vehicle: Dictionary = _app.stage.driving.spec_of(db, id)
		if vehicle.is_empty(): continue
		var tank := float(db.settings.get("vehicle_fuel", {}).get(id, 100.))
		list.append({"id": id, "name": db.title(id), "kind": vehicle.kind, "fuel": tank,
			"distance": Vector2(item.x, item.z).distance_to(db.player)})
	list.sort_custom(func(a, b): return a.distance < b.distance)
	return list


func _garage(_params: Dictionary) -> void:
	const U := preload("res://ui/paint.gd")
	var frame: VBoxContainer = _app.ui.window("Garage", U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT))
	U.wrap(U.txt(frame, L10n.text("Pick a vehicle to walk to it and get in. Park at a bay or pump to refuel."), U.SMALL, U.SOFT))
	var scroll := U.scroll(frame)
	var list := VBoxContainer.new()
	U.separation(list, U.GAP)
	U.attach(scroll, list)
	U.stretch(list)
	for entry in garage_list():
		var row := U.row(list, U.GAP)
		var label := U.txt(row, L10n.text("%s  ·  %s  ·  fuel %d%%  ·  %d m") % [entry.name, entry.kind, ceili(entry.fuel), roundi(entry.distance)], U.BODY)
		U.stretch(label)
		U.button(row, L10n.text("Drive"), _go.bind(entry.id), U.MINT, U.PINE, "location", U.COMPACT).name = "Garage_" + String(entry.id).validate_node_name()


func _go(id: String) -> void:
	_app.close_all()
	_app.approach(id, _app.drive.bind(id))


static func is_ari(actor) -> bool:
	return is_instance_valid(actor) and String(actor.kind).to_lower().ends_with("ari")


## The `ari` character's foam practice sword, drawn into the right hand or slung on the back (K), as in the
## Atrium. That character always carries it; it cannot be drawn while sitting or riding.
func toggle_sword() -> bool:
	var actor = _app.stage.player
	if not is_ari(actor): return false
	sword_drawn = not sword_drawn
	_hold_sword(actor)
	last_sound = "sword"
	if _door:
		_door.stream = sound("draw" if sword_drawn else "sheathe")
		_door.play()
	return sword_drawn


# A new player body: the sword bearer gets the sword back, on the back or in the hand as it was.
func _dress_sword(actor) -> void:
	if is_instance_valid(_sword) and _sword.get_parent():
		_sword.get_parent().remove_child(_sword)
	if not is_ari(actor): return
	_hold_sword(actor)


func _hold_sword(actor) -> void:
	if not is_instance_valid(_sword): _sword = foam_sword()
	var hand: Node3D = actor._part.get(&"HandR") if "_part" in actor else null
	var body: Node3D = actor._part.get(&"Body") if "_part" in actor else null
	var holder: Node3D = (hand if sword_drawn else body) if hand and body else actor
	if _sword.get_parent(): _sword.get_parent().remove_child(_sword)
	holder.add_child(_sword)
	# The sword bearer's model has the scabbard and hilt on her back already, as in the Atrium: sheathed,
	# the foam blade is hidden in it; drawn, it comes out into her hand.
	_sword.visible = sword_drawn or not hand or not body
	if sword_drawn:
		_sword.transform = Transform3D(Basis(Vector3.RIGHT, -1.1), Vector3(0., -.05, .04))
	else:
		_sword.transform = Transform3D(Basis(Vector3.BACK, .85), Vector3(.1, .05, -.14))


## Whether the practice sword is in the hand (and so seen), for QA.
func sword_in_hand() -> bool:
	if not is_instance_valid(_sword) or not _sword.get_parent(): return false
	return String(_sword.get_parent().name) == "HandR"


static func foam_sword() -> Node3D:
	var sword := Node3D.new()
	sword.name = "FoamSword"
	for part: Array in [[Color("583427"), Vector3(.045, .17, .045), Vector3(0., 0., 0.)],
			[Color("e4b25d"), Vector3(.18, .036, .063), Vector3(0., .1, 0.)],
			[Color("72ccdf"), Vector3(.072, .46, .033), Vector3(0., .35, 0.)],
			[Color("e2fbff"), Vector3(.033, .44, .036), Vector3(0., .35, 0.)]]:
		var mesh := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = part[1]
		mesh.mesh = shape
		var paint := StandardMaterial3D.new()
		paint.albedo_color = part[0]
		paint.roughness = .9
		mesh.material_override = paint
		mesh.position = part[2]
		sword.add_child(mesh)
	return sword


## Short sounds, synthesized once like the original's: no recordings, no downloads.
static func sound(kind: String) -> AudioStreamWAV:
	if not _sounds.has(kind): _sounds[kind] = _wav(samples(kind))
	return _sounds[kind]


static func samples(kind: String) -> PackedFloat32Array:
	match kind:
		"wee", "poo", "flush": return ComicSounds.samples(kind)
		"water", "bubble": return _water(kind)
		"horn": return _horn_tone(330.)
		"horn_high": return _horn_tone(493.)
		"door": return _whoosh()
		"draw", "sheathe": return _swish(kind == "draw")
	return PackedFloat32Array()


# A port of the Atrium's waterSound: filtered noise for the flush, drops for the tap.
static func _water(kind: String) -> PackedFloat32Array:
	var length := 1.35 if kind == "flush" else 1.15
	var out := PackedFloat32Array()
	out.resize(roundi(RATE * length))
	var low := 0.
	var phase := 0.
	var state := 91
	for i in out.size():
		var t := float(i) / RATE
		state = (state * 1664525 + 1013904223) & 0xffffffff
		var noise := float(state) / 2147483648. - 1.
		low += (noise - low) * (.17 if kind == "flush" else .51)
		var cycle := fmod(t, .43 if kind == "bubble" else .121)
		var envelope := minf(1., minf(t * 20., (length - t) * 7.))
		var tone := 170. + 245. * sin(cycle * 7.15) if kind == "bubble" else 690. + 300. * sin(t * 34.)
		phase += tone * TAU / RATE
		var drop := sin(phase) * minf(1., cycle * 95.) * exp(-cycle * (8. if kind == "bubble" else 31.))
		var value := low * (.34 + .24 * sin(4. * t)) if kind == "flush" else .22 * drop if kind == "bubble" else .114 * low + .065 * drop
		out[i] = envelope * value
	return out


# The car horn: two triangle voices a major third apart, 0.24 s.
static func _horn_tone(base: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(roundi(RATE * .24))
	for i in out.size():
		var t := float(i) / RATE
		var level := minf(t / .018, 1.) * .069 if t < .173 else .064 * exp(-(t - .173) * 140.)
		var value := 0.
		for ratio in [1., 1.257]:
			var p := fmod(t * base * ratio, 1.)
			value += 4. * absf(p - .5) - 1.
		out[i] = value * level * 5.
	return out


# A sliding door: a soft swell of low noise.
static func _whoosh() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(roundi(RATE * .6))
	var low := 0.
	var state := 17
	for i in out.size():
		var t := float(i) / RATE
		state = (state * 1664525 + 1013904223) & 0xffffffff
		low += (float(state) / 2147483648. - 1. - low) * .06
		out[i] = low * sin(PI * t / .6) * .9
	return out


# A foam blade out of (rising) or into (falling) its scabbard: a quick band of noise.
static func _swish(out_of: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(roundi(RATE * .28))
	var low := 0.
	var high := 0.
	var state := 53
	for i in out.size():
		var t := float(i) / RATE
		state = (state * 1664525 + 1013904223) & 0xffffffff
		var noise := float(state) / 2147483648. - 1.
		var sweep := t / .28 if out_of else 1. - t / .28
		low += (noise - low) * (.08 + .5 * sweep)
		high += (low - high) * .05
		out[i] = (low - high) * sin(PI * t / .28) * .55
	return out


static func _wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1., 1.) * 32767.))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	return wav
