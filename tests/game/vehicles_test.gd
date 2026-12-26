extends "res://qa/ui_test.gd"
## Vehicles from a Shared Objects collection: manifest rules, getting in through the
## normal approach, driving with held keys, native collision, parking through one
## validated put, and every way back to walking.

const SharedObjects := preload("res://features/objects/shared_objects.gd")
const Driving := preload("res://world/driving.gd")
const Actor := preload("res://world/people/actor.gd")
const FLEET := "qa-fleet"
const CAR := Vector3(1.9, 1.4, 4.4)
const CRATE := Vector3(2., 1.2, 2.)
const HELI := Vector3(2.4, 2., 5.6)
const PLANE := Vector3(5.8, 1.6, 4.2)
## Where the player stands at boot: open ground on the stock island.
var boot_spot := Vector2.ZERO
const BIKE := Vector3(.78, 1.1, 2.1)
const SPORT := Vector3(1.95, 1.12, 4.5)
## A lamppost: thin and tall, like the signs and lamps along the Atrium roads.
const POST := Vector3(.18, 3.6, .18)
## Something big for the resting pointer to rest on, like a palm tree in the Atrium.
const TOWER := Vector3(5.5, 3.9, 5.5)
## Vehicles shaped like the Atrium fleet, as boxes in metres: [part name, box]. The rotor and
## the wings make them far wider than the cabin the crew sits in, and the rotor's mast and
## blades stand above the cabin roof. A Spin_ rotor turns like the Builder pack's.
const ROTORCRAFT := [["Cabin", AABB(Vector3(-.73, 0., -.7), Vector3(1.46, 1.6, 3.))],
    ["Boom", AABB(Vector3(-.15, .8, -2.95), Vector3(.3, .3, 2.25))],
    ["Fin", AABB(Vector3(-.05, 1., -2.95), Vector3(.1, .75, .45))],
    ["Mast", AABB(Vector3(-.08, 1.6, .4), Vector3(.16, .2, .2))],
    ["Blade", AABB(Vector3(-2.39, 1.8, .45), Vector3(4.78, .06, .1))],
    ["Spin_y_1380_1", AABB(Vector3(-.06, 1.8, -2.39), Vector3(.12, .06, 4.78))]]
const WINGED := [["Gear", AABB(Vector3(-.3, 0., -.2), Vector3(.6, .4, .4))],
    ["Fuselage", AABB(Vector3(-.43, .4, -2.1), Vector3(.86, .95, 4.2))],
    ["Wing", AABB(Vector3(-2.95, .6, -.6), Vector3(5.9, .3, 1.5))],
    ["Tailplane", AABB(Vector3(-1., .9, -2.1), Vector3(2., .1, .5))]]
const SALOON := [["Body", AABB(Vector3(-.93, 0., -1.9), Vector3(1.86, 1., 3.8))],
    ["Greenhouse", AABB(Vector3(-.8, 1., -1.2), Vector3(1.6, .54, 1.8))]]
const QUAD := Vector3(1.15, .87, 1.62)
## Where the crew's hips may be while riding, in the vehicle's metres: inside the cabin, or
## on the saddle of a bike or quad.
const SEAT_ROOM := {"rotorcraft": AABB(Vector3(-.68, .3, -.7), Vector3(1.36, 1.3, 3.)),
    "winged": AABB(Vector3(-.38, .4, -.6), Vector3(.76, .95, 1.5)),
    "saloon": AABB(Vector3(-.75, .3, -1.2), Vector3(1.5, 1.24, 1.8)),
    "quad": AABB(Vector3(-.3, .5, -.6), Vector3(.6, .6, 1.)),
    "bike": AABB(Vector3(-.2, .6, -.7), Vector3(.4, .6, 1.2))}
## The cabin roof under the rotor and over the saloon's greenhouse.
const CABIN_ROOF := {"rotorcraft": 1.6, "saloon": 1.54}
## A plugin crew rig scaled up to a tall Gideon Bay crew member's height: taller than Kitt.
const TALL := "qa.seats:tall"

var stage
var car := ""
var crate := ""
var start := Vector2.ZERO
var lane := 0.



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
    _hold(key, false)
    await process_frame
    await process_frame


# A plain glTF quad spanning the box, in the strict static form collections accept.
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


## A GLB of named boxes, each its own node and mesh, as Builder packs export their parts.
func _boxes(path: String, parts: Array) -> void:
    var bytes := PackedByteArray()
    var nodes := [{"name": "Piece", "children": range(1, parts.size() + 1)}]
    var meshes := []
    var views := []
    var accessors := []
    for part: Array in parts:
        var box: AABB = part[1]
        var points := PackedVector3Array()
        var corner := func(i: int) -> Vector3: return box.position + box.size * Vector3(i & 1, (i >> 1) & 1, (i >> 2) & 1)
        for face: Array in [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]:
            for i: int in [0, 1, 2, 0, 2, 3]: points.append(corner.call(face[i]))
        var data := PackedFloat32Array()
        for point in points: data.append_array([point.x, point.y, point.z])
        views.append({"buffer": 0, "byteOffset": bytes.size(), "byteLength": data.size() * 4, "target": 34962})
        accessors.append({"bufferView": views.size() - 1, "componentType": 5126, "count": points.size(), "type": "VEC3",
            "min": [box.position.x, box.position.y, box.position.z], "max": [box.end.x, box.end.y, box.end.z]})
        bytes.append_array(data.to_byte_array())
        meshes.append({"primitives": [{"attributes": {"POSITION": accessors.size() - 1}}]})
        nodes.append({"name": part[0], "mesh": meshes.size() - 1})
    var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": nodes,
        "meshes": meshes, "buffers": [{"byteLength": bytes.size()}], "bufferViews": views, "accessors": accessors}
    var json := JSON.stringify(description).to_utf8_buffer()
    while json.size() % 4: json.append(32)
    var glb := PackedByteArray()
    glb.resize(20)
    glb.encode_u32(0, 0x46546c67)
    glb.encode_u32(4, 2)
    glb.encode_u32(8, 28 + json.size() + bytes.size())
    glb.encode_u32(12, json.size())
    glb.encode_u32(16, 0x4e4f534a)
    glb.append_array(json)
    var bin_header := glb.size()
    glb.resize(bin_header + 8)
    glb.encode_u32(bin_header, bytes.size())
    glb.encode_u32(bin_header + 4, 0x004e4942)
    glb.append_array(bytes)
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_buffer(glb)
    file.close()


func _write(path: String, data: Variant) -> void:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_string(data if data is String else JSON.stringify(data))
    file.close()


func _manifest(objects: Array) -> Dictionary:
    # A dotted folder is never scanned as a collection.
    var folder: String = db.shared_objects.directory.path_join(".qa-manifest")
    DirAccess.make_dir_recursive_absolute(folder)
    _write(folder.path_join("collection.json"), {"api": 1, "id": "qa-manifest", "name": "QA", "objects": objects})
    return SharedObjects._manifest(DirAccess.open(folder), "qa-manifest")


func _object(extra: Dictionary) -> Dictionary:
    return {"id": "thing", "name": "Thing", "asset": "thing.glb"}.merged(extra, true)


func _manifest_rules() -> void:
    var good := _manifest([_object({"type": "vehicle", "vehicle": {"kind": "car", "speed": 18, "seats": 4}})])
    check(not good.has("error") and good.items["shared.qa-manifest.thing"].vehicle == {"kind": "car", "speed": 18., "seats": 4},
        "A vehicle declares its kind, speed and seats")
    var plain := _manifest([_object({})])
    check(not plain.has("error") and not plain.items["shared.qa-manifest.thing"].has("vehicle"), "Plain models stay plain")
    var bad := {
        "no profile": {"type": "vehicle"},
        "unknown kind": {"type": "vehicle", "vehicle": {"kind": "boat", "speed": 10, "seats": 2}},
        "zero speed": {"type": "vehicle", "vehicle": {"kind": "car", "speed": 0, "seats": 2}},
        "too fast": {"type": "vehicle", "vehicle": {"kind": "plane", "speed": 99, "seats": 2}},
        "half a seat": {"type": "vehicle", "vehicle": {"kind": "car", "speed": 10, "seats": 1.5}},
        "no seats": {"type": "vehicle", "vehicle": {"kind": "car", "speed": 10, "seats": 0}},
        "text speed": {"type": "vehicle", "vehicle": {"kind": "car", "speed": "10", "seats": 2}},
        "extra key": {"type": "vehicle", "vehicle": {"kind": "car", "speed": 10, "seats": 2, "fuel": 1}},
        "profile on a model": {"vehicle": {"kind": "car", "speed": 10, "seats": 2}},
        "unknown type": {"type": "boat"},
    }
    for name: String in bad:
        check(_manifest([_object(bad[name])]).has("error"), "The manifest rejects a vehicle with " + name)


func _fleet() -> bool:
    var folder: String = db.shared_objects.directory.path_join(FLEET)
    DirAccess.make_dir_recursive_absolute(folder)
    _glb(folder.path_join("car.glb"), CAR)
    _glb(folder.path_join("crate.glb"), CRATE)
    _glb(folder.path_join("heli.glb"), HELI)
    _glb(folder.path_join("plane.glb"), PLANE)
    _glb(folder.path_join("bike.glb"), BIKE)
    _glb(folder.path_join("sport.glb"), SPORT)
    _glb(folder.path_join("post.glb"), POST)
    _glb(folder.path_join("tower.glb"), TOWER)
    _glb(folder.path_join("quad.glb"), QUAD)
    _boxes(folder.path_join("rotorcraft.glb"), ROTORCRAFT)
    _boxes(folder.path_join("winged.glb"), WINGED)
    _boxes(folder.path_join("saloon.glb"), SALOON)
    _write(folder.path_join("collection.json"), {"api": 1, "id": FLEET, "name": "QA fleet", "objects": [
        {"id": "car", "name": "Car", "asset": "car.glb", "type": "vehicle", "vehicle": {"kind": "car", "speed": 18, "seats": 4}},
        {"id": "heli", "name": "Helicopter", "asset": "heli.glb", "type": "vehicle", "vehicle": {"kind": "helicopter", "speed": 21.6, "seats": 6}},
        {"id": "plane", "name": "Plane", "asset": "plane.glb", "type": "vehicle", "vehicle": {"kind": "plane", "speed": 20.8, "seats": 2}},
        {"id": "sport", "name": "Sports car", "asset": "sport.glb", "type": "vehicle", "vehicle": {"kind": "car", "speed": 26, "seats": 2}},
        {"id": "bike", "name": "Bike", "asset": "bike.glb", "type": "vehicle", "vehicle": {"kind": "bike", "speed": 22, "seats": 1}},
        {"id": "rotorcraft", "name": "Army helicopter", "asset": "rotorcraft.glb", "type": "vehicle", "vehicle": {"kind": "helicopter", "speed": 21.6, "seats": 6}},
        {"id": "winged", "name": "Island plane", "asset": "winged.glb", "type": "vehicle", "vehicle": {"kind": "plane", "speed": 20.8, "seats": 2}},
        {"id": "saloon", "name": "Saloon", "asset": "saloon.glb", "type": "vehicle", "vehicle": {"kind": "car", "speed": 12, "seats": 4}},
        {"id": "quad", "name": "Quad", "asset": "quad.glb", "type": "vehicle", "vehicle": {"kind": "quad", "speed": 9.6, "seats": 1}},
        {"id": "crate", "name": "Crate", "asset": "crate.glb"},
        {"id": "post", "name": "Lamppost", "asset": "post.glb"},
        {"id": "tower", "name": "Tower", "asset": "tower.glb"}]})
    game.refresh_shared_objects()
    var record: Dictionary = db.shared_objects.collections.get(FLEET, {})
    var kind := SharedObjects.PREFIX + FLEET + ".car"
    check(record.get("error", "missing") == "" and db.catalog.get(kind, {}).get("vehicle", {}).get("kind") == "car",
        "The collection loads with a vehicle profile " + str(record.get("error", "missing")))
    return db.catalog.has(kind)


# Find a straight, open lane on the island and park the car at its start.
func _park() -> bool:
    var scout := Driving.new()
    scout.size = Vector2(CAR.x, CAR.z)
    var origin: Vector2 = db.player
    for ring in range(4, 34, 2):
        for index in 24:
            var at: Vector2 = origin + Vector2.DOWN.rotated(index * TAU / 24) * ring
            for yaw in [0., PI * .5, PI, -PI * .5]:
                var forward := Vector2(sin(yaw), cos(yaw))
                var open := true
                for metre in range(-4, 19):
                    if not scout.clear(stage, at + forward * metre, yaw):
                        open = false
                        break
                if not open: continue
                var item: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".car", "qa_car", at, yaw)
                if db.change({"put": [item]}): continue
                var block: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".crate", "qa_crate", at + forward * 13., yaw)
                if db.change({"put": [block]}):
                    db.change({"remove": ["qa_car"]})
                    continue
                car = "qa_car"
                crate = "qa_crate"
                start = at
                lane = yaw
                return true
    return false


func _along(at: Vector2) -> float:
    return (at - start).dot(Vector2(sin(lane), cos(lane)))


func _across(at: Vector2) -> float:
    return absf((at - start).dot(Vector2(cos(lane), -sin(lane))))


func _get_in() -> void:
    game.use_world(car)
    await wait_for_walk()
    for i in 30:
        if stage.driving.active: break
        await process_frame


func _drive() -> void:
    var driving = stage.driving
    check(game.label_for(car) == "Get in · Car", "Walking up offers Get in · " + game.label_for(car))
    await _get_in()
    check(driving.active and driving.id == car and stage.player.visible, "Get in keeps the driver in view")
    await _check_rider(car, CAR, "car")
    await create_timer(.3).timeout
    check(game.ui.instruction.visible and game.ui.instruction_text.text.contains("A/D steer") and not driving.controls().contains("Space"),
        "In a car the driving controls show on screen · " + game.ui.instruction_text.text)
    check(game.label_for(car) == "Get out" and stage.nearby() == car, "Inside, the same key offers Get out")
    var walking_zoom: float = stage.clamp_zoom(stage.zoom)
    await _press_for([KEY_W], 1.)
    var travelled := _along(driving.position)
    check(travelled > 2. and travelled < 12. and _across(driving.position) < .3 and driving.speed > 3.,
        "W accelerates straight ahead · %.2f m at %.1f m/s" % [travelled, driving.speed])
    await create_timer(.5).timeout
    check(stage.look.distance_to(Vector3(driving.position.x, stage.look.y, driving.position.y)) < 3.
        and stage.distance > walking_zoom * 1.1, "The camera follows the car from further back")
    check(stage.nodes[car].position.distance_to(Vector3(driving.position.x, stage.nodes[car].position.y, driving.position.y)) < .01,
        "The model moves with the car")
    await _press_for([KEY_S], 1.2)
    check(driving.speed <= .05, "S brakes to a stop · %.2f m/s" % driving.speed)
    await _press_for([KEY_S], 1.)
    check(driving.speed < 0., "Holding S reverses · %.2f m/s" % driving.speed)
    await _press_for([KEY_W], 4.5)
    var front: float = _along(driving.position) + CAR.z * .5
    var wall: float = 13. - CRATE.z * .5
    check(front < wall + .05 and front > wall - 1.6 and driving.clear(stage, driving.position, driving.heading),
        "The crate stops the car without overlap · front %.2f m, crate face %.2f m" % [front, wall])
    var before_turn: float = driving.heading
    await _press_for([KEY_S], 2.4)
    await _press_for([KEY_W, KEY_A], 2.)
    check(angle_difference(before_turn, driving.heading) > .25, "W with A steers left · %.2f rad" % angle_difference(before_turn, driving.heading))
    await _press_for([KEY_S], 1.5)
    var parked: Vector2 = driving.position
    var yaw: float = driving.heading
    var revision: int = db.revision
    await keyboard(KEY_E)
    var item: Dictionary = db.objects.get(car, {})
    check(not driving.active and stage.player.visible, "E gets out and the walker is back")
    check(stage.player.ride == 0. and is_equal_approx(stage.player.rotation.x, 0.) and is_equal_approx(stage.player.rotation.z, 0.),
        "Getting out lets go of the wheel and stands upright")
    check(Vector2(item.x, item.z).distance_to(parked) < .01 and absf(angle_difference(item.yaw, yaw)) < .01 and db.revision == revision + 1,
        "Getting out saves the new parking spot in one change")
    check(db.native.can_stand(db.area, db.player, stage.RADIUS) and not driving._covers(parked, yaw, db.player, stage.RADIUS),
        "The walker stands clear beside the parked car")
    check(stage.nodes.has(car) and stage.nodes[car].position.distance_to(Vector3(parked.x, stage.nodes[car].position.y, parked.y)) < .02,
        "The parked model stays where it was left")
    var walker: Vector2 = db.player
    await _press_for([KEY_W], .6)
    check(db.player.distance_to(walker) > .5 and not driving.active, "W walks again after getting out")


func _fallbacks() -> void:
    var driving = stage.driving
    # A refused save puts the car back and the walker on valid ground.
    await _get_in()
    var home: Dictionary = db.objects[car].duplicate()
    await _press_for([KEY_S], .8)
    check(driving.active and Vector2(home.x, home.z).distance_to(driving.position) > .3, "Drive a little before a refused save")
    db.revision -= 1
    await keyboard(KEY_E)
    db.revision += 1
    var item: Dictionary = db.objects[car]
    check(not driving.active and stage.player.visible and item.x == home.x and item.z == home.z,
        "A refused save leaves the car where it was saved")
    check(stage.nodes[car].position.distance_to(Vector3(home.x, stage.nodes[car].position.y, home.z)) < .02,
        "A refused save moves the model back")
    check(db.native.can_stand(db.area, db.player, stage.RADIUS), "A refused save drops the walker on valid ground")
    game.close_all()
    await process_frame
    # The car disappears while driving.
    await _get_in()
    check(driving.active, "Get in again")
    check(db.change({"remove": [car]}).is_empty(), "Remove the car while it is driven")
    await process_frame
    await process_frame
    check(not driving.active and stage.player.visible and db.native.can_stand(db.area, db.player, stage.RADIUS),
        "Losing the car mid-drive returns the walker to a valid spot")
    # A plain shared model is never driven.
    game.use(crate)
    check(not driving.active, "A plain shared model can’t be driven")
    check(driving.enter(stage, crate) != "" and not driving.active and stage.player.visible, "Entering a non-vehicle is refused")
    # Missing collection: the saved record stays, but it is no vehicle.
    var spare: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".car", "qa_car_2", start, lane)
    var spare_problem: String = db.change({"put": [spare]})
    if spare_problem:
        # The walker may stand on the spot: step clear and try once more.
        stage.arrive(db.area, stage.free_spot(db.area, start + Vector2(cos(lane), -sin(lane)) * 4.), 0.)
        await process_frame
        spare_problem = db.change({"put": [spare]})
    check(spare_problem.is_empty(), "Park a second car " + spare_problem)
    DirAccess.remove_absolute(db.shared_objects.directory.path_join(FLEET).path_join("collection.json"))
    DirAccess.remove_absolute(db.shared_objects.directory.path_join(FLEET).path_join("car.glb"))
    for name in ["crate.glb", "heli.glb", "plane.glb", "bike.glb", "sport.glb", "post.glb", "quad.glb", "rotorcraft.glb", "winged.glb", "saloon.glb", "tower.glb"]:
        DirAccess.remove_absolute(db.shared_objects.directory.path_join(FLEET).path_join(name))
    DirAccess.remove_absolute(db.shared_objects.directory.path_join(FLEET))
    game.refresh_shared_objects()
    await process_frame
    check(Driving.spec_of(db, "qa_car_2").is_empty() and driving.enter(stage, "qa_car_2") != "" and not driving.active,
        "A vehicle whose collection is gone stays parked")


# An open, valid spot for a vehicle of this size, a few metres from the walker.
func _spot(object: String, box: Vector3, from: Variant = null) -> Dictionary:
    var scout := Driving.new()
    scout.size = Vector2(box.x, box.z)
    var origin: Vector2 = from if from is Vector2 else db.player
    for ring in range(6, 60, 2):
        for index in 24:
            var at: Vector2 = origin + Vector2.DOWN.rotated(index * TAU / 24) * ring
            if not scout.clear(stage, at, 0.) or not scout.clear(stage, at + Vector2(0., 2.), 0.): continue
            var item: Dictionary = db.create(SharedObjects.PREFIX + FLEET + "." + object, "qa_" + object, at, 0.)
            if db.change({"put": [item]}).is_empty(): return item
    return {}


func _enter(id: String) -> void:
    game.use_world(id)
    await wait_for_walk()
    for i in 30:
        if stage.driving.active: break
        await process_frame


## The driver sits inside the footprint, at the seat, seated with hands on the controls.
func _check_rider(id: String, box: Vector3, what: String) -> void:
    var body = stage.player
    var node: Node3D = stage.nodes[id]
    var local: Vector3 = node.global_transform.affine_inverse() * body.global_position
    var scale := node.scale
    local *= scale
    check(body.visible and body.is_visible_in_tree() and absf(local.x) < box.x * .5 and absf(local.z) < box.z * .5
        and body.position.y > node.position.y - .05 and body.position.y < node.position.y + box.y,
        "The %s rider sits in the seat, in view · %s" % [what, str(local)])
    check(body._sit > .9 and body.ride == 1., "The %s rider is seated with hands on the controls" % what)
    if stage.driving.closed():
        # Closed cabins: the whole head, hat included, stays under the roof.
        for i in 3: await process_frame
        check(not stage.driving.glazed.is_empty(), "The %s windows turn see-through while occupied" % what)
        var head := _mesh_top(body)
        var roof := _mesh_top(node)
        check(body.is_visible_in_tree() and head < roof - .02,
            "The %s driver's head stays under the roof · head %.2f roof %.2f" % [what, head, roof])
        var seat: Transform3D = stage.driving.seat_transform(stage, 1, body)
        var fit: Vector2 = stage.driving.crew_fit(body)
        var passenger_top: float = fit.x + fit.y * float(body.get_meta(&"seated_top", 9.))
        check(passenger_top <= stage.driving._roof - Driving.HEADROOM + .001 and seat.basis.get_scale().y > 0.,
            "A %s passenger fits under the roof too · %.2f of %.2f m" % [what, passenger_top, stage.driving._roof])


## Every vehicle kind, driven by Kitt and by a tall plugin crew rig: the hips stay on the seat
## inside the cabin (never out by a rotor blade or on a wing), the head under the cabin roof.
func _seats() -> void:
    Actor.register_kind(TALL, func() -> Node3D: return load("res://world/people/fox.glb").instantiate(), 1.3)
    var driving = stage.driving
    for who in ["player", TALL]:
        stage.play_as(who)
        await process_frame
        check(stage.player.kind == who, "Play as " + who)
        for object: String in ["rotorcraft", "winged", "saloon", "quad", "bike"]:
            # Builder centres a model on its footprint and stands it on its lowest point.
            var shift := _footing(object)
            var room: AABB = SEAT_ROOM[object]
            room.position += shift
            var item := _spot(object, Vector3(5.9, 2., 5.9) if object in ["rotorcraft", "winged"] else Vector3(2., 1.6, 3.9))
            check(not item.is_empty(), "Park the %s" % object)
            if item.is_empty(): continue
            check(driving.enter(stage, item.id).is_empty() and driving.active, "%s gets into the %s" % [who, object])
            if not driving.active:
                db.change({"remove": [item.id]})
                continue
            match object:
                "rotorcraft": await _press_for([KEY_SPACE], 1.2)
                "winged": await _press_for([KEY_W], .4)
                _: await _press_for([KEY_W], .5)
            for i in 3: await process_frame
            var node: Node3D = stage.nodes[item.id]
            var body = stage.player
            var hips: Vector3 = (Transform3D(Basis.from_scale(node.scale)) * node.global_transform.affine_inverse()) * body._part[&"Body"].global_position
            var flying := " at %.1f m" % driving.altitude if driving.airborne() else ""
            check(room.grow(.001).has_point(hips) and body._sit > .9,
                "%s's hips are on the %s seat%s · %s in %s" % [who, object, flying, str(hips), str(room)])
            if CABIN_ROOF.has(object):
                var head: float = _mesh_top(body) - node.global_position.y
                var roof: float = CABIN_ROOF[object] + shift.y
                check(head < roof, "%s's head stays under the %s cabin roof · %.2f of %.2f m, at %.2f size" % [who, object, head, roof, body.scale.y])
            driving.abort(stage)
            await process_frame
            db.change({"remove": [item.id]})
    stage.play_as("player")
    Actor.unregister_kind(TALL)
    # A recoloured vehicle tints its windows: the army helicopter's swatch still turns to glass.
    for swatch: Color in [Color8(0x20, 0x4b, 0x5c), Driving.GLASS]:
        var palette := Image.create(16, 16, false, Image.FORMAT_RGB8)
        palette.fill(Color8(0x9e, 0xb2, 0x67))
        palette.fill_rect(Rect2i(8, 8, 8, 8), swatch)
        check(Driving.glass_of(ImageTexture.create_from_image(palette)).is_equal_approx(swatch), "Windows of colour %s turn to glass" % swatch.to_html(false))
    var plain := Image.create(16, 16, false, Image.FORMAT_RGB8)
    plain.fill(Color8(0x0f, 0x25, 0x32))
    check(Driving.glass_of(ImageTexture.create_from_image(plain)) == Driving.GLASS, "A palette with no window colour keeps the glass colour")


## How Builder moves a test model's own coordinates: centred across and along, base at zero.
func _footing(object: String) -> Vector3:
    var parts: Array = {"rotorcraft": ROTORCRAFT, "winged": WINGED, "saloon": SALOON}.get(object, [])
    if parts.is_empty(): return Vector3.ZERO
    var bounds: AABB = parts[0][1]
    for part: Array in parts: bounds = bounds.merge(part[1])
    return Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)


## The highest point of a node's visible meshes, in world space.
func _mesh_top(root_node: Node3D) -> float:
    var top := -INF
    for child: Node in root_node.find_children("*", "MeshInstance3D", true, false):
        var mesh := child as MeshInstance3D
        if not mesh.is_visible_in_tree(): continue
        top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
    return top


## Open vehicles: the rider stays visible astride the bike, rides with it, and steps off.
func _bike() -> void:
    var driving = stage.driving
    var item := _spot("bike", BIKE)
    check(not item.is_empty(), "Park a bike")
    if item.is_empty(): return
    await _enter(item.id)
    check(driving.active and driving.kind == "bike", "Get on the bike")
    if not driving.active: return
    await process_frame
    await _check_rider(item.id, BIKE, "bike")
    check(stage.player.ride_lean > .1, "The bike rider leans over the bars")
    await _press_for([KEY_W], 1.)
    await process_frame
    check(driving.speed > 2. and stage.player.visible, "Riding the bike keeps the rider visible · %.1f m/s" % driving.speed)
    await _check_rider(item.id, BIKE, "moving bike")
    await _press_for([KEY_S], 1.5)
    await keyboard(KEY_E)
    check(not driving.active and stage.player.visible and stage.player.ride == 0., "E gets off the bike and walks again")
    db.change({"remove": [item.id]})


## A low sports car: the driver still fits under its roof.
func _sport() -> void:
    var driving = stage.driving
    var item := _spot("sport", SPORT)
    check(not item.is_empty(), "Park a sports car")
    if item.is_empty(): return
    await _enter(item.id)
    check(driving.active and driving.seat_kind() == "sport", "Get into the sports car")
    if not driving.active: return
    await _check_rider(item.id, SPORT, "sports car")
    await keyboard(KEY_E)
    check(not driving.active and stage.player.scale.is_equal_approx(Vector3.ONE) and driving.glazed.is_empty(),
        "Getting out restores the driver's size and the car's own windows")
    db.change({"remove": [item.id]})


func _flight() -> void:
    var driving = stage.driving
    var heli := _spot("heli", HELI)
    check(not heli.is_empty(), "Park a helicopter on open ground")
    if heli.is_empty(): return
    var pad := Vector2(heli.x, heli.z)
    await _enter(heli.id)
    check(driving.active and driving.kind == "helicopter", "Get into the helicopter")
    if driving.active:
        await process_frame
        await _check_rider(heli.id, HELI, "helicopter")
    await _press_for([KEY_W], .6)
    check(driving.position.distance_to(pad) < .01 and not driving.airborne(), "A grounded helicopter doesn’t drive")
    await _press_for([KEY_SPACE], 1.5)
    check(driving.altitude > 4. and driving.airborne() and stage.player.position.y > 4., "Space climbs · %.1f m" % driving.altitude)
    await create_timer(.3).timeout
    check(game.ui.instruction.visible and game.ui.instruction_text.text.contains("Space climb"),
        "In a helicopter the controls show on screen · " + game.ui.instruction_text.text)
    check(stage._look_target().y < stage.player.position.y - 2., "The camera aims below the helicopter so the climb shows")
    await _press_for([KEY_SPACE], 5.)
    check(driving.altitude <= Driving.MAX_ALTITUDE + .001, "Altitude stops at the town ceiling · %.1f m" % driving.altitude)
    await keyboard(KEY_E)
    check(driving.active and driving.airborne() and driving.autopilot, "E in the air keeps you flying and heads home to land")
    await _press_for([KEY_W], .1)
    check(not driving.autopilot, "A flight key takes over from the autopilot")
    var height: float = driving.altitude
    await _press_for([KEY_W], 1.5)
    var flown: float = driving.position.distance_to(pad)
    check(flown > 6. and absf(driving.altitude - height) < .01, "W flies forward at height · %.1f m" % flown)
    await _press_for([KEY_D], .8)
    check(absf(angle_difference(0., driving.heading)) > .5, "D turns in the air · %.2f rad" % driving.heading)
    # Over the crate: no ground collision up here, and no landing on it.
    driving.altitude = 4.
    driving.target_height = 4.
    var box: Dictionary = db.objects[crate]
    driving.position = Vector2(box.x, box.z)
    driving.speed = 0.
    await _press_for([KEY_SHIFT], 5.)
    check(driving.airborne() and driving.altitude >= .99 and Vector2(box.x, box.z).distance_to(driving.position) < .5,
        "It flies over the crate and won’t land on it · %.1f m" % driving.altitude)
    driving.position = pad
    driving.heading = 0.
    driving.speed = 0.
    await _press_for([KEY_SHIFT], 1.5)
    check(not driving.airborne() and driving.altitude == 0., "Shift lands on open ground")
    await keyboard(KEY_E)
    check(not driving.active and stage.player.visible and db.native.can_stand(db.area, db.player, stage.RADIUS),
        "Get out after landing")

    var plane := _spot("plane", PLANE)
    check(not plane.is_empty(), "Park a plane on open ground")
    if plane.is_empty(): return
    var strip := Vector2(plane.x, plane.z)
    await _enter(plane.id)
    check(driving.active and driving.kind == "plane", "Get into the plane")
    if driving.active:
        await process_frame
        await _check_rider(plane.id, PLANE, "plane")
    await _press_for([KEY_W], .5)
    check(not driving.airborne() and driving.speed > 1. and driving.speed < 20.8 * .6, "Slow taxiing stays on the ground · %.1f m/s" % driving.speed)
    # Skip the take-off run: the island has no 30 m strip to spare.
    driving.position = strip
    driving.heading = 0.
    driving.speed = 20.8 * .6
    await _press_for([KEY_W], .6)
    check(not driving.airborne(), "Take-off speed alone doesn’t lift off: the pilot pulls up")
    driving.position = strip
    driving.speed = 20.8 * .6
    await _press_for([KEY_W, KEY_SPACE], 1.2)
    check(driving.airborne() and driving.altitude > 1., "W and Space at take-off speed lift off · %.1f m" % driving.altitude)
    # In the open middle of the island, well away from the keep-inside turn.
    driving.position = Vector2.ZERO
    driving.heading = 0.
    driving.pitch = 0.
    driving.altitude = 8.
    driving.speed = 20.8 * .7
    var cruising: float = driving.speed
    await _press_for([], .6)
    check(absf(driving.speed - cruising) < .5 and absf(driving.altitude - 8.) < .5, "With no keys the plane holds its speed and height")
    await _press_for([KEY_W], .6)
    check(driving.speed > cruising + 1.5, "W opens the throttle · %.1f m/s" % driving.speed)
    var fast: float = driving.speed
    await _press_for([KEY_S], .6)
    check(driving.speed < fast - 1.5, "S closes the throttle · %.1f m/s" % driving.speed)
    driving.position = Vector2.ZERO
    driving.heading = 0.
    driving.speed = 20.8 * .8
    var before: float = driving.heading
    _hold(KEY_A, true)
    await create_timer(.7).timeout
    check(driving.bank < -.1 and angle_difference(before, driving.heading) > .3, "A banks and turns · bank %.2f" % driving.bank)
    _hold(KEY_A, false)
    driving.position = Vector2.ZERO
    driving.speed = 20.8
    driving.altitude = 6.
    await _press_for([KEY_W, KEY_SPACE], 1.)
    check(driving.altitude > 7.5 and driving.pitch > .1, "Space pitches up and climbs · %.1f m" % driving.altitude)
    var high: float = driving.altitude
    driving.position = Vector2.ZERO
    await _press_for([KEY_SHIFT], 1.)
    check(driving.altitude < high - 1.5 and driving.pitch < -.1, "Shift pitches down and dives · %.1f m" % driving.altitude)
    check(stage._look_target().y < stage.player.position.y - 2., "The camera aims below a flying plane so height shows")
    # Too slow: it stalls and sinks.
    driving.position = Vector2.ZERO
    driving.pitch = 0.
    driving.altitude = 12.
    driving.speed = 20.8 * .25
    await _press_for([], .8)
    check(driving.stalled and driving.altitude < 10. and driving.controls().contains("Stalling"), "Below stall speed the plane sinks · %.1f m" % driving.altitude)
    var limits: Vector2 = Vector2(44., 44.) if db.outdoors(db.area) else db.dimensions(db.area)
    driving.position = Vector2.ZERO
    driving.pitch = 0.
    driving.altitude = 8.
    driving.speed = 20.8 * .8
    var inside := true
    for i in 40:
        await create_timer(.1).timeout
        inside = inside and absf(driving.position.x) <= limits.x and absf(driving.position.y) <= limits.y and driving.airborne()
    check(inside, "Flying level keeps the plane in the air and inside the place")
    await keyboard(KEY_E)
    check(driving.active, "E in the air keeps the plane flying")
    # It won't land on the crate.
    driving.position = Vector2(box.x, box.z)
    driving.heading = 0.
    driving.pitch = 0.
    driving.altitude = .3
    driving.speed = 20.8 * .4
    await _press_for([KEY_SHIFT], .15)
    check(driving.airborne(), "The plane won’t land on the crate · %.1f m" % driving.altitude)
    # Final approach straight onto the parking spot.
    driving.position = strip
    driving.heading = 0.
    driving.pitch = 0.
    driving.altitude = .3
    driving.speed = 20.8 * .4
    await _press_for([KEY_SHIFT], .4)
    check(not driving.airborne() and driving.speed <= 20.8 * .5 + .01, "The plane touches down on open ground")
    await _press_for([KEY_S], 1.5)
    await keyboard(KEY_E)
    check(not driving.active and stage.player.visible and db.native.can_stand(db.area, db.player, stage.RADIUS),
        "Get out of the plane after landing")


## A vehicle model shows at full strength: never X-rayed, faded or swapped for a ghost.
func _solid(id: String) -> bool:
    var node: Node3D = stage.nodes.get(id)
    if not is_instance_valid(node) or not node.is_visible_in_tree(): return false
    if stage.blocks.has(id) or stage.hidden.get(id, 0.) > 0.: return false
    for child: Node in node.find_children("*", "GeometryInstance3D", true, false):
        var mesh := child as GeometryInstance3D
        if mesh.transparency > 0.: return false
        var override := mesh.material_override as BaseMaterial3D
        if override and (override.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or override.albedo_color.a < 1.): return false
    return true


## Stand a few metres off the aircraft's side, as from a helipad, and expect E to board it.
func _reach(id: String, box: Vector3, what: String) -> void:
    var item: Dictionary = db.objects[id]
    var at := Vector2(item.x, item.z)
    var side := Vector2(cos(item.yaw), -sin(item.yaw))
    var forward := Vector2(sin(item.yaw), cos(item.yaw))
    var stood := Vector2.INF
    for offset: Vector2 in [side * (box.x * .5 + .9), -side * (box.x * .5 + .9), forward * (box.z * .5 + .9), -forward * (box.z * .5 + .9)]:
        if db.native.can_stand(db.area, at + offset, stage.RADIUS):
            stood = at + offset
            break
    check(stood.is_finite(), "Find room beside the %s" % what)
    if not stood.is_finite(): return
    var toward := at - stood
    stage.arrive(db.area, stood, atan2(toward.x, toward.y))
    for i in 40: await process_frame
    check(_solid(id), "The %s shows solid, not ghosted · hidden %.2f" % [what, stage.hidden.get(id, 0.)])
    check(stage.nearby() == id and game.label_for(id).begins_with("Get in"),
        "%.1f m from its centre the %s offers Get in · %s" % [stood.distance_to(at), what, game.label_for(id)])
    # Step back and walk up to it with the keys, as you would, with something else under
    # the resting pointer: E and its prompt answer the aircraft beside you.
    # With the view reset, W walks toward -z: start a few metres to the +z side.
    var back: Vector2 = at + Vector2(0., maxf(box.x, box.z) * .5 + 3.)
    var walked := false
    if db.native.can_stand(db.area, back, stage.RADIUS):
        stage.arrive(db.area, back, PI)
        for i in 10: await process_frame
        await _walk_up(id, 4.)
        walked = stage.nearby() == id
    check(walked, "Walking up with W reaches the %s · nearby %s, %.1f m" % [what, stage.nearby(), db.player.distance_to(at)])
    var decoy := await _decoy()
    for i in 3: await process_frame
    var target: String = game.interaction_target()
    check(stage.nearby() == id and target == id and game.ui.info.visible and game.ui.info_text.text.contains("Get in"),
        "Walked up to the %s, it is what E answers, whatever the pointer rests on · target %s, decoy %s, prompt %s" % [what, target, decoy, game.ui.info_text.text if game.ui.info.visible else "hidden"])
    await keyboard(KEY_E)
    await wait_for_walk()
    for i in 60:
        if stage.driving.active: break
        await process_frame
    if decoy == "qa_decoy": db.change({"remove": [decoy]})
    check(stage.driving.active and stage.driving.id == id, "E boards the %s · target %s, %s" % [what, target, stage.driving.notice])


## Hold W until the walker is beside the vehicle (it is what is nearby), at most `seconds`.
func _walk_up(id: String, seconds: float) -> void:
    _hold(KEY_W, true)
    var until := Time.get_ticks_msec() + int(seconds * 1000.)
    while Time.get_ticks_msec() < until and stage.nearby() != id: await process_frame
    _hold(KEY_W, false)
    for i in 6: await process_frame


## A crate where the resting pointer points, like a tree under the pointer when the player
## walked up to the helicopter. Returns its id, or what the pointer already rests on, or ""
## when the pointer is over no ground.
func _decoy() -> String:
    var mouse: Vector2 = root.get_mouse_position()
    var under: String = stage.pick(mouse)
    if not under.is_empty(): return under
    # A tall tower where the pointer's ray passes low enough over open ground.
    var origin: Vector3 = stage.camera.project_ray_origin(mouse)
    var ray: Vector3 = stage.camera.project_ray_normal(mouse)
    for step in range(6, 80):
        var hit: Vector3 = origin + ray * step
        if hit.y < .5 or hit.y > TOWER.y - .5: continue
        var item: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".tower", "qa_decoy", Vector2(hit.x, hit.z), 0.)
        if not db.change({"put": [item]}).is_empty(): continue
        for i in 30:
            if is_instance_valid(stage.nodes.get(item.id)): break
            await process_frame
        for i in 3: await process_frame
        if stage.pick(mouse) == item.id: return item.id
        db.change({"remove": [item.id]})
        await process_frame
    return ""


# A helicopter on the helipad: ghosted and no E. After landing anywhere, after a
# refused character switch while seated and after getting out mid-air, it is solid
# and E boards it from beside the hull.
func _aircraft_reach() -> void:
    var driving = stage.driving
    var heli := _spot("heli", HELI)
    check(not heli.is_empty(), "Park a helicopter for the reach checks")
    if heli.is_empty(): return
    var pad := Vector2(heli.x, heli.z)
    await _reach(heli.id, HELI, "parked helicopter")
    if not driving.active:
        db.change({"remove": [heli.id]})
        return
    # Z while seated: the switch is refused and you stay at the controls.
    await keyboard(KEY_Z)
    check(driving.active and driving.id == heli.id, "Z while seated keeps you in the helicopter")
    # Land somewhere else, get out, walk off, come back.
    await _press_for([KEY_SPACE], 1.)
    var away := Vector2.INF
    for ring in range(8, 30, 2):
        for index in 16:
            var spot: Vector2 = pad + Vector2.DOWN.rotated(index * TAU / 16) * ring
            if driving.clear(stage, spot, 0.):
                away = spot
                break
        if away.is_finite(): break
    check(away.is_finite(), "Find open ground to land on")
    if away.is_finite():
        driving.position = away
        driving.heading = 0.
        driving.speed = 0.
        await _press_for([KEY_SHIFT], 2.5)
        check(not driving.airborne(), "Land away from the pad")
        await keyboard(KEY_E)
        check(not driving.active, "Get out where it landed")
        for i in 10: await process_frame
        await _reach(heli.id, HELI, "helicopter landed away from its pad")
    if not driving.active:
        db.change({"remove": [heli.id]})
        return
    # Get out mid-air: E flies it home and lands it, then it is boardable again.
    await _press_for([KEY_SPACE], 1.)
    driving.position += Vector2(6., 0.)
    await keyboard(KEY_E)
    check(driving.autopilot, "E mid-air flies home to land")
    # The flight home itself is covered in atrium_world_test: start it right above home.
    driving.position = Vector2(driving._goal.x, driving._goal.z)
    var landed := false
    for i in 200:
        if not driving.airborne() and not driving.autopilot:
            landed = true
            break
        await create_timer(.1).timeout
    check(landed, "It lands by itself")
    await keyboard(KEY_E)
    check(not driving.active, "Get out after the automatic landing")
    for i in 10: await process_frame
    if driving.active and driving.id == heli.id:
        # Not landed in time: set it down so the later checks start on foot.
        driving.altitude = 0.
        driving.target_height = 0.
        driving.autopilot = false
        await keyboard(KEY_E)
    await _reach(heli.id, HELI, "helicopter after an automatic landing")
    if driving.active:
        await keyboard(KEY_E)
    if driving.active: driving.abort(stage)
    db.change({"remove": [heli.id]})


# A plane on a road: lampposts under the wings, no strip ahead. It turns on the
# spot, rolls past the posts, takes off from the road and flies to the airstrip.
func _plane_on_road() -> void:
    var driving = stage.driving
    # Search from where the test started, not from wherever the helicopter last set down:
    # its automatic landing spot varies, and some leave no open road within reach.
    var plane := _spot("plane", PLANE, boot_spot)
    if plane.is_empty(): plane = _spot("plane", PLANE)
    check(not plane.is_empty(), "Park a plane on the road · searched from %s" % [boot_spot])
    if plane.is_empty(): return
    var at := Vector2(plane.x, plane.z)
    await _enter(plane.id)
    check(driving.active and driving.kind == "plane", "Get into the plane")
    if not driving.active:
        db.change({"remove": [plane.id]})
        return
    # A low obstacle beside the road ahead, under the wing but clear of the fuselage.
    var posts: Array = []
    var gate := at + Vector2(0., 7.)
    var refusals: Array = []
    for ahead in [7., -7., 4.5, -4.5, 3., -3.]:
        # Only a stretch of road the plane can stand on before any post goes in.
        if not driving.clear(stage, at + Vector2(0., ahead), 0.):
            refusals.append("no road %+.1f m" % ahead)
            continue
        for x in [3.1, 3.4, 3.7, -3.1, -3.4, -3.7]:
            var post: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".post", "qa_post_%d" % posts.size(), at + Vector2(x, ahead), 0.)
            var refused: String = db.change({"put": [post]})
            if refused.is_empty():
                posts.append(post.id)
                gate = at + Vector2(0., ahead)
                break
            if refused not in refusals: refusals.append(refused)
        if not posts.is_empty(): break
    # The stage builds the post a frame or more after the put: wait for it, or the check races.
    var built := false
    for i in 120:
        if not posts.is_empty() and is_instance_valid(stage.nodes.get(posts[0])):
            built = true
            break
        await process_frame
    await process_frame
    check(built, "A lamppost stands beside the lane, under where the wing passes · %s" % ("built" if built else str(refusals)))
    var wide := Driving.new()
    wide.size = Vector2(PLANE.x + 2., PLANE.z)
    var passes: bool = driving.clear(stage, gate, 0.)
    var blocks: bool = not wide.clear(stage, gate, 0.)
    check(built and passes and blocks,
        "The lamppost under the wing doesn’t block the plane, though it blocks anything that wide on the ground · plane passes %s, wide blocked %s, gate %s" % [passes, blocks, str(gate - at)])
    driving.heading = 0.
    var facing: float = driving.heading
    var standing: Vector2 = driving.position
    await _press_for([KEY_A], .8)
    check(absf(angle_difference(facing, driving.heading)) > .3 and driving.position.distance_to(standing) < .05,
        "A plane at a standstill turns on the spot · %.2f rad" % angle_difference(facing, driving.heading))
    await _press_for([KEY_D], .8)
    check(driving.controls().contains("H fly to the airstrip"), "The controls offer the airstrip · " + driving.controls())
    var strip: Dictionary = driving.airstrip(stage)
    await keyboard(KEY_H)
    if strip.is_empty():
        check(driving.notice.contains("airstrip") and not driving.autopilot, "With no runway H says so · " + driving.notice)
    else:
        check(driving.autopilot and driving._departing, "H heads for the airstrip · " + driving.notice)
        var flew := false
        for i in 80:
            if driving.airborne():
                flew = true
                break
            await create_timer(.1).timeout
        check(flew, "It lines up on a straight run and takes off from the road · %s" % driving.notice)
        var down := false
        for i in 400:
            if not driving.airborne() and not driving.autopilot:
                down = true
                break
            await create_timer(.1).timeout
        check(down and driving.position.distance_to(Vector2(strip.x, strip.z)) < 15.,
            "It flies to the airstrip and lands · %.1f m off" % driving.position.distance_to(Vector2(strip.x, strip.z)))
    # Whatever happened, E on the ground always gets you out.
    if driving.airborne():
        driving.altitude = 0.
        driving.speed = 0.
    await keyboard(KEY_E)
    check(not driving.active and stage.player.visible, "E gets out of the plane · " + driving.notice)
    db.change({"remove": posts + [plane.id]})


## Straight open stretches for a vehicle this size: `behind` to `ahead` metres along a
## heading, searched around the walker on headings that run across the island's grid.
func _lanes(box: Vector3, kind: String, behind: int, ahead: int, yaws: Array, beside: float) -> Array:
    var found: Array = []
    var limits: Vector2 = db.dimensions(db.area)
    var reach: float = maxf(box.z * .5, beside)
    var scout := Driving.new()
    scout.size = Vector2(box.x, box.z)
    scout.kind = kind
    for ring in range(4, 40, 2):
        for index in 24:
            var at: Vector2 = db.player + Vector2.DOWN.rotated(index * TAU / 24) * ring
            for yaw: float in yaws:
                var forward := Vector2(sin(yaw), cos(yaw))
                var open := true
                for metre in range(-behind, ahead + 1):
                    var on: Vector2 = at + forward * metre
                    # Inside the build area, with room for posts and railings alongside.
                    if absf(on.x) + reach > limits.x or absf(on.y) + reach > limits.y or not scout.clear(stage, on, yaw):
                        open = false
                        break
                if open: found.append({"at": at, "yaw": yaw})
    return found


## Put each [object, spot, yaw] in turn; returns the ids put, or [] (and removes them) if any
## is refused, saying why in `_refused`.
var _refused := ""
func _put_all(parts: Array, spare := 0) -> Array:
    var ids: Array = []
    for part: Array in parts:
        var item: Dictionary = db.create(SharedObjects.PREFIX + FLEET + "." + part[0], "qa_%s_%d" % [part[0], ids.size()], part[1], part[2])
        _refused = db.change({"put": [item]})
        # Up to `spare` posts may be left out where a tree or a stone already stands.
        if not _refused.is_empty() and part[0] == "post" and spare > 0:
            spare -= 1
            continue
        if not _refused.is_empty():
            _refused = "%s %d: %s" % [part[0], ids.size(), _refused]
            if ids: db.change({"remove": ids})
            return []
        ids.append(item.id)
    for i in 60:
        if is_instance_valid(stage.nodes.get(ids[-1])): break
        await process_frame
    await process_frame
    return ids


# A car on the bridge approach, nosed into the railing at an angle: W drives it off
# along the railing. A car meeting a wall at an angle glances off it, it doesn't stop dead.
func _car_glances() -> void:
    var driving = stage.driving
    var tried: Array = []
    # A railing of posts along one side of a lane, too close together to drive between.
    var ids: Array = []
    var yaw := 0.
    var at := Vector2.ZERO
    var hand := 1.
    for lane: Dictionary in _lanes(CAR, "car", 1, 8, [0., PI * .5, PI, -PI * .5], 2.):
        yaw = lane.yaw
        at = lane.at
        for way: float in [1., -1.]:
            var parts: Array = []
            for i in 11: parts.append(["post", at + Vector2(cos(yaw), -sin(yaw)) * way * (CAR.x * .5 + .6) + Vector2(sin(yaw), cos(yaw)) * (-1. + i * .95), yaw])
            parts.append(["car", at - Vector2(cos(yaw), -sin(yaw)) * way * 1.5, yaw])
            ids = await _put_all(parts, 2)
            if ids:
                hand = way
                break
            if _refused not in tried: tried.append(_refused)
        if ids: break
    _refused = str(tried)
    var forward := Vector2(sin(yaw), cos(yaw))
    var side := Vector2(cos(yaw), -sin(yaw)) * hand
    check(not ids.is_empty(), "A railing stands beside a lane · %s" % _refused)
    if ids.is_empty(): return
    await _enter(ids[-1])
    check(driving.active and driving.id == ids[-1], "Get into the car by the railing")
    if not driving.active:
        db.change({"remove": ids})
        return
    # Where you left it: turned into the railing and up against it.
    driving.heading = yaw + .3 * hand
    var spot: Vector2 = at - side * 1.5
    while driving.clear(stage, spot + side * .05, driving.heading) and (spot - at).dot(side) < 2.: spot += side * .05
    driving.position = spot
    driving.speed = 0.
    for i in 3: await process_frame
    var from: Vector2 = driving.position
    await _press_for([KEY_W], 1.5)
    var gone: float = (driving.position - from).dot(forward)
    check(gone > 4. and driving.clear(stage, driving.position, driving.heading),
        "W drives the car off along the railing, not stuck against it · %.1f m, %.1f m/s" % [gone, driving.speed])
    await _press_for([KEY_S], 2.)
    await keyboard(KEY_E)
    if driving.active: driving.abort(stage)
    db.change({"remove": ids})


# A plane landed on a road between lampposts, its nose up to another: it turns on its
# wheels with A or D and taxis out the way it came, to take off again.
func _plane_boxed_in() -> void:
    var driving = stage.driving
    var ids: Array = []
    var yaw := 0.
    var at := Vector2.ZERO
    for lane: Dictionary in _lanes(PLANE, "plane", 8, 3, [0., PI * .5, PI, -PI * .5], PLANE.x * .5 + .2):
        yaw = lane.yaw
        at = lane.at
        var forward := Vector2(sin(yaw), cos(yaw))
        var side := Vector2(cos(yaw), -sin(yaw))
        ids = await _put_all([["post", at + forward * 2.5, yaw], ["post", at + forward * 1.5 + side * .95, yaw],
            ["post", at + forward * 1.5 - side * .95, yaw], ["plane", at - forward * 9., yaw]])
        if ids: break
    check(not ids.is_empty(), "Lampposts stand on a road · %s" % _refused)
    if ids.is_empty(): return
    await _enter(ids[-1])
    check(driving.active and driving.kind == "plane", "Get into the plane")
    if not driving.active:
        db.change({"remove": ids})
        return
    # Where it rolled to a stop after landing: between the posts, nose to the third.
    driving.position = at
    driving.heading = yaw
    driving.speed = 0.
    for i in 3: await process_frame
    check(driving.clear(stage, at, yaw), "The plane stands clear of the posts around its nose")
    await _press_for([KEY_W], 1.)
    check(driving.position.distance_to(at) < .6, "The lamppost ahead stops it rolling forward · %.2f m" % driving.position.distance_to(at))
    var facing: float = driving.heading
    await _press_for([KEY_A], 1.2)
    var turned := absf(angle_difference(facing, driving.heading))
    check(turned > .5 and driving.position.distance_to(at) < .6,
        "A turns the plane on its wheels past the lampposts · %.2f rad" % turned)
    # Turned round, it taxis back out between the posts.
    await _press_for([KEY_A], 2.)
    var out: Vector2 = driving.position
    await _press_for([KEY_W], 1.5)
    check(driving.position.distance_to(out) > 2.,
        "Turned away from the lampposts, W taxis it clear · %.1f m, turned %.2f rad, clear %s" % [driving.position.distance_to(out), angle_difference(yaw, driving.heading), driving.clear(stage, driving.position, driving.heading)])
    await _press_for([KEY_S], 2.)
    for i in 5: await process_frame
    await keyboard(KEY_E)
    if driving.active: driving.abort(stage)
    db.change({"remove": ids})


# A car on the bridge with someone standing in the lane: people never block a
# vehicle. They step aside, or with no room the vehicle edges past.
func _people_in_lane() -> void:
    var driving = stage.driving
    # A car with 14 m of open lane ahead.
    var scout := Driving.new()
    scout.size = Vector2(CAR.x, CAR.z)
    var item: Dictionary = {}
    for ring in range(4, 36, 2):
        for index in 24:
            var spot: Vector2 = db.player + Vector2.DOWN.rotated(index * TAU / 24) * ring
            for yaw in [0., PI * .5, PI, -PI * .5]:
                var ahead := Vector2(sin(yaw), cos(yaw))
                var open := true
                for metre in range(0, 15):
                    if not scout.clear(stage, spot + ahead * metre, yaw):
                        open = false
                        break
                if not open: continue
                var lane_car: Dictionary = db.create(SharedObjects.PREFIX + FLEET + ".car", "qa_lane_car", spot, yaw)
                if db.change({"put": [lane_car]}).is_empty():
                    item = lane_car
                    break
            if item: break
        if item: break
    check(not item.is_empty(), "Park a car with 14 m of open lane")
    if item.is_empty(): return
    var at := Vector2(item.x, item.z)
    var forward := Vector2(sin(item.yaw), cos(item.yaw))
    var side := Vector2(cos(item.yaw), -sin(item.yaw))
    var cast = game.plugins._content.cast
    var base := "qa_bystander"
    cast.put(base, "player", at + forward * 5. + side * .4, item.yaw)
    cast.refresh("")
    var body = cast.body(base)
    check(is_instance_valid(body) and body.visible, "A character stands in the car's lane")
    if not is_instance_valid(body): return
    await _enter(item.id)
    check(driving.active, "Get in behind the character")
    var from: Vector2 = driving.position
    await _press_for([KEY_W], 1.5)
    var moved: float = (driving.position - from).dot(forward)
    var rel: Vector2 = Vector2(body.position.x, body.position.z) - driving.position
    check(moved > 6., "The car drives on past the character · %.1f m" % moved)
    check(absf(rel.dot(side)) >= CAR.x * .5 + .3 or rel.dot(forward) < -CAR.z * .5,
        "The character stepped out of the way · %.2f m off the centre line" % rel.dot(side))
    check(db.native.can_stand(db.area, Vector2(body.position.x, body.position.z), .2), "…onto open ground")
    await _press_for([KEY_S], 2.5)
    await keyboard(KEY_E)
    cast.spots().erase(base)
    cast.refresh("")
    db.change({"remove": [item.id]})


func exercise():
    root.size = Vector2i(1280, 800)
    await boot()
    stage = game.stage
    game.force_input = true
    game.close_all()
    await process_frame
    # Without vehicles, walking is unchanged.
    var walker: Vector2 = db.player
    boot_spot = walker
    await _press_for([KEY_W], .6)
    check(db.player.distance_to(walker) > .5 and not stage.driving.active and stage.player.visible, "Walking works with no vehicles")
    _manifest_rules()
    if not _fleet():
        await done()
        return
    var found := _park()
    check(found, "Park a car with an open lane and a crate ahead")
    if not found:
        await done()
        return
    game.close_all()
    await process_frame
    await _drive()
    await _bike()
    await _sport()
    await _seats()
    await _flight()
    await _aircraft_reach()
    await _plane_on_road()
    await _car_glances()
    await _plane_boxed_in()
    await _people_in_lane()
    await _fallbacks()
    await done()
