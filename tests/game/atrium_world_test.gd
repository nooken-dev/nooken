extends "res://qa/ui_test.gd"
## Place details from the parts contract, on fake scenes with contract-named nodes:
## turning, swinging and sliding parts, WC lamps, using a toilet with its sounds,
## Builder toilets and basins, the piano's seat, keys, on-screen keyboard, tune and partner, rides, vehicle horn,
## lights, rotors, fuel, bays and garage, and helicopter taps, rooftop pads, the
## parachute and flying home to land.

const World := preload("res://plugins/bundled/atrium_world.gd")
const Piano := preload("res://plugins/bundled/atrium_piano.gd")
const Driving := preload("res://world/driving.gd")
const SharedObjects := preload("res://features/objects/shared_objects.gd")
const KIT := "qa-details"
const CAR := Vector3(1.9, 1.4, 4.4)
const HELI := Vector3(2.4, 2., 5.6)
const PLANE := Vector3(5.8, 1.6, 4.2)
const BOX := Vector3(.7, .8, .7)
const PIANO := Vector3(1.94, 1.4, 1.25)

var stage
var world
var scenery: Node3D



func _init() -> void:
    plugins_on = GIDEON_BAY_PLUGINS

func _hold(key: Key, down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.physical_keycode = key
    event.pressed = down
    Input.parse_input_event(event)


func _press_for(keys: Array, seconds: float) -> void:
    for key: Key in keys: _hold(key, true)
    await create_timer(seconds).timeout
    for key: Key in keys: _hold(key, false)
    await process_frame
    await process_frame


func _tap(key: Key) -> void:
    _hold(key, true)
    await process_frame
    await process_frame
    _hold(key, false)
    await process_frame


func _wait(seconds: float) -> void:
    await create_timer(seconds).timeout


## How far a spinning part has turned about its axis.
func _turn(node: Node3D, axis: Vector3) -> float:
    var euler := node.basis.get_euler()
    return euler.dot(axis)


func _until(test: Callable, seconds: float) -> bool:
    var deadline := Time.get_ticks_msec() + int(seconds * 1000.)
    while Time.get_ticks_msec() < deadline:
        if test.call(): return true
        await process_frame
    return test.call()


func _glb(path: String, box: Vector3) -> void:
    var x := box.x * .5
    var z := box.z * .5
    var points := PackedFloat32Array([-x, 0., -z, x, 0., -z, x, box.y, z, -x, 0., -z, x, box.y, z, -x, box.y, z])
    var triangles := points.to_byte_array()
    var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
        "buffers": [{"byteLength": triangles.size()}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": triangles.size(), "target": 34962}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": 6, "type": "VEC3",
            "min": [-x, 0., -z], "max": [x, box.y, z]}]}
    var json := JSON.stringify(description).to_utf8_buffer()
    while json.size() % 4: json.append(32)
    var glb := PackedByteArray()
    glb.resize(20)
    glb.encode_u32(0, 0x46546c67)
    glb.encode_u32(4, 2)
    glb.encode_u32(8, 28 + json.size() + triangles.size())
    glb.encode_u32(12, json.size())
    glb.encode_u32(16, 0x4e4f534a)
    glb.append_array(json)
    var bin_header := glb.size()
    glb.resize(bin_header + 8)
    glb.encode_u32(bin_header, triangles.size())
    glb.encode_u32(bin_header + 4, 0x004e4942)
    glb.append_array(triangles)
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_buffer(glb)
    file.close()


func _kit() -> bool:
    var folder: String = db.shared_objects.directory.path_join(KIT)
    DirAccess.make_dir_recursive_absolute(folder)
    for part: Array in [["car", CAR], ["heli", HELI], ["plane", PLANE], ["toilet", BOX], ["basin", BOX], ["piano", PIANO]]:
        _glb(folder.path_join(part[0] + ".glb"), part[1])
    var file := FileAccess.open(folder.path_join("collection.json"), FileAccess.WRITE)
    file.store_string(JSON.stringify({"api": 1, "id": KIT, "name": "QA details", "objects": [
        {"id": "car", "name": "Car", "asset": "car.glb", "type": "vehicle", "vehicle": {"kind": "car", "speed": 18, "seats": 4}},
        {"id": "heli", "name": "Helicopter", "asset": "heli.glb", "type": "vehicle", "vehicle": {"kind": "helicopter", "speed": 21.6, "seats": 6}},
        {"id": "plane", "name": "Plane", "asset": "plane.glb", "type": "vehicle", "vehicle": {"kind": "plane", "speed": 20.8, "seats": 2}},
        {"id": "toilet", "name": "Toilet", "asset": "toilet.glb"},
        {"id": "basin", "name": "Basin", "asset": "basin.glb"},
        {"id": "piano", "name": "Piano", "asset": "piano.glb"}]}))
    file.close()
    game.refresh_shared_objects()
    var ok: bool = db.catalog.has(SharedObjects.PREFIX + KIT + ".car") and db.catalog.has(SharedObjects.PREFIX + KIT + ".piano")
    check(ok, "The details kit loads " + str(db.shared_objects.collections.get(KIT, {}).get("error", "missing")))
    return ok


## Put one kit object on open ground near the player, clear for a footprint of `box`.
func _put(object: String, box: Vector3, extra := 0.) -> Dictionary:
    var scout := Driving.new()
    scout.size = Vector2(box.x + extra, box.z + extra)
    var origin: Vector2 = db.player
    for ring in range(3, 36, 1):
        for index in 24:
            var at: Vector2 = origin + Vector2.DOWN.rotated(index * TAU / 24) * ring
            if not scout.clear(stage, at, 0.): continue
            var item: Dictionary = db.create(SharedObjects.PREFIX + KIT + "." + object, "qa_" + object, at, 0.)
            if db.change({"put": [item]}).is_empty():
                await process_frame
                return db.objects[item.id]
    return {}


func _marker(parent: Node, part_name: String, at: Vector3, yaw := 0.) -> Node3D:
    var node := Node3D.new()
    node.name = part_name
    parent.add_child(node)
    node.global_position = at
    node.global_rotation.y = yaw
    return node


func _rescan() -> void:
    world._scan_key = ""
    world._scan_wait = 0.
    await process_frame
    await process_frame


func _names() -> void:
    check(World.parse("Spin_y_300") == {"type": "spin", "axis": Vector3.UP, "rate": 3.}, "Spin_y_300 turns at 3 rad/s")
    check(World.parse("Spin_x_m2387_2") == {"type": "spin", "axis": Vector3.RIGHT, "rate": -23.87}, "A numbered Spin part reads the same")
    var swing := World.parse("Swing_z_150_m25")
    check(swing.type == "swing" and is_equal_approx(swing.freq, 1.5) and is_equal_approx(swing.amp, -.25), "A leading m reads minus")
    var slide := World.parse("Slide_front_door_x_m152")
    check(slide.type == "slide" and slide.id == "front_door" and slide.axis == Vector3.RIGHT and is_equal_approx(slide.dist, -1.52),
        "Slide ids may hold underscores")
    check(World.parse("Spot_wc_2") == {"type": "spot", "kind": "wc", "id": "2"} and World.parse("Ride_wheel").id == "wheel"
        and World.parse("Lamp_wc_2").id == "wc_2", "Spots, rides and lamps read their ids")
    for bad in ["Spin_q_300", "Spin_y_fast", "Swing_y_100", "Slide_x_100", "Spot_wc", "Body", "Spinner", "Spin_y_", "Spin_y_1_2_3"]:
        check(World.parse(bad).is_empty(), "Not a part: " + bad)
    check(World.link("wc_1") == World.link("WC1") and World.link("wc" + "1") == "wc1", "A WC's door, lamp and spot share one key")
    var flush := World.samples("flush")
    var water := World.samples("water")
    var bubble := World.samples("bubble")
    check(flush.size() == roundi(World.RATE * 2.1) and water.size() == roundi(World.RATE * 1.15) and bubble.size() == water.size(),
        "The tap and bubbles have the Atrium's lengths, the comic flush 2.1 s")
    check(World.samples("wee").size() > World.RATE and World.samples("poo").size() > World.RATE, "The WC has a wee and a poo")
    var loud := func(data: PackedFloat32Array) -> float:
        var peak := 0.
        for value in data: peak = maxf(peak, absf(value))
        return peak
    check(loud.call(flush) > .05 and loud.call(water) > .02 and loud.call(bubble) > .02 and loud.call(flush) <= 1.,
        "The water sounds are audible and never clip")
    check(World.samples("horn").size() == roundi(World.RATE * .24) and loud.call(World.samples("horn")) > .1
        and loud.call(World.samples("door")) > .01, "The horn and door are synthesized")
    check(World.sound("flush") == World.sound("flush"), "Each sound is rendered once")


func _parts() -> void:
    scenery = Node3D.new()
    scenery.name = "QaPlace"
    stage.room_shell.add_child(scenery)
    var me: Vector3 = stage.player.global_position
    var fan := _marker(scenery, "Spin_y_300", me + Vector3(0., 3., -6.))
    var sign := _marker(scenery, "Swing_z_200_m50", me + Vector3(2., 3., -6.))
    var door := _marker(scenery, "Slide_wc1_x_m152", me + Vector3(8., 0., 0.))
    var front := _marker(scenery, "Slide_front_x_150", me + Vector3(-8., 0., 0.))
    var lamp := MeshInstance3D.new()
    lamp.name = "Lamp_wc_1"
    lamp.mesh = BoxMesh.new()
    scenery.add_child(lamp)
    lamp.global_position = me + Vector3(8., 2., 0.)
    _marker(scenery, "Spot_wc_1", me + Vector3(0., 0., .9), PI)
    var wheel := _marker(scenery, "Spin_z_100", me + Vector3(-3., 4., 3.))
    _marker(wheel, "Ride_wheel", me + Vector3(-3., 0.5, 3.))
    _marker(scenery, "NotAPart", me)
    await _rescan()
    check(world.spins.size() == 2 and world.swings.size() == 1 and world.slides.size() == 2 and world.lamps.size() == 1
        and world.spots.size() == 1 and world.rides.size() == 1, "The place's parts are found by name, others skipped")
    var turned := fan.transform.basis
    var swung := sign.transform.basis
    await _wait(.4)
    check(not fan.transform.basis.is_equal_approx(turned) and absf(fan.rotation.y) > .3, "Spin parts turn · %.2f rad" % fan.rotation.y)
    check(not sign.transform.basis.is_equal_approx(swung) and absf(sign.rotation.z) <= .5 + .001, "Swing parts swing within their amplitude")
    var closed: Vector3 = door.position
    for i in 60: world.animate(1. / 60., [])
    check(world.slides.all(func(part): return part.open < .05), "Doors are shut with nobody near")
    # Someone walks up to the front door.
    for i in 40: world.animate(1. / 60., [front.global_position + Vector3(1., 0., 0.)])
    var opened: Dictionary = world.slides.filter(func(part): return part.id == "front").front()
    check(opened.open > .95 and front.position.distance_to(opened.rest.origin + Vector3(1.5, 0., 0.)) < .1, "A sliding door opens 1.5 m along x")
    check(world.door_sounds > 0, "Opening a door makes its sound")
    for i in 60: world.animate(1. / 60., [])
    check(opened.open < .05, "It closes once they leave")
    check(door.position.is_equal_approx(closed), "Another door stays shut")
    var paint: StandardMaterial3D = world.lamps[0].paint[0]
    check(paint.emission_enabled and paint.emission.is_equal_approx(World.FREE), "A free WC shows a green lamp")


func _wc() -> void:
    await _wait(.6)
    check(stage.driving.controls() == "E · Use the toilet", "Near a WC the banner offers it · " + stage.driving.controls())
    var before: Vector2 = db.player
    await keyboard(KEY_E)
    check(world.using.get("kind") == "wc" and stage.player_action == "sit" and game.plugins.walking_held(), "E sits on the toilet")
    await _wait(1.)
    check(world.last_sound == "wee", "Once seated, a wee · " + world.last_sound)
    check(stage.player.global_position.distance_to(world.spots[0].node.global_position) < .1, "The player sits at the WC spot")
    var paint: StandardMaterial3D = world.lamps[0].paint[0]
    check(paint.emission.is_equal_approx(World.BUSY), "The busy lamp turns red")
    var door: Dictionary = world.slides.filter(func(part): return part.id == "wc1").front()
    for i in 30: world.animate(1. / 60., [door.home])
    check(door.open < .05, "A busy WC's door stays shut")
    check(stage.driving.controls().contains("Flush"), "The banner says how to get up")
    await _press_for([KEY_W], .3)
    check(db.player.distance_to(before) < .01, "Walking keys don't pull you off the toilet")
    await keyboard(KEY_E)
    check(world.using.is_empty() and world.flushes == 1 and world.last_sound == "flush" and stage.player_action == "",
        "E flushes and gets up")
    check(not game.plugins.walking_held() and stage.player.global_position.distance_to(Vector3(before.x, stage.player.global_position.y, before.y)) < .05,
        "Walking is free again, back where you were")
    check(paint.emission.is_equal_approx(World.FREE), "The lamp is green again")
    await keyboard(KEY_E)
    await _wait(World.SIT_TIME + .5)
    check(world.using.is_empty() and world.flushes == 2, "After a while it flushes by itself")
    await keyboard(KEY_E)
    await _wait(World.POO_AT + .4)
    check(world.last_sound == "poo", "Then a poo · " + world.last_sound)
    await keyboard(KEY_E)


func _ride() -> void:
    var ride: Dictionary = world.rides[0]
    world.use_spot(ride)
    await _wait(.8)
    var seat: Node3D = ride.node
    check(world.using.get("kind") == "ride" and stage.player.global_position.distance_to(seat.global_position) < .05,
        "A ride carries the player at its boarding point")
    var at: Vector3 = seat.global_position
    await _wait(.5)
    check(seat.global_position.distance_to(at) > .05 and stage.player.global_position.distance_to(seat.global_position) < .05,
        "The player moves with the turning ride")
    await keyboard(KEY_E)
    check(world.using.is_empty() and stage.player_action == "", "E gets off the ride")


## The practice sword: K draws it into the hand and sheathes it on the back. Only the `ari` character has
## one, and not while sitting.
func _sword() -> void:
    var draw := World.samples("draw")
    var sheathe := World.samples("sheathe")
    check(draw.size() == roundi(World.RATE * .28) and sheathe.size() == draw.size(), "The sword has draw and sheathe sounds")
    var player = stage.player
    var was: String = player.kind
    await keyboard(KEY_K)
    check(not world.sword_drawn and not world.sword_in_hand(), "K does nothing for a character without the sword")
    player.kind = "gideon.atrium-people:ari"
    world._dress_sword(player)
    check(is_instance_valid(world._sword) and world._sword.is_inside_tree() and not world.sword_in_hand(),
        "The sword bearer carries the sword sheathed on the back")
    check(not world._sword.visible, "Sheathed, the blade is hidden in the scabbard on her model")
    await keyboard(KEY_K)
    check(world.sword_drawn and world.sword_in_hand() and world._sword.visible and world.last_sound == "sword",
        "K draws it into the sword bearer's hand")
    await keyboard(KEY_K)
    check(not world.sword_drawn and not world.sword_in_hand() and world._sword.is_inside_tree(), "K again sheathes it")
    world.use_spot(world.rides[0])
    await _wait(.3)
    await keyboard(KEY_K)
    check(not world.sword_drawn, "No sword while sitting")
    await keyboard(KEY_E)
    player.kind = was
    world._dress_sword(player)
    check(not world._sword.is_inside_tree(), "Someone else takes over: the sword goes away")


func _facilities() -> void:
    var toilet: Dictionary = await _put("toilet", BOX, 1.)
    var basin: Dictionary = await _put("basin", BOX, 1.)
    check(not toilet.is_empty() and not basin.is_empty(), "Place a Builder toilet and basin")
    if toilet.is_empty() or basin.is_empty(): return
    var use: Dictionary = game.plugins.object_action(toilet.id)
    check(use.get("world_label") == "Use toilet", "A collection toilet offers Use toilet")
    use.use.call()
    await _wait(.9)
    check(world.using.get("kind") == "wc" and world.using.key == "@" + toilet.id, "Sit on the Builder toilet")
    await keyboard(KEY_E)
    check(world.flushes == 4 and world.last_sound == "flush", "It flushes too")
    var wash: Dictionary = game.plugins.object_action(basin.id)
    check(wash.get("world_label") == "Wash hands", "A basin offers Wash hands")
    wash.use.call()
    check(world.last_sound == "water", "The tap runs")
    check(world._object_action("no_such_object").is_empty(), "Other objects get no toilet action")
    db.change({"remove": [toilet.id, basin.id]})


func _piano() -> void:
    var piano_plugin = game.plugins.plugin("puffin.atrium_piano")
    var piano: Dictionary = await _put("piano", PIANO, 1.5)
    check(not piano.is_empty(), "Place a Builder piano")
    if piano.is_empty(): return
    stage.arrive(db.area, Vector2(piano.x, piano.z + 1.7), PI)
    await _wait(.5)
    # As a player does it: walk up, press E, play notes.
    check(game.label_for(piano.id).contains("Play piano"), "Walking up to the piano offers Play piano · " + game.label_for(piano.id))
    game.use_world(piano.id)
    await wait_for_walk()
    await _until(func(): return piano_plugin.playing != "", 3.)
    check(piano_plugin.playing == piano.id and stage.player_action == "sit", "E at the piano starts playing and sits you on its bench")
    await _until(func(): return piano_plugin._notes.size() == 13, 8.)
    # The on-screen keyboard, as in the Atrium: letters on the keys, Play tune and Stand up.
    var overlay: Control = piano_plugin.overlay
    check(is_instance_valid(overlay) and overlay.is_visible_in_tree() and piano_plugin.key_buttons.size() == 13,
        "Sitting shows the on-screen piano keys")
    check("".join(piano_plugin.key_buttons.map(func(b: Button): return b.text)) == "AWSEDFTGYHUJK", "Each key shows its letter")
    var view: Rect2 = game.get_viewport().get_visible_rect()
    check(is_instance_valid(overlay) and view.encloses(overlay.get_global_rect()) and overlay.get_global_rect().get_center().y > view.size.y * .6,
        "The keys sit at the bottom of the screen")
    # The tune plays by itself as you sit, one note a step, lighting each key.
    check(piano_plugin.tune, "The Atrium tune starts as you sit down")
    var tune_from: int = piano_plugin.notes_played
    var lit := {}
    for i in 40:
        await _wait(.1)
        for n in 13:
            if piano_plugin.lit(n) and piano_plugin.key_buttons[n].get_theme_stylebox("normal").bg_color.is_equal_approx(Color("f4b74c")): lit[n] = true
    check(piano_plugin.notes_played - tune_from >= 10 and lit.size() >= 5,
        "The tune plays and its keys light on screen · %d notes, %d keys" % [piano_plugin.notes_played - tune_from, lit.size()])
    check(await _until(func(): return not piano_plugin.tune, 6.) and piano_plugin.tunes == 1
        and piano_plugin.tune_notes == Piano.MELODY.filter(func(n): return n >= 0).size(), "The tune plays every note once and ends · %d" % piano_plugin.tune_notes)
    await keyboard(KEY_T)
    check(piano_plugin.tune, "T plays it again")
    await keyboard(KEY_T)
    check(not piano_plugin.tune, "T stops it")
    var clicked: int = piano_plugin.notes_played
    await hit(piano_plugin.key_buttons[4].get_global_rect().get_center())
    check(piano_plugin.notes_played == clicked + 1 and piano_plugin.lit(4), "Clicking a key on screen plays it")
    await _wait(.3)
    var before: int = piano_plugin.notes_played
    for key: Key in [KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H, KEY_J, KEY_K]:
        await keyboard(key)
    check(piano_plugin.notes_played == before + 8 and piano_plugin.playing == piano.id,
        "A to K play a scale, and playing continues · %d notes" % (piano_plugin.notes_played - before))
    check(stage.player.global_position.distance_to(piano_plugin.seat.origin) < .5 and db.player.distance_to(
        Vector2(piano_plugin._from.x, piano_plugin._from.z)) < .05, "Note keys don't walk the player away")
    check(stage.player.ride > .5 and stage.player._sit > .9,
        "The player sits with hands on the keys · ride %.2f sit %.2f" % [stage.player.ride, stage.player._sit])
    await _wait(.4)
    var bench: Vector3 = piano_plugin.seat.origin
    check(stage.player.global_position.distance_to(bench) < .1, "The player is on the bench")
    var front: Vector3 = stage.boxes[piano.id].center
    check(Vector2(bench.x - front.x, bench.z - front.z).length() > .3, "The bench is in front of the piano")
    var partner := Node3D.new()
    stage.add_child(partner)
    var rest := partner.transform
    piano_plugin.join(partner)
    var apart := Vector2(partner.global_position.x - bench.x, partner.global_position.z - bench.z).length()
    check(apart < .6 and apart > .3, "A second player sits beside you on the bench · %.2f m" % apart)
    await keyboard(KEY_A)
    await keyboard(KEY_E)
    await keyboard(KEY_W)
    check(piano_plugin.key_down(0) or piano_plugin.key_down(3) or piano_plugin.key_down(1), "Played keys light and dip")
    await _wait(.4)
    check(not piano_plugin.key_down(0) and not piano_plugin.key_down(3), "They come back up")
    await _wait(1.8)
    check(piano_plugin.echoes == 3, "The second player answers the phrase · %d notes" % piano_plugin.echoes)
    await keyboard(KEY_ESCAPE)
    check(piano_plugin.playing == "" and stage.player_action == "" and partner.transform.is_equal_approx(rest),
        "Esc stands up, and both players stand")
    check(stage.player.ride == 0. and not is_instance_valid(piano_plugin.overlay), "Standing up takes the hands off the keys and hides the keys")
    partner.queue_free()
    # P walks to the piano and sits, from a few metres away; P again stands up.
    stage.arrive(db.area, Vector2(piano.x + 2.6, piano.z + 2.4), PI)
    await _wait(.4)
    check(piano_plugin.nearest_piano() == piano.id, "P finds the piano in this place")
    await keyboard(KEY_P)
    await wait_for_walk()
    check(await _until(func(): return piano_plugin.playing == piano.id, 6.), "P walks to the piano and sits")
    await _wait(.6)
    check(stage.player.global_position.distance_to(piano_plugin.seat.origin) < .1 and stage.player._sit > .9, "On the bench, seated")
    await keyboard(KEY_P)
    check(piano_plugin.playing == "", "P stands up again")
    # A place's own piano, at a Spot_piano marker.
    var mark := _marker(scenery, "Spot_piano_1", stage.player.global_position + Vector3(0., 0., .8), PI)
    await _rescan()
    await _wait(.3)
    check(stage.driving.controls() == "E · Play the piano", "Near a place's piano the banner offers it")
    await keyboard(KEY_E)
    check(piano_plugin.playing == "@spot", "E plays the place's piano")
    await _wait(.4)
    check(stage.player.global_position.distance_to(mark.global_position) < .1, "Sitting at the marker")
    await keyboard(KEY_SPACE)
    check(piano_plugin.playing == "", "Space stands up too")
    mark.free()
    db.change({"remove": [piano.id]})
    await _rescan()


func _vehicles() -> void:
    var driving = stage.driving
    var car: Dictionary = await _put("car", CAR, 2.)
    check(not car.is_empty(), "Park a car")
    if car.is_empty(): return
    var node: Node3D = stage.nodes[car.id]
    var wheel := Node3D.new()
    wheel.name = "Spin_x_3817_2"
    node.add_child(wheel)
    var lamp := MeshInstance3D.new()
    lamp.name = "Lamp_head"
    lamp.mesh = BoxMesh.new()
    node.add_child(lamp)
    await _rescan()
    await _wait(.3)
    check(wheel.transform.basis.is_equal_approx(Basis()), "A parked car's wheels stay still")
    check(driving.enter(stage, car.id) == "", "Get into the car")
    await keyboard(KEY_H)
    check(world.horns == 1 and world.last_sound == "horn", "H sounds the horn")
    await keyboard(KEY_L)
    check(world.lights_on(car.id) and is_instance_valid(world._headlights[car.id]) and world.lamps.any(func(part): return part.owner == car.id and part.on),
        "L turns the headlights on")
    var beam: SpotLight3D = world._headlights[car.id]
    check((beam.global_position - node.global_position).dot(node.global_basis.z) > 1., "The beam sits at the front of the car")
    driving.speed = 9.
    var spun := wheel.transform.basis
    await _wait(.3)
    check(not wheel.transform.basis.is_equal_approx(spun), "Wheels turn with the car's speed")
    driving.speed = 0.
    var full: float = driving.fuel
    await _press_for([KEY_W], 1.)
    check(driving.fuel < full and driving.controls().contains("fuel"), "Driving uses fuel · %.2f%%" % driving.fuel)
    await _press_for([KEY_S], 1.5)
    driving.fuel = 0.
    driving.speed = 0.
    await _press_for([KEY_W], .6)
    check(driving.speed <= .01, "An empty tank won't move")
    await keyboard(KEY_L)
    check(not world.lights_on(car.id), "L turns them off")
    var out: String = driving.leave(stage)
    check(not driving.active, "Get out · " + out)
    check(float(db.settings.get("vehicle_fuel", {}).get(car.id, 100.)) == 0., "The empty tank is remembered")
    # A bay next to the car refuels it.
    var at: Vector3 = stage.nodes[car.id].global_position
    var bay := _marker(scenery, "Spot_bay_1", at)
    await _rescan()
    check(driving.fuel_points.size() == 1, "Bays are fuel points")
    check(driving.enter(stage, car.id) == "" and driving.fuel == 100. and driving.take_notice() == "Refuelled.", "Parked at a bay it refuels")
    driving.leave(stage)
    check(not db.settings.get("vehicle_fuel", {}).has(car.id), "A full tank needs no record")
    # The garage lists the place's vehicles.
    var list: Array = world.garage_list()
    check(list.size() == 1 and list[0].id == car.id and list[0].kind == "car", "The garage lists the car")
    await keyboard(KEY_G)
    await _wait(.3)
    check(game.find_child("Garage_" + String(car.id).validate_node_name(), true, false) != null, "G opens the garage picker")
    game.close_all()
    await process_frame
    # The fleet parks itself in the bays once.
    db.settings.erase("atrium_bays")
    var bays: Array[Dictionary] = [world.spots.filter(func(part): return part.kind == "bay").front()]
    var scout := Driving.new()
    scout.size = Vector2(CAR.x, CAR.z)
    # Try open spots until one is inside the build area, as a real bay is.
    var open := Vector2.INF
    var parked := 0
    for ring in range(4, 24):
        for index in 16:
            var spot: Vector2 = db.player + Vector2.DOWN.rotated(index * TAU / 16) * ring
            if not scout.clear(stage, spot, PI * .5): continue
            bay.global_position = Vector3(spot.x, 0., spot.y)
            bay.global_rotation.y = PI * .5
            db.settings.erase("atrium_bays")
            parked = world.park_fleet(bays)
            if parked == 1:
                open = spot
                break
        if open.is_finite(): break
    check(parked == 1, "One car parks in one bay " + world.park_problem)
    var item: Dictionary = db.objects[car.id]
    check(Vector2(item.x, item.z).distance_to(open) < .01 and absf(angle_difference(item.yaw, PI * .5)) < .01, "It faces the bay's way")
    check(world.park_fleet(bays) == 0, "The fleet is parked only once")
    bay.free()
    db.change({"remove": [car.id]})
    await _rescan()


func _flight() -> void:
    var driving = stage.driving
    var heli: Dictionary = await _put("heli", HELI, 2.)
    check(not heli.is_empty(), "Park a helicopter")
    if heli.is_empty(): return
    var home := Vector2(heli.x, heli.z)
    # Main and tail rotors as the exporter names them: numbered Spin_ parts.
    var rotor := Node3D.new()
    rotor.name = "Spin_y_1380_1"
    stage.nodes[heli.id].add_child(rotor)
    var tail := Node3D.new()
    tail.name = "Spin_x_m2387_2"
    stage.nodes[heli.id].add_child(tail)
    await _rescan()
    await _wait(.3)
    check(is_zero_approx(rotor.rotation.y) and is_zero_approx(tail.rotation.x), "Parked, the rotors stand still")
    check(driving.enter(stage, heli.id) == "", "Get into the helicopter")
    await _wait(.2)
    var idle := _turn(rotor, Vector3.UP)
    await _wait(.2)
    idle = absf(angle_difference(idle, _turn(rotor, Vector3.UP)))
    check(idle > .001 and idle < .3, "On boarding the rotor starts turning slowly · %.3f rad in .2 s" % idle)
    await _tap(KEY_SPACE)
    await _wait(2.4)
    check(driving.airborne() and driving.altitude >= Driving.LIFT - .3, "One tap of Space lifts to %d m · %.1f m" % [Driving.LIFT, driving.altitude])
    var spun := rotor.rotation.y
    var tail_spun := tail.rotation.x
    await _wait(.2)
    var fast := absf(angle_difference(spun, rotor.rotation.y))
    check(fast > .5 and fast > idle * 3., "The rotor spins up in flight · %.2f rad in .2 s" % fast)
    check(absf(angle_difference(tail_spun, tail.rotation.x)) > .5, "The tail rotor spins too")
    await _tap(KEY_SPACE)
    await _wait(2.)
    check(driving.altitude >= Driving.LIFT + Driving.TAP_CLIMB - .5, "Another tap climbs 6 m more · %.1f m" % driving.altitude)
    await _press_for([KEY_SPACE], 7.5)
    check(driving.altitude > 30. and driving.altitude <= Driving.MAX_ALTITUDE + .001, "Holding Space climbs high over the town · %.1f m" % driving.altitude)
    await _tap(KEY_SHIFT)
    check(await _until(func(): return not driving.airborne(), 12.), "A tap of Shift sets it down")
    # A rooftop pad six metres up under the helicopter.
    await _tap(KEY_SPACE)
    await _wait(2.4)
    check(driving.airborne(), "Lift off again")
    driving.pads = [{"at": driving.position, "height": 6., "radius": 4.}]
    await _tap(KEY_SHIFT)
    check(await _until(func(): return not driving.airborne(), 6.), "Land on the rooftop pad")
    check(is_equal_approx(driving.altitude, 6.) and is_equal_approx(driving.floor_height, 6.), "It rests at roof height")
    await keyboard(KEY_E)
    check(driving.gliding and driving.active and stage.player.visible and is_instance_valid(driving._canopy), "E on a roof jumps with a parachute")
    check(stage.nodes[heli.id].global_position.distance_to(Vector3(home.x, stage.nodes[heli.id].global_position.y, home.y)) < .05,
        "The helicopter goes back to its spot")
    check(driving.controls().contains("Parachute"), "The banner shows the parachute controls")
    var high: float = driving.altitude
    await _wait(1.4)
    check(driving.gliding and driving.altitude < high + 1.5 and driving._canopy.scale.x > .5, "The canopy opens and the glide sinks")
    check(await _until(func(): return not driving.active, 8.), "The parachute lands")
    check(stage.player.visible and db.native.can_stand(db.area, db.player, stage.RADIUS) and not is_instance_valid(driving._canopy),
        "Back on foot on open ground, canopy packed")
    driving.pads = []
    # Fly home: E in the air.
    check(driving.enter(stage, heli.id) == "", "Get back in")
    await _tap(KEY_SPACE)
    await _wait(1.5)
    driving.position = home + Vector2(14., 6.)
    await keyboard(KEY_E)
    check(driving.autopilot and driving.controls().contains("Flying back"), "E in the air flies home")
    check(await _until(func(): return not driving.airborne(), 20.), "It lands by itself")
    check(driving.position.distance_to(home) < 1.5 and not driving.autopilot, "Back at its spot · %.1f m" % driving.position.distance_to(home))
    await _tap(KEY_SPACE)
    await _wait(.8)
    driving.position = home + Vector2(10., 0.)
    await keyboard(KEY_E)
    await _press_for([KEY_W], .3)
    check(not driving.autopilot and driving.airborne(), "A flight key takes back the controls")
    driving.position = home
    await _tap(KEY_SHIFT)
    await _until(func(): return not driving.airborne(), 10.)
    driving.leave(stage)
    # Parking rebuilds the model: give the new one its rotor part, as the real model has.
    await process_frame
    rotor = Node3D.new()
    rotor.name = "Spin_y_1380_1"
    stage.nodes[heli.id].add_child(rotor)
    await _rescan()
    await _wait(.3)
    var resting := rotor.rotation.y
    await _wait(.2)
    var winding := absf(angle_difference(resting, rotor.rotation.y))
    check(winding > .05, "After landing and getting out the rotor is still winding down · %.2f rad" % winding)
    await _wait(4.)
    resting = rotor.rotation.y
    await _wait(.3)
    check(is_zero_approx(angle_difference(resting, rotor.rotation.y)), "Then it stops")
    # The real model is rebuilt with its rotors already inside and the same node count.
    var parked: Node3D = stage.nodes[heli.id]
    var fresh := Node3D.new()
    var fitted := Node3D.new()
    fitted.name = "Spin_y_1380_1"
    fresh.add_child(fitted)
    parked.get_parent().add_child(fresh)
    stage.nodes[heli.id] = fresh
    await _wait(.7)
    check(world.spins.any(func(part): return is_instance_valid(part.node) and part.node == fitted), "A rebuilt model's rotors are picked up without a forced rescan")
    stage.nodes[heli.id] = parked
    fresh.free()
    db.change({"remove": [heli.id]})

    var plane: Dictionary = await _put("plane", PLANE, 2.)
    check(not plane.is_empty(), "Park a plane")
    if plane.is_empty(): return
    var strip := Vector2(plane.x, plane.z)
    check(driving.enter(stage, plane.id) == "", "Get into the plane")
    # Lined up behind the parking spot, at glide-path height.
    # The test island is small: start on a short final that stays inside it.
    driving.position = strip - Vector2(0., 1.) * 9.
    driving.heading = 0.
    driving.altitude = 9. / Driving.APPROACH * Driving.CRUISE
    driving.speed = 20.8 * .6
    driving.pitch = 0.
    await keyboard(KEY_E)
    check(driving.autopilot, "E in the air brings the plane in to land")
    driving._final = true
    var landed := await _until(func(): return not driving.autopilot, 15.)
    print("T plane end alt %.2f speed %.2f at %s strip %s final %s" % [driving.altitude, driving.speed, driving.position, strip, driving._final])
    check(landed, "The plane lands itself and stops")
    check(not driving.airborne() and driving.speed < .1 and driving.position.distance_to(strip) < 12.,
        "Down and stopped by its spot · %.1f m" % driving.position.distance_to(strip))
    driving.position = Vector2.ZERO
    driving.altitude = 15.
    driving.speed = 20.8 * .7
    await keyboard(KEY_E)
    await _wait(1.)
    check(driving.autopilot and not driving._final and driving.airborne(), "From elsewhere it first heads for the approach")
    await _press_for([KEY_SPACE], .2)
    check(not driving.autopilot, "Space takes over")
    driving.altitude = 0.
    driving.speed = 0.
    driving.position = strip
    driving.heading = 0.
    driving.abort(stage)
    db.change({"remove": [plane.id]})


func exercise():
    root.size = Vector2i(1280, 800)
    await boot()
    stage = game.stage
    game.force_input = true
    game.close_all()
    await process_frame
    world = game.plugins.plugin(World.ID)
    check(world != null, "Place details are on by default")
    if not world:
        await done()
        return
    _names()
    if not _kit():
        await done()
        return
    await _parts()
    await _wc()
    await _ride()
    await _sword()
    await _facilities()
    await _piano()
    await _vehicles()
    await _flight()
    scenery.free()
    await _rescan()
    check(stage.driving.hint == "" and world.spins.is_empty(), "Leaving the parts behind clears them")
    await done()
