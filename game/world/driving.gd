extends RefCounted
## Driving a placed vehicle: a Shared Object whose collection declares one. The vehicle
## stays an ordinary saved object. Only its parked pose changes, once, on exit, through
## a validated put. Every failure returns the player to walking at a valid spot, and
## nothing here runs until the player gets into a vehicle.

## Steering rate in radians per second at full lock, by vehicle kind.
const TURN := {"car": 1.55, "bike": 2.05, "quad": 2.2, "helicopter": 1.4, "plane": .95}
## The widest probe the native walk check accepts.
const PROBE_MAX := .7
const EXIT_GAP := .16
## The camera sits further back from a vehicle than from a walker.
const CLIMB := 4.5
## Highest flight, in metres: over the whole town, as in the Gideon Atrium (17–38 m).
const MAX_ALTITUDE := 38.
const HOVER_FLOOR := 1.
## Helicopter taps: the first lifts to LIFT metres, each later one climbs TAP_CLIMB more.
const LIFT := 8.
const TAP_CLIMB := 6.
## Height the autopilot flies home at, and how far out a plane lines up to land.
const CRUISE := 20.
const APPROACH := 70.
## A full tank lasts 1.6 km, as in the original fleet. Parking at a bay or pump refuels.
const FUEL_PER_METRE := 1. / 16.
const REFUEL_REACH := 6.
## Parachute: launch arc, then a steerable glide that sinks slower once the canopy fills.
const GLIDE_LAUNCH := .9
## Seat surface height above the vehicle's base, as in the original fleet (sport cars sit low).
const SEAT_HEIGHT := {"sport": .48, "car": .91, "bike": .85, "quad": .81, "helicopter": 1.05, "plane": 1.04}
## Seats across and along the vehicle, as fractions of its width and length, driver first,
## from the original fleet: left-hand drive, a single saddle just behind the middle.
const SEATS := {
    "car": [Vector2(.205, .084), Vector2(-.205, .084), Vector2(.205, -.104), Vector2(-.205, -.104)],
    "sport": [Vector2(.2, 0.), Vector2(-.2, 0.)],
    "bike": [Vector2(0., -.05)], "quad": [Vector2(0., -.05)],
    "helicopter": [Vector2(.185, .177), Vector2(-.185, .177), Vector2(.185, 0.), Vector2(-.185, 0.),
        Vector2(.185, -.174), Vector2(-.185, -.174)],
    "plane": [Vector2(.18, .05), Vector2(-.18, .05)]}
## The cabin is measured between these heights above the seat surface, from the hips to the
## shoulders: its walls and windows are there, a helicopter's rotor and a plane's wings are not.
const SHOULDERS := Vector2(.1, .6)
## Cabin measuring: slices along the vehicle, and how far in from its ends the rows stay.
const CABIN_SLICE := .25
const ROW_MARGIN := .3
## The cabin ends where the vehicle is narrower than this share of its width at the driver.
const CABIN_NARROWING := .6
## A vertical gap this wide between a cabin's top and anything above it (a rotor on its mast)
## ends the roof; a roof lower than CABIN_HEADROOM over the seat is a sill, not a roof.
const ROOF_GAP := .15
const CABIN_HEADROOM := .45
## How far a recoloured vehicle's window swatch may be from GLASS, as an RGB distance.
const GLASS_TINT := .14
## Followers this close when you get in ride along in the free seats.
const BOARD_REACH := 8.
## Palm targets in body space: handlebars ahead of a saddle, a wheel or yoke in a cabin.
const BARS := Vector3(.21, .2, .4)
## Room left between the top of a seated head and the cabin roof, in metres.
const HEADROOM := .05
## The Atrium fleet's window colour in its palette textures (the original's 0x24475a, as
## exported); inside a closed cabin it turns see-through so the crew shows through the glass.
const GLASS := Color8(0x18, 0x4e, 0x6b)
const GLASS_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
uniform sampler2D albedo_texture : source_color, filter_nearest_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec3 glass : source_color;
uniform float roughness_value = 0.8;
void fragment() {
    vec4 colour = texture(albedo_texture, UV) * tint;
    float pane = 1.0 - step(0.035, distance(colour.rgb, glass));
    ALBEDO = mix(colour.rgb, colour.rgb * 0.8 + vec3(0.04, 0.07, 0.09), pane);
    ROUGHNESS = mix(roughness_value, 0.08, pane);
    METALLIC = 0.0;
    SPECULAR = mix(0.5, 0.9, pane);
    ALPHA = mix(1.0, 0.28, pane);
}
"""
const WHEEL := Vector3(.13, .24, .33)
## Fractions of top speed: lift-off, and the slowest a plane flies before it stalls.
const TAKEOFF := .6
## Half the width of a plane's fuselage and wheels, the part that needs open road.
const FUSELAGE := .55
## The shortest straight run a plane takes off from, in metres.
const TAKEOFF_RUN := 18.
## How fast a vehicle edges past someone who has nowhere to step aside to, in m/s.
const NUDGE := 1.2
## A vehicle that runs into the edge of something at an angle turns along it by up to one of
## these angles a step, and carries on, rather than stopping dead against a post, a kerb or
## a railing. Head on, none of them clears and it stops.
const GLANCE := [.05, .1, .18, .28]
## Pressed against something at a standstill, the wheels still turn the vehicle away, at
## this share of full lock, while you hold W or S.
const PUSH_STEER := .6
## A drive map's dark seam that wheels roll over, such as the joint where a bridge deck
## meets the road: at most SEAM_THICK metres thin and SEAM_SPAN metres long. Railings,
## kerbs and walls run longer, so they still block.
const SEAM_THICK := 1.5
const SEAM_SPAN := 14.
## How fast people step out of a vehicle's way, in m/s.
const STEP_ASIDE := 3.2
const STALL := .5
## Plane handling: steepest nose up and down, widest bank, and how fast a stall sinks.
const PITCH_UP := .32
const PITCH_DOWN := .38
const BANK_MAX := .6
const STALL_SINK := 4.
## Gravity's pull along the flight path, in m/s² per radian of pitch.
const SLOPE_PULL := 7.
const ZOOM := {"car": 1.45, "bike": 1.2, "quad": 1.2, "helicopter": 1.9, "plane": 2.1}

var active := false
var id := ""
var kind := ""
var top_speed := 0.
var position := Vector2.ZERO
var heading := 0.
var speed := 0.
var altitude := 0.
var bank := 0.
var pitch := 0.
## True while a plane flies below its stall speed and sinks.
var stalled := false
## Width (X) and length (Z) of the footprint in metres.
var size := Vector2.ONE
## A short message for the host to show, cleared once read.
var notice := ""
var _home := {}
var _home_transform := Transform3D.IDENTITY
var _from := Vector2.ZERO
var _warned := 0
## Height a helicopter holds when no key is held, set by taps of Space and Shift.
var target_height := 0.
## Flying itself home to land: on E in the air, until a flight key takes over.
var autopilot := false
var _final := false
## On the ground, flying itself to the airstrip: line up on the longest clear run, then take off.
var _departing := false
## The place's airstrip, found once per place: {"area", "at", "yaw"}, or an empty "area" without one.
var _strip := {}
## Where the autopilot flies to and lands: where the flight started, or the airstrip.
var _goal := {}
var _depart_yaw := INF
var _depart_tries := 0
## Metres backed off a post while turning for this take-off run.
var _depart_backed := 0.
var _up_was := false
var _down_was := false
## Height of the ground or rooftop pad under the vehicle.
var floor_height := 0.
## Rooftop pads from the place, each {"at": Vector2, "height": float, "radius": float}.
var pads: Array = []
## Where vehicles refuel: parking bays and pumps.
var fuel_points: Array[Vector2] = []
## Percent left in the tank of the vehicle being driven.
var fuel := 100.
var _dry_warned := false
## Gliding down by parachute after stepping off a rooftop pad.
var gliding := false
var _glide := {}
var _canopy: Node3D
## A walking hint for the banner, such as "E · Use the toilet", set by the place's details.
var hint := ""
## The throttle being held, and whether the last roll ran into something.
var _pushing := 0.
var _stuck := false
## The side the last glance turned to, so a long scrape keeps turning the same way.
var _glance_side := 1.
## Followers riding along, in seat order after the driver.
var passengers: Array[Node3D] = []
## Height of the vehicle being driven, from its object size.
var _height := 1.5
var _roof := -1.
## The cabin around the driver's seat: half its width (x) and its back and front ends along the
## vehicle (y, z), in metres in the vehicle's space. Zero where there is no cabin to measure.
var _cabin := Vector3.ZERO
## Surfaces given see-through glass while the cabin is occupied: [mesh, surface] pairs.
var glazed: Array = []
static var _glass_shader: Shader
## Measured cabins and roofs by vehicle model, so boarding again doesn't measure again.
static var _cabins := {}
## Window colour per palette texture, by texture instance.
static var _glass_colours := {}


static func spec_of(db, item_id: String) -> Dictionary:
    var spec: Dictionary = db.spec(item_id)
    # A placeholder for a removed collection keeps the old profile. It is not drivable.
    if spec.get("shared_missing", false): return {}
    var vehicle: Variant = spec.get("vehicle")
    return vehicle if vehicle is Dictionary and vehicle.get("kind", "") in TURN else {}


func take_notice() -> String:
    var text := notice
    notice = ""
    return text


func zoom_factor() -> float:
    # Pull back as an aircraft climbs, so the ground stays in view below it.
    return ZOOM.get(kind, 1.4) * (1. + altitude * .03) if active else 1.


func airborne() -> bool:
    return active and (gliding or altitude > floor_height + .05)


## The control line shown while the player is in a vehicle.
func controls() -> String:
    if not active: return hint
    if gliding: return L10n.text("Parachute · A/D steer · W glide faster   ·   %d m") % roundi(altitude)
    if _departing: return L10n.text("Taking off for the airstrip · any flight key takes over")
    if autopilot: return L10n.text("Flying back to land · any flight key takes over   ·   %d m") % roundi(altitude)
    var tank := L10n.text("  ·  fuel %d%%") % ceili(fuel)
    match kind:
        "helicopter":
            if not airborne(): return L10n.text("Tap Space climb · W/S speed · A/D turn · H horn · L lights · E get out") + tank
            return L10n.text("Tap Space climb · Shift land · W/S · A/D · E fly home  ·  %d m") % roundi(altitude) + tank
        "plane":
            if stalled: return L10n.text("Stalling · W for speed · Shift to dive")
            if airborne(): return L10n.text("W/S speed · A/D bank · Space climb · Shift dive · E land · H airstrip  ·  %d m") % roundi(altitude) + tank
            return L10n.text("W speed up · Space lift off at speed · A/D turn, on the spot too · H fly to the airstrip · E get out") + tank
    return L10n.text("W/S speed · A/D steer · H horn · L lights · E get out") + tank


## Get into a parked vehicle. Returns a problem for the player, or an empty string.
func enter(stage, item_id: String) -> String:
    if gliding: return L10n.text("You’re still in the air.")
    if active: return L10n.text("Get out of the %s first.") % stage.db.title(id)
    var db = stage.db
    var item: Dictionary = db.objects.get(item_id, {})
    var vehicle := spec_of(db, item_id)
    if item.is_empty() or vehicle.is_empty() or item.holder or item.on or item.get("packed", false):
        return L10n.text("This can’t be driven.")
    if item.area != db.area or stage.surface or stage.editing or stage.flight.active:
        return L10n.text("Vehicles can’t be driven here.")
    var node: Node3D = stage.nodes.get(item_id)
    if not is_instance_valid(node): return L10n.text("This vehicle hasn’t loaded yet.")
    var dimensions: Array = db.spec(item_id).size
    stage.stand(true)
    stage.footpath.cancel()
    id = item_id
    kind = vehicle.kind
    top_speed = vehicle.speed
    size = Vector2(maxf(dimensions[0], .2), maxf(dimensions[1], .2))
    _height = maxf(float(dimensions[2]) if dimensions.size() > 2 else 1.5, .3)
    _roof = -1.
    position = Vector2(item.x, item.z)
    heading = item.yaw
    speed = 0.
    altitude = 0.
    bank = 0.
    pitch = 0.
    stalled = false
    target_height = 0.
    autopilot = false
    _final = false
    _departing = false
    _depart_yaw = INF
    floor_height = 0.
    _up_was = Input.is_key_pressed(KEY_SPACE)
    _down_was = Input.is_key_pressed(KEY_SHIFT)
    fuel = clampf(float(db.settings.get("vehicle_fuel", {}).get(item_id, 100.)), 0., 100.)
    if fuel < 100. and _near_pump(position):
        fuel = 100.
        notice = "Refuelled."
    _home = item.duplicate(true)
    _goal = _home
    _home_transform = node.transform
    _from = db.player
    active = true
    stage.velocity = Vector2.ZERO
    # The driver stays in view: astride a bike or quad, behind the wheel in a cabin.
    stage.player.visible = true
    _place(stage)
    _board(stage, int(vehicle.get("seats", 1)))
    _seat(stage, 1.)
    return ""


func advance(stage, dt: float, move: Vector2, descend: bool) -> void:
    if not active: return
    if gliding:
        _glide_step(stage, dt, move)
        return
    if not _intact(stage):
        abort(stage)
        notice = L10n.text("The vehicle changed, so you’re back on foot.")
        return
    var throttle := -move.y
    var steer := move.x
    var was := position
    if fuel <= 0.: throttle = minf(throttle, 0.)
    match kind:
        "helicopter": _hover(stage, dt, throttle, steer, descend)
        "plane": _fly(stage, dt, throttle, steer, descend)
        _: _drive(stage, dt, throttle, steer)
    _burn(position.distance_to(was))
    if not airborne(): _make_way(stage, dt)
    _place(stage)
    _seat(stage, dt)
    # Keep the saved walking spot valid while the body rides along.
    var under := position
    if not airborne() and stage.db.native.can_stand(stage.db.area, under, stage.RADIUS + .03) \
            and (not stage.db.outdoors(stage.db.area) or stage.bay.can_walk(under)):
        stage.db.player = under
    stage.db.heading = heading
    # Follow behind the vehicle once it is moving.
    if absf(speed) > 1.5:
        var behind := heading + PI if speed > 0. else heading
        stage.orbit = lerp_angle(stage.orbit, behind, 1. - exp(-1.6 * dt))


## Park here and walk away. Returns a problem for the player, or an empty string.
func leave(stage) -> String:
    if not active or gliding: return ""
    if airborne():
        if kind in ["helicopter", "plane"]:
            # E in the air flies home and lands, as in the Gideon Atrium.
            autopilot = true
            _final = false
            _goal = _home
            return L10n.text("Flying back to land. Any flight key takes over.")
        return L10n.text("Land first.")
    if floor_height > .05: return _jump(stage)
    var db = stage.db
    if not _intact(stage):
        abort(stage)
        return L10n.text("The vehicle changed, so you’re back on foot.")
    var moved := not (Vector2(_home.x, _home.z).is_equal_approx(position) and is_equal_approx(_home.yaw, heading))
    if fuel < 100. and _near_pump(position):
        fuel = 100.
        notice = "Refuelled."
    _save_fuel(db)
    var spot := _exit_spot(stage, position, heading)
    if not moved:
        _finish(stage, spot if spot.is_finite() else _from)
        return ""
    if not spot.is_finite():
        # Nowhere to step out next to the new spot. Park where it started.
        _restore(stage)
        _finish(stage, _from)
        return L10n.text("There’s no room to get out there, so the vehicle went back.")
    var item: Dictionary = db.objects[id].duplicate(true)
    item.x = position.x
    item.z = position.y
    item.yaw = wrapf(heading, -PI, PI)
    var before: Vector2 = db.player
    db.player = spot
    var problem: String = db.change({"put": [item]})
    if problem:
        db.player = before
        _restore(stage)
        _finish(stage, _from if db.native.can_stand(db.area, _from, stage.RADIUS) else stage.free_spot(db.area, _from))
        return L10n.text("Couldn’t park here (%s). The vehicle went back.") % problem
    if not db.native.can_stand(db.area, spot, stage.RADIUS):
        spot = stage.free_spot(db.area, spot)
    _finish(stage, spot)
    return ""


## Drop back to walking without saving anything.
func abort(stage) -> void:
    if not active: return
    if stage.db.objects.has(id) and stage.db.objects[id].get("x") == _home.get("x") \
            and stage.db.objects[id].get("z") == _home.get("z"):
        _restore(stage)
    var at := _from
    if not stage.db.native.can_stand(stage.db.area, at, stage.RADIUS):
        at = stage.free_spot(stage.db.area, at)
    _finish(stage, at)


func _finish(stage, at: Vector2) -> void:
    active = false
    gliding = false
    autopilot = false
    floor_height = 0.
    if is_instance_valid(_canopy): _canopy.queue_free()
    _canopy = null
    var db = stage.db
    db.player = at
    db.heading = heading
    stage.velocity = Vector2.ZERO
    stage.footpath.cancel()
    _unseat(stage)
    stage.player.visible = true
    stage.player.position = Vector3(at.x, stage.altitude(at), at.y)
    stage.player.rotation = Vector3(0., heading, 0.)
    id = ""
    kind = ""
    speed = 0.
    altitude = 0.


func _restore(stage) -> void:
    var node: Node3D = stage.nodes.get(id)
    if is_instance_valid(node): node.transform = _home_transform


func _intact(stage) -> bool:
    var db = stage.db
    var item: Dictionary = db.objects.get(id, {})
    if item.is_empty() or item.area != db.area or item.holder or item.get("packed", false): return false
    if item.x != _home.x or item.z != _home.z or item.yaw != _home.yaw: return false
    return is_instance_valid(stage.nodes.get(id)) and not spec_of(db, id).is_empty()


func _place(stage) -> void:
    var node: Node3D = stage.nodes.get(id)
    if not is_instance_valid(node): return
    var lift := _home_transform.origin.y - float(_home.get("y", 0.))
    var basis := Basis(Vector3.UP, heading) * Basis(Vector3.BACK, bank) * Basis(Vector3.RIGHT, -pitch)
    node.transform = Transform3D(basis, Vector3(position.x, float(_home.get("y", 0.)) + lift + altitude, position.y))
    if _roof <= 0.: _measure_cabin(node)
    if closed() and glazed.is_empty(): _glaze(node)
    stage.player.transform = node.transform * seat_transform(stage)
    stage.player.rotation = Vector3(0., heading, 0.) if kind in ["car", "bike", "quad"] else stage.player.rotation


## The seat class for this vehicle: low sports cars sit lower than other cars.
func seat_kind() -> String:
    if kind == "car" and _height < 1.4: return "sport"
    return kind


## Where the driver's body stands, in the vehicle's own space: the seat surface less the
## seated hip height, so the hips rest on the cushion whatever the character's size.
func seat_transform(stage, slot := 0, body: Node3D = null) -> Transform3D:
    if not body: body = stage.player
    var seat: String = seat_kind()
    var places: Array = SEATS.get(seat, [Vector2.ZERO])
    var across: Vector2 = places[clampi(slot, 0, places.size() - 1)]
    var node: Node3D = stage.nodes.get(id)
    var scale := node.scale if is_instance_valid(node) else Vector3.ONE
    # The node may be scaled to the object's size; keep the body at its own size.
    var fit := crew_fit(body)
    var spot := seat_spot(across, places)
    var local := Vector3(spot.x, fit.x, spot.y)
    var unscale := Vector3.ONE / scale.max(Vector3.ONE * .001)
    return Transform3D(Basis.from_scale(unscale * fit.y), local * unscale)


## Inside a closed cabin, how high the body sits (x) and how far it is scaled (y) so the top
## of its head stays HEADROOM under the roof: first sink into the seat, then shrink the crew.
func crew_fit(body: Node3D) -> Vector2:
    var surface := seat_surface()
    var hips: float = .458 * (body._model.scale.y if body.get("_model") else .841) - .04
    if not closed() or _roof <= 0.: return Vector2(surface - hips, 1.)
    var above: float = maxf(float(body.get_meta(&"seated_top", 1.)) - hips, .1)
    var limit := _roof - HEADROOM
    var lowest := surface * .6
    var seat := clampf(limit - above, lowest, surface)
    var grow := 1.
    if seat + above > limit: grow = clampf((limit - seat) / above, .5, 1.)
    return Vector2(seat - hips * grow, grow)


## The seat cushion's height above the vehicle's base.
func seat_surface() -> float:
    return minf(float(SEAT_HEIGHT.get(seat_kind(), .9)), _height * .8)


## Where a seat lies across (x) and along (y) the vehicle. The seat table spreads seats over
## the vehicle's size, which also counts a helicopter's rotor and a plane's wings: inside a
## measured cabin, seats spread over the cabin's width instead, and rows that would fall
## outside it (on a tail boom) close up inside it, front row first.
func seat_spot(across: Vector2, places: Array) -> Vector2:
    var x := across.x * size.x
    var z := across.y * size.y
    if _cabin == Vector3.ZERO: return Vector2(x, z)
    x = across.x * minf(size.x, _cabin.x * 2.)
    var back := INF
    var front := -INF
    for place: Vector2 in places:
        back = minf(back, place.y * size.y)
        front = maxf(front, place.y * size.y)
    var lo := maxf(back, _cabin.y + ROW_MARGIN)
    var hi := minf(front, _cabin.z - ROW_MARGIN)
    if lo > hi: return Vector2(x, clampf(z, _cabin.y, _cabin.z))
    if front - back < .001: return Vector2(x, clampf(z, lo, hi))
    return Vector2(x, lerpf(lo, hi, (z - back) / (front - back)))


## Measure the cabin and its roof from the vehicle's own meshes. Saddles have no cabin; a
## plain box (no corners between seat and shoulders near the seat) keeps the seat table.
func _measure_cabin(node: Node3D) -> void:
    var meshes := node.find_children("*", "MeshInstance3D", true, false).map(func(m: MeshInstance3D): return m.mesh.get_instance_id() if m.mesh else 0)
    var key := "%s|%s|%s|%s" % [kind, size, node.scale, meshes]
    if _cabins.has(key):
        _cabin = _cabins[key][0]
        _roof = _cabins[key][1]
        return
    _measure_cabin_now(node)
    _cabins[key] = [_cabin, _roof]


func _measure_cabin_now(node: Node3D) -> void:
    _roof = roof_of(node)
    _cabin = Vector3.ZERO
    if kind in ["bike", "quad"]: return
    var surface := seat_surface()
    var points := corners(node, 1.)
    var slices := {}
    for point in points:
        if point.y < surface + SHOULDERS.x or point.y > surface + SHOULDERS.y: continue
        var slice := floori(point.z / CABIN_SLICE)
        slices[slice] = maxf(float(slices.get(slice, 0.)), absf(point.x))
    var places: Array = SEATS.get(seat_kind(), [Vector2.ZERO])
    var start := floori((places[0] as Vector2).y * size.y / CABIN_SLICE)
    for step in [0, -1, 1, -2, 2]:
        if slices.has(start + step):
            start += step
            break
    if not slices.has(start): return
    # The cabin runs on along the vehicle while its walls continue, over a slice's gap at most,
    # and ends where it narrows to a tail boom, a plane's tail or a propeller.
    var wide := func(slice: int) -> bool: return float(slices.get(slice, 0.)) >= float(slices[start]) * CABIN_NARROWING
    var back := start
    var front := start
    while wide.call(back - 1) or wide.call(back - 2): back -= 1 if wide.call(back - 1) else 2
    while wide.call(front + 1) or wide.call(front + 2): front += 1 if wide.call(front + 1) else 2
    var half := 0.
    for slice in range(back, front + 1): half = maxf(half, float(slices.get(slice, 0.)))
    if half < .1: return
    _cabin = Vector3(half, back * CABIN_SLICE, (front + 1) * CABIN_SLICE)
    if not closed(): return
    # The roof is the top of what rises without a break from the seat inside the cabin.
    var heights: Array[float] = []
    # Walls fill in along sloping edges only: points up a mast would bridge the gap to the rotor.
    for point in corners(node, .5):
        if point.y >= surface and absf(point.x) <= half + .05 and point.z >= _cabin.y and point.z <= _cabin.z:
            heights.append(point.y)
    heights.sort()
    if heights.is_empty(): return
    var roof: float = heights[0]
    for height in heights:
        if height - roof > ROOF_GAP: break
        roof = height
    if roof < surface + CABIN_HEADROOM: return
    _roof = minf(_roof, roof)
    # A sloping nose or bonnet under that roof is too low to sit in: rows stay where it's tall.
    var tops := {}
    for point in points:
        if point.y >= surface and point.y <= roof + .01 and absf(point.x) <= half + .05:
            var slice := floori(point.z / CABIN_SLICE)
            if slice >= back and slice <= front: tops[slice] = maxf(float(tops.get(slice, 0.)), point.y)
    var tall := func(slice: int) -> bool: return float(tops.get(slice, 0.)) >= surface + CABIN_HEADROOM
    # Never past the driver's own row: an odd model keeps its seat where the table puts it.
    while back < start and not tall.call(back): back += 1
    while front > start and not tall.call(front): front -= 1
    _cabin = Vector3(half, back * CABIN_SLICE, (front + 1) * CABIN_SLICE)


## Points on the vehicle's visible meshes, in metres in its space: every corner, and points
## along long edges no steeper than fill (rise over length) so a low-poly wall still shows
## between its corners. Parts that spin (rotors, propellers, wheels: see the place parts
## contract) never bound a cabin.
static func corners(node: Node3D, fill := 1.) -> PackedVector3Array:
    var points := PackedVector3Array()
    var metres := Transform3D(Basis.from_scale(node.scale)) * node.global_transform.affine_inverse()
    for child: Node in node.find_children("*", "MeshInstance3D", true, false):
        var mesh := child as MeshInstance3D
        if not mesh.mesh or not mesh.is_visible_in_tree() or _spins(mesh, node): continue
        var into := metres * mesh.global_transform
        var faces := mesh.mesh.get_faces()
        for i in range(0, faces.size() - 2, 3):
            for edge in 3:
                var from := into * faces[i + edge]
                var to := into * faces[i + (edge + 1) % 3]
                points.append(from)
                var length := from.distance_to(to)
                var steps := floori(length / (CABIN_SLICE * .5)) if absf(to.y - from.y) <= length * fill else 0
                for step in range(1, steps + 1): points.append(from.lerp(to, float(step) / (steps + 1)))
    return points


static func _spins(part: Node, root: Node) -> bool:
    while part and part != root:
        if String(part.name).begins_with("Spin_"): return true
        part = part.get_parent()
    return false


## The window colour in a palette texture: GLASS itself, or the swatch nearest to it within
## GLASS_TINT where a recoloured vehicle tints its windows (the Atrium's army helicopter).
static func glass_of(texture: Texture2D) -> Color:
    var key := texture.get_instance_id()
    if _glass_colours.has(key): return _glass_colours[key]
    var found := GLASS
    var image := texture.get_image()
    # Palettes are small swatch grids; large textures (signs, decals) keep the original colour.
    if image and image.get_width() <= 256 and image.get_height() <= 256:
        if image.is_compressed(): image.decompress()
        var best := GLASS_TINT
        for y in image.get_height():
            for x in image.get_width():
                var colour := image.get_pixel(x, y)
                var gap := Vector3(colour.r - GLASS.r, colour.g - GLASS.g, colour.b - GLASS.b).length()
                if gap < best:
                    best = gap
                    found = Color(colour, 1.)
                    if gap < .001: break
            if best < .001: break
    _glass_colours[key] = found
    return found


## Swap the vehicle's palette materials for ones whose window colour is see-through.
func _glaze(node: Node3D) -> void:
    if not _glass_shader:
        _glass_shader = Shader.new()
        _glass_shader.code = GLASS_SHADER
    for child: Node in node.find_children("*", "MeshInstance3D", true, false):
        var mesh := child as MeshInstance3D
        if not mesh.mesh: continue
        for surface in mesh.mesh.get_surface_count():
            var base := mesh.get_active_material(surface) as BaseMaterial3D
            if not base or not base.albedo_texture: continue
            var glass := ShaderMaterial.new()
            glass.shader = _glass_shader
            glass.set_shader_parameter("albedo_texture", base.albedo_texture)
            glass.set_shader_parameter("tint", base.albedo_color)
            glass.set_shader_parameter("glass", glass_of(base.albedo_texture))
            glass.set_shader_parameter("roughness_value", base.roughness)
            mesh.set_surface_override_material(surface, glass)
            glazed.append([mesh, surface])
    if glazed.is_empty(): glazed.append([null, -1])


func _unglaze() -> void:
    for pair: Array in glazed:
        if is_instance_valid(pair[0]): (pair[0] as MeshInstance3D).set_surface_override_material(pair[1], null)
    glazed.clear()


## A cabin with a roof: the crew must fit under it.
func closed() -> bool:
    return kind in ["car", "helicopter"]


## The top of the vehicle's own meshes above its base, in metres.
static func roof_of(node: Node3D) -> float:
    var top := 0.
    for child: Node in node.find_children("*", "MeshInstance3D", true, false):
        var mesh := child as MeshInstance3D
        if not mesh.is_visible_in_tree(): continue
        var box := node.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
        top = maxf(top, box.end.y)
    return top * node.scale.y


## Pose the driver seated, hands on the bars or wheel, leaning over a saddle.
func _seat(stage, dt: float) -> void:
    var body = stage.player
    var saddle := kind in ["bike", "quad"]
    body.ride_grip = BARS if saddle else WHEEL
    body.ride = 1.
    body.ride_lean = .21 if saddle else -.08 if closed() else 0.
    body.pose(0., "sit", dt, true, 1.)
    _measure(body)
    var node: Node3D = stage.nodes.get(id)
    for i in passengers.size():
        var rider: Node3D = passengers[i]
        if not is_instance_valid(rider) or not is_instance_valid(node): continue
        rider.visible = true
        rider.transform = node.transform * seat_transform(stage, i + 1, rider)
        if kind in ["car", "bike", "quad"]: rider.rotation = Vector3(0., heading, 0.)
        rider.ride = 0.
        rider.ride_lean = -.08 if closed() else 0.
        rider.pose(0., "sit", dt, true, 1.)
        _measure(rider)


## Remember how tall the body is once seated, so the seat can keep its head under the roof.
static func _measure(body: Node3D) -> void:
    if body.has_meta(&"seated_top") or body.get("_sit") == null or body._sit < .99: return
    if body.has_method("_standing_height"): body.set_meta(&"seated_top", body._standing_height())


## Whether this body is riding along as a passenger.
## People never block a vehicle: anyone standing in its lane or footprint steps aside,
## and with no room to step to, the vehicle edges past them at walking pace.
func _make_way(stage, dt: float) -> void:
    var forward := Vector2(sin(heading), cos(heading))
    var side := Vector2(cos(heading), -sin(heading))
    var half := size * .5
    if kind == "plane": half.x = minf(half.x, FUSELAGE + .4)
    var ahead := clampf(absf(speed) * .6, .4, 4.)
    for person: Dictionary in _people(stage):
        var body: Node3D = person.body
        var rel := Vector2(body.position.x, body.position.z) - position
        var along := rel.dot(forward)
        var across := rel.dot(side)
        var reach := .45
        var front := half.y + reach + (ahead if speed >= 0. else 0.)
        var back := half.y + reach + (ahead if speed < 0. else 0.)
        if absf(across) >= half.x + reach or along > front or along < -back: continue
        var spot := Vector2.INF
        var first := 1. if across >= 0. else -1.
        for way in [first, -first]:
            var aside: Vector2 = position + forward * along + side * way * (half.x + reach + .15)
            if _standable(stage, aside):
                spot = aside
                break
        if spot.is_finite():
            var next := Vector2(body.position.x, body.position.z).move_toward(spot, STEP_ASIDE * dt + maxf(0., absf(speed) - STEP_ASIDE) * dt)
            body.position = Vector3(next.x, stage.altitude(next), next.y)
            body.rotation.y = atan2(spot.x - rel.x - position.x, spot.y - rel.y - position.y)
            if person.has("cast"): person.cast.put(person.base, String(person.cast.spots()[person.base].kind), next, body.rotation.y)
        elif (along >= 0.) == (speed >= 0.):
            speed = clampf(speed, -NUDGE, NUDGE)


## Everyone standing in this place who could be in a vehicle's way: visitors and
## the characters you aren't playing.
func _people(stage) -> Array[Dictionary]:
    var found: Array[Dictionary] = []
    for guest: Dictionary in stage.visitors.values():
        var body = guest.get("actor")
        if is_instance_valid(body) and body.visible and not carries(body): found.append({"body": body})
    var cast = stage.get_node_or_null("AddonCast")
    if cast and cast.has_method("spots"):
        for base: String in cast.spots():
            var body = cast.body(base)
            if is_instance_valid(body) and body.visible and not carries(body):
                found.append({"body": body, "cast": cast, "base": base})
    return found


func carries(body: Node3D) -> bool:
    return active and passengers.has(body)


## Followers close by take the free seats, as when the original's crew boards.
func _board(stage, seats: int) -> void:
    passengers.clear()
    var free := mini(seats, (SEATS.get(seat_kind(), [Vector2.ZERO]) as Array).size()) - 1
    if free <= 0: return
    var near: Array = []
    for name: String in stage.visitors:
        var guest: Dictionary = stage.visitors[name]
        var work = guest.get("work")
        var body: Node3D = guest.actor
        if not work or not body.visible or not work.has_method("follows_player") or not work.follows_player(): continue
        var gap := Vector2(body.position.x, body.position.z).distance_to(position)
        if gap <= BOARD_REACH: near.append([gap, body])
    near.sort_custom(func(a, b): return a[0] < b[0])
    for entry: Array in near.slice(0, free): passengers.append(entry[1])


func _unseat(stage) -> void:
    _unglaze()
    var body = stage.player
    body.ride = 0.
    body.ride_lean = 0.
    body.scale = Vector3.ONE
    body.remove_meta(&"seated_top")
    # Passengers step out beside the vehicle.
    for i in passengers.size():
        var rider: Node3D = passengers[i]
        if not is_instance_valid(rider): continue
        rider.remove_meta(&"seated_top")
        rider.ride_lean = 0.
        var side := Vector2(1.6 + .7 * i, 0.).rotated(-heading)
        var spot: Vector2 = stage.free_spot(stage.db.area, position + side)
        rider.transform = Transform3D(Basis(Vector3.UP, heading), Vector3(spot.x, stage.altitude(spot), spot.y))
    passengers.clear()


# Arcade handling: accelerate, brake, reverse and steer harder at speed.
func _drive(stage, dt: float, throttle: float, steer: float) -> void:
    _throttle(dt, throttle, top_speed)
    _pushing = throttle
    _roll(stage, dt, steer)


func _throttle(dt: float, throttle: float, top: float) -> void:
    var accel := maxf(3.5, top * .32)
    var brake := maxf(9., top * .9)
    var reverse := minf(4.5, top * .3)
    if throttle > 0.:
        speed = minf(top, speed + (brake if speed < 0. else accel) * throttle * dt)
    elif throttle < 0.:
        if speed > 0.: speed = maxf(0., speed + brake * throttle * dt)
        else: speed = maxf(-reverse, speed + accel * .6 * throttle * dt)
    else:
        speed = move_toward(speed, 0., (2.5 + absf(speed) * .25) * dt)


func _roll(stage, dt: float, steer: float) -> void:
    var grip := clampf(absf(speed) / 3., 0., 1.)
    var direction := signf(speed)
    # A plane on the ground turns on the spot, so it can always line up on a road again.
    if kind == "plane" and absf(speed) < .3:
        grip = 1.
        direction = 1.
    elif _stuck and _pushing != 0. and absf(speed) < 1.:
        # Up against a wall, a kerb or a post: holding W or S with A or D turns it away.
        grip = maxf(grip, PUSH_STEER)
        direction = signf(_pushing)
    var turn: float = -steer * TURN.get(kind, 1.5) * grip * direction
    var target := heading + turn * dt
    var travel := Vector2(sin(target), cos(target)) * speed * dt
    var probe := clampf(size.x * .5, .12, PROBE_MAX)
    var steps := clampi(ceili(travel.length() / (probe * .5)), 1, 16)
    var start_heading := heading
    _stuck = false
    for step in steps:
        var next_heading := lerp_angle(start_heading, target, float(step + 1) / steps)
        var next := position + travel / steps
        if clear(stage, next, next_heading) or (not clear(stage, position, heading) and _escapes(stage, next, next_heading)):
            position = next
            heading = next_heading
            continue
        _stuck = true
        # Glance off the edge: turn a little along it and carry on, toward the way you steer.
        var slid := _glance(stage, travel.length() / steps * signf(speed), next_heading, steer)
        # Slide along a wall, otherwise stop and still allow turning away.
        for part: Vector2 in [Vector2(travel.x / steps, 0.), Vector2(0., travel.y / steps)]:
            if slid: break
            if part.length() > .0005 and clear(stage, position + part, heading):
                position += part
                speed *= .7
                slid = true
        if not slid:
            speed = 0.
            if _can_turn(stage, next_heading): heading = next_heading
        break


## Whether the vehicle may turn to this heading where it stands. A plane turns on its
## wheels, under the middle of the fuselage: its nose and tail swing over a lamppost or a
## kerb beside a narrow road, so it can always line up on the road again.
func _can_turn(stage, yaw: float) -> bool:
    if clear(stage, position, yaw): return true
    return kind == "plane" and absf(speed) < .3 and _open(stage, position, FUSELAGE)


## One step of `along` metres on a heading turned a little either side of `yaw`, the first
## that is clear. Returns whether it moved.
func _glance(stage, along: float, yaw: float, steer: float) -> bool:
    if absf(along) < .0005: return false
    # Steering right (D) lowers the heading going forward.
    var first := -signf(steer) * signf(along) if steer != 0. else _glance_side
    for lean: float in GLANCE:
        for side: float in [first, -first]:
            var turned := yaw + lean * side
            var spot := position + Vector2(sin(turned), cos(turned)) * along
            if clear(stage, spot, turned):
                position = spot
                heading = turned
                speed *= .96
                _glance_side = side
                return true
    return false


## True when the whole footprint at this pose stands on open, walkable ground.
## Whether a vehicle that already overlaps something, as a plane does after turning on its
## wheels beside a lamppost, may move to this pose: every probe that is clear where it stands
## stays clear. It can back away from the post, never push further into it.
func _escapes(stage, at: Vector2, yaw: float) -> bool:
    var now := _probes(position, heading)
    var then := _probes(at, yaw)
    var radius: float = now.pop_back()
    then.pop_back()
    var moved := false
    for index in now.size():
        if not _open(stage, now[index], radius, Vector2(sin(heading), cos(heading))): continue
        if not _open(stage, then[index], radius, Vector2(sin(yaw), cos(yaw))): return false
        moved = true
    return moved


## The probe centres of the footprint at a pose, followed by the probe radius.
func _probes(at: Vector2, yaw: float) -> Array:
    var forward := Vector2(sin(yaw), cos(yaw))
    var side := Vector2(cos(yaw), -sin(yaw))
    var half := size * .5
    if kind == "plane": half.x = minf(half.x, FUSELAGE)
    var probe := clampf(half.x, .12, PROBE_MAX)
    var wide := maxf(0., half.x - probe)
    var span := maxf(0., half.y - probe)
    var columns := 1 if wide < .05 else ceili(wide * 2. / probe) + 1
    var rows := 1 if span < .05 else ceili(span * 2. / probe) + 1
    var out: Array = []
    for row in rows:
        var along := 0. if rows == 1 else -span + 2. * span * row / (rows - 1)
        for column in columns:
            var across := 0. if columns == 1 else -wide + 2. * wide * column / (columns - 1)
            out.append(at + forward * along + side * across)
    out.append(probe)
    return out


func clear(stage, at: Vector2, yaw: float) -> bool:
    var forward := Vector2(sin(yaw), cos(yaw))
    var side := Vector2(cos(yaw), -sin(yaw))
    var half := size * .5
    # A plane's wings pass over lampposts, signs and railings: only the fuselage needs the road.
    if kind == "plane": half.x = minf(half.x, FUSELAGE)
    var probe := clampf(half.x, .12, PROBE_MAX)
    var wide := maxf(0., half.x - probe)
    var span := maxf(0., half.y - probe)
    var columns := 1 if wide < .05 else ceili(wide * 2. / probe) + 1
    var rows := 1 if span < .05 else ceili(span * 2. / probe) + 1
    for row in rows:
        var along := 0. if rows == 1 else -span + 2. * span * row / (rows - 1)
        for column in columns:
            var across := 0. if columns == 1 else -wide + 2. * wide * column / (columns - 1)
            if not _open(stage, at + forward * along + side * across, probe, forward): return false
    return true


func _open(stage, at: Vector2, radius: float, forward := Vector2.ZERO) -> bool:
    var db = stage.db
    if db.outdoors(db.area) and not stage.bay.can_walk(at): return false
    var place = db.location_areas.get(db.area, {}).get("provider")
    if place and place.has_method("drivable") and not place.drivable(at, radius):
        if not _over_seam(place, at, radius, forward): return false
    if db.native.has_method("can_stand_except"):
        return db.native.can_stand_except(db.area, at, radius, id)
    return db.native.can_stand(db.area, at, radius)


## Whether every dark sample of this probe lies on a short, thin seam. Only a moving
## footprint (with a direction) rolls over seams; parking and exits keep the strict map.
func _over_seam(place, at: Vector2, radius: float, forward: Vector2) -> bool:
    if forward == Vector2.ZERO: return false
    for offset: Vector2 in [Vector2.ZERO, Vector2(radius, 0.), Vector2(-radius, 0.), Vector2(0., radius), Vector2(0., -radius)]:
        if not place.drivable(at + offset, 0.) and not _seam(place, at + offset): return false
    return true


## A bridge joint on the drive map: a dark band at most SEAM_THICK across and SEAM_SPAN
## long, with road where it ends, lying across a lane whose sides are long dark lines
## (the bridge railings). Kerbs, benches and planters in the open don't qualify.
func _seam(place, at: Vector2) -> bool:
    var across_x := _dark_run(place, at, Vector2.RIGHT, SEAM_SPAN)
    var across_z := _dark_run(place, at, Vector2.DOWN, SEAM_SPAN)
    if minf(across_x, across_z) > SEAM_THICK or maxf(across_x, across_z) > SEAM_SPAN: return false
    var thin := Vector2.RIGHT if across_x <= across_z else Vector2.DOWN
    var band := Vector2(thin.y, thin.x)
    # Just off the band, on the lane: the walls either side run on along the lane.
    for off in [-1.25, 1.25]:
        var lane: Vector2 = at + thin * off
        for way in [-1., 1.]:
            var step := .5
            while place.drivable(lane + band * way * step, 0.):
                step += .5
                if step > 8.: return false
            if is_finite(_dark_run(place, lane + band * way * step, thin, 6.)): return false
    return true


## The length of the dark run through this point along an axis, or INF past `limit` either way.
func _dark_run(place, at: Vector2, axis: Vector2, limit: float) -> float:
    var length := .5
    for way in [-1., 1.]:
        var step := .5
        while not place.drivable(at + axis * way * step, 0.):
            step += .5
            if step > limit: return INF
        length += step - .5
    return length


func _exit_spot(stage, at: Vector2, yaw: float) -> Vector2:
    var db = stage.db
    var forward := Vector2(sin(yaw), cos(yaw))
    var side := Vector2(cos(yaw), -sin(yaw))
    var gap: float = stage.RADIUS + EXIT_GAP
    var half := size * .5
    for offset: Vector2 in [side * -(half.x + gap), side * (half.x + gap), forward * -(half.y + gap), forward * (half.y + gap)]:
        var spot := at + offset
        if _standable(stage, spot) and not _covers(at, yaw, spot, stage.RADIUS + .05): return spot
    var near: Vector2 = stage.free_spot(db.area, at + side * -(half.x + gap))
    if _standable(stage, near) and not _covers(at, yaw, near, stage.RADIUS + .05): return near
    return Vector2.INF


func _standable(stage, spot: Vector2) -> bool:
    var db = stage.db
    if db.outdoors(db.area) and not stage.bay.can_walk(spot): return false
    return db.native.can_stand(db.area, spot, stage.RADIUS + .03)


## Whether a walker of this radius at `spot` would touch the footprint parked at this pose.
func _covers(at: Vector2, yaw: float, spot: Vector2, radius: float) -> bool:
    var rel := spot - at
    var local := Vector2(rel.dot(Vector2(cos(yaw), -sin(yaw))), rel.dot(Vector2(sin(yaw), cos(yaw))))
    var half := size * .5
    return absf(local.x) < half.x + radius and absf(local.y) < half.y + radius


# Vertical flight, as in the Gideon Atrium: a tap of Space lifts to LIFT metres and
# each later tap climbs TAP_CLIMB more; holding Space keeps climbing. A tap of Shift
# sets it down, holding Shift sinks. W/S fly forward and back, A/D turn. Touching
# down needs open ground under the whole footprint, or a rooftop pad.
func _hover(stage, dt: float, throttle: float, steer: float, descend: bool) -> void:
    var up := Input.is_key_pressed(KEY_SPACE)
    var tap_up := up and not _up_was
    var tap_down := descend and not _down_was
    _up_was = up
    _down_was = descend
    if autopilot and (up or descend or throttle != 0. or steer != 0.): _take_over()
    if fuel <= 0.: up = false
    floor_height = _pad_height(position)
    if tap_up and fuel > 0.:
        target_height = minf(MAX_ALTITUDE, maxf(altitude + TAP_CLIMB, floor_height + LIFT) if airborne() else floor_height + LIFT)
    if tap_down or (fuel <= 0. and airborne()): target_height = 0.
    if not airborne():
        speed = 0.
        bank = move_toward(bank, 0., dt)
        pitch = move_toward(pitch, 0., dt)
        if fuel > 0. and (up or target_height > floor_height + .05): altitude = floor_height + .06
        return
    if autopilot:
        var home := Vector2(_goal.x, _goal.z)
        var away := home - position
        if away.length() > 1.2:
            target_height = maxf(target_height, minf(CRUISE, MAX_ALTITUDE))
            var toward := atan2(away.x, away.y)
            heading += clampf(angle_difference(heading, toward), -TURN.helicopter * dt, TURN.helicopter * dt)
            var aligned := absf(angle_difference(heading, toward)) < .4 and altitude > minf(target_height, CRUISE) - 2.
            throttle = clampf(away.length() / maxf(top_speed, 1.), 0., 1.) if aligned else 0.
        else:
            throttle = 0.
            speed = 0.
            position = home
            target_height = 0.
        steer = 0.
    var climb := 0.
    if up:
        climb = 1.
        target_height = maxf(target_height, altitude)
    elif descend:
        climb = -1.
        target_height = minf(target_height, altitude)
    else:
        climb = clampf((target_height - altitude) / 1.5, -1., 1.)
    var next := clampf(altitude + climb * CLIMB * dt, 0., MAX_ALTITUDE)
    if floor_height > .05 and next <= floor_height + .05 and next < altitude:
        # A rooftop pad is always clear to land on.
        altitude = floor_height
        target_height = 0.
        speed = 0.
        bank = 0.
        pitch = 0.
        if autopilot: _landed()
        return
    # Over anything but open ground, hold a hover just above it.
    if next < HOVER_FLOOR and next < altitude and not clear(stage, position, heading):
        next = minf(altitude, HOVER_FLOOR)
        if Time.get_ticks_msec() > _warned:
            notice = L10n.text("There’s no open ground to land on here.")
            _warned = Time.get_ticks_msec() + 2500
    altitude = maxf(next, .06) if next < altitude and next <= .05 and not clear(stage, position, heading) else next
    var target := throttle * (top_speed if throttle > 0. else top_speed * .4)
    speed = move_toward(speed, target, (top_speed * .45 if throttle else top_speed * .35) * dt)
    heading -= steer * TURN.helicopter * dt
    bank = move_toward(bank, -steer * .16, dt * .8)
    pitch = move_toward(pitch, -.012 * speed, dt * .5)
    position = _inside(stage, position + Vector2(sin(heading), cos(heading)) * speed * dt)
    if altitude <= .05 and _touch_down(stage, 1.2) and autopilot: _landed()


# Fixed wing, flown by hand. On the ground it taxis like a car; past take-off speed
# Space lifts it off. In the air W/S set the throttle, A/D bank and turn, Space and
# Shift pitch up and down. Climbing costs speed and diving gains it; below stall
# speed it sinks nose down. It lands only where the whole footprint is open ground.
func _fly(stage, dt: float, throttle: float, steer: float, descend: bool) -> void:
    var lift := top_speed * TAKEOFF
    var stall := top_speed * STALL
    var up := Input.is_key_pressed(KEY_SPACE)
    var climb := float(up) - float(descend)
    if autopilot and (climb != 0. or throttle != 0. or steer != 0.): _take_over()
    if not airborne():
        stalled = false
        if _departing:
            _depart(stage, dt)
            return
        if autopilot:
            # Rolled out after an automatic landing: brake to a stop.
            throttle = -1. if speed > .05 else 0.
            steer = 0.
            climb = 0.
            if speed <= .05:
                speed = 0.
                _landed()
        _throttle(dt, throttle, top_speed)
        _pushing = throttle
        bank = move_toward(bank, 0., dt)
        _roll(stage, dt, steer)
        pitch = move_toward(pitch, .12 if speed >= lift * .8 and climb > 0. else 0., dt * .6)
        if speed >= lift and climb > 0. and clear(stage, position, heading) and fuel > 0.:
            altitude = .06
            pitch = .12
        return
    var aim := INF
    if autopilot:
        # Fly out to a point APPROACH metres behind the parking spot at cruise height,
        # then follow the parking spot's heading down a straight glide path onto it.
        var home := Vector2(_goal.x, _goal.z)
        var along := Vector2(sin(_goal.yaw), cos(_goal.yaw))
        var goal := _inside(stage, home - along * APPROACH)
        var want := CRUISE
        if not _final and position.distance_to(goal) < maxf(8., speed * .8): _final = true
        if _final:
            goal = home
            # Touch down a rollout's length short of the spot, so braking stops it there.
            var rollout := .48 * top_speed
            var to_touch := (home - position).dot(along) - rollout
            want = clampf(to_touch / APPROACH * CRUISE, 0., CRUISE)
            if to_touch < 1.5: want = -1.
        var toward := atan2(goal.x - position.x, goal.y - position.y)
        steer = clampf(-angle_difference(heading, toward) * 2.5, -1., 1.)
        var hold := top_speed * (.58 if _final else .78)
        throttle = clampf((hold - speed) * .8, -1., 1.)
        climb = clampf((want - altitude) / 3., -1., 1.)
        aim = PITCH_UP * climb if climb > 0. else PITCH_DOWN * climb
    # Throttle: W speeds up, S slows down, no key holds the speed. A dry tank winds down.
    speed = clampf(speed + throttle * top_speed * .35 * dt - (1. if fuel <= 0. else 0.) * dt, 0., top_speed)
    stalled = speed < stall
    var target_pitch := (PITCH_UP if climb > 0. else -PITCH_DOWN if climb < 0. else 0.)
    if aim != INF: target_pitch = aim
    if stalled: target_pitch = -PITCH_DOWN * .6
    pitch = move_toward(pitch, target_pitch, dt * .9)
    # Climbing bleeds speed and diving gains it, so a long climb ends in a stall.
    speed = clampf(speed - sin(pitch) * SLOPE_PULL * dt, 0., top_speed * 1.15)
    bank = move_toward(bank, steer * BANK_MAX, dt * 1.6)
    var turn := -bank / BANK_MAX * TURN.plane
    # Keep inside the place: bank back toward the middle near the edge.
    var home_box := _limits(stage) - Vector2.ONE * (speed / (TURN.plane * 1.4) + size.length())
    var outward := position.abs() - home_box.max(Vector2.ZERO)
    if not autopilot and (outward.x > 0. or outward.y > 0.):
        var toward := atan2(-position.x, -position.y)
        turn = clampf(angle_difference(heading, toward) * 2., -TURN.plane * 1.4, TURN.plane * 1.4)
        bank = move_toward(bank, clampf(-turn * .45, -BANK_MAX, BANK_MAX), dt * 1.5)
    heading += turn * dt
    var rise := speed * sin(pitch)
    if stalled: rise = minf(rise, 0.) - STALL_SINK * (1. - speed / maxf(stall, .01)) - 1.
    altitude = minf(altitude + rise * dt, MAX_ALTITUDE)
    position = _inside(stage, position + Vector2(sin(heading), cos(heading)) * speed * dt)
    if altitude <= .05:
        if autopilot and Vector2(_goal.x, _goal.z).distance_to(position) < 14. and not clear(stage, position, heading):
            # Flying itself home, it settles onto the spot it took off from.
            position = Vector2(_goal.x, _goal.z)
            heading = _goal.yaw
        if _touch_down(stage, .8):
            speed = minf(speed, stall)
            stalled = false
        else:
            pitch = maxf(pitch, .1)


## H in a plane: take off from here if needed, fly to the place's airstrip and land on it,
## like the automatic return of the Gideon Atrium. Returns a line for the player.
func fly_to_strip(stage) -> String:
    if not active or gliding or kind != "plane": return ""
    var strip := airstrip(stage)
    if strip.is_empty(): return L10n.text("This place has no straight road long enough for an airstrip.")
    _goal = strip
    autopilot = true
    _final = false
    if airborne(): return L10n.text("Flying to the airstrip. Any flight key takes over.")
    if Vector2(strip.x, strip.z).distance_to(position) < 3. and absf(angle_difference(heading, strip.yaw)) < .2:
        autopilot = false
        return L10n.text("You’re on the airstrip.")
    _departing = true
    _depart_yaw = INF
    _depart_tries = 0
    return L10n.text("Taking off for the airstrip. Any flight key takes over.")


## The longest straight run of open road in this place, as a landing spot {x, z, yaw}
## a touchdown's rollout along it, or {} when no run is long enough. Found once per place.
func airstrip(stage) -> Dictionary:
    var db = stage.db
    if _strip.get("area", "") == db.area: return _strip.spot
    var edge := _limits(stage)
    var best := {"length": 0.}
    for axis in 2:
        var across_edge: float = edge.y if axis == 0 else edge.x
        var along_edge: float = edge.x if axis == 0 else edge.y
        var line := -across_edge + 2.
        while line < across_edge - 2.:
            var start := INF
            var t := -along_edge + 2.
            while t <= along_edge - 2.:
                var at := Vector2(t, line) if axis == 0 else Vector2(line, t)
                if _open(stage, at, FUSELAGE + .35):
                    if is_inf(start): start = t
                    if t - start > best.length:
                        best = {"length": t - start, "axis": axis, "line": line, "start": start}
                else:
                    start = INF
                t += 1.
            line += 2.
    var spot := {}
    if best.length >= 40.:
        var along := Vector2(1., 0.) if best.axis == 0 else Vector2(0., 1.)
        var origin := Vector2(best.start, best.line) if best.axis == 0 else Vector2(best.line, best.start)
        # Land toward the far end: touch down near the start, roll out, stop with room to spare.
        var at := origin + along * minf(best.length * .5, .48 * maxf(top_speed, 1.) + 12.)
        spot = {"x": at.x, "z": at.y, "yaw": atan2(along.x, along.y)}
    _strip = {"area": db.area, "spot": spot}
    return spot


# On the ground with the autopilot: turn on the spot to the longest clear straight
# ahead, roll down it at full throttle and lift off at take-off speed.
func _depart(stage, dt: float) -> void:
    bank = move_toward(bank, 0., dt)
    if is_inf(_depart_yaw) and absf(speed) < .3:
        _depart_tries += 1
        _depart_backed = 0.
        _depart_yaw = _best_run(stage)
        if is_nan(_depart_yaw) or _depart_tries > 4:
            _departing = false
            autopilot = false
            speed = 0.
            notice = L10n.text("No straight road long enough to take off here. Taxi to a longer one.")
            return
    var off := angle_difference(heading, _depart_yaw)
    if absf(off) > .02 and absf(speed) < .3:
        speed = 0.
        var step := clampf(off, -TURN.plane * dt, TURN.plane * dt)
        if _can_turn(stage, heading + step):
            heading += step
            return
        # Nose up against a lamppost or a kerb: back off a little and keep turning.
        var reverse := minf(.3, 2. * dt + .05)
        var back := position - Vector2(sin(heading), cos(heading)) * reverse
        if _depart_backed < 6. and clear(stage, back, heading):
            position = back
            _depart_backed += reverse
        else: _depart_yaw = INF
        return
    _throttle(dt, 1., top_speed)
    _pushing = 1.
    _roll(stage, dt, 0.)
    if speed <= 0.:
        _depart_yaw = INF
        return
    if speed >= top_speed * TAKEOFF and clear(stage, position, heading):
        altitude = .06
        pitch = .12
        _departing = false
        _depart_yaw = INF


## The heading with a clear straight run long enough to take off, closest to the nose; NAN if none.
func _best_run(stage) -> float:
    var best := NAN
    var best_off := INF
    for step in 32:
        var yaw := heading + TAU * step / 32.
        var run := 0.
        var forward := Vector2(sin(yaw), cos(yaw))
        # From where it stands: once turned, the whole run ahead is open.
        while run < TAKEOFF_RUN and clear(stage, position + forward * run, yaw): run += 1.
        if run >= TAKEOFF_RUN and absf(angle_difference(heading, yaw)) < best_off:
            best_off = absf(angle_difference(heading, yaw))
            best = wrapf(yaw, -PI, PI)
    return best


func _take_over() -> void:
    autopilot = false
    _departing = false
    target_height = altitude
    notice = L10n.text("You have the controls.")


func _landed() -> void:
    autopilot = false
    _departing = false
    target_height = 0.
    notice = L10n.text("Landed. E to get out.")


## The height of a rooftop pad under this point, or 0 over the ground.
func _pad_height(at: Vector2) -> float:
    for pad: Dictionary in pads:
        # Only from above: a pad is the top of a building.
        if at.distance_to(pad.at) <= float(pad.get("radius", 4.)) and altitude >= float(pad.height) - .3:
            return float(pad.height)
    return 0.


func _near_pump(at: Vector2) -> bool:
    for point in fuel_points:
        if at.distance_to(point) <= REFUEL_REACH: return true
    return false


func _burn(metres: float) -> void:
    if metres <= 0. or fuel <= 0.: return
    fuel = maxf(0., fuel - metres * FUEL_PER_METRE)
    if fuel <= 0. and not _dry_warned:
        _dry_warned = true
        notice = L10n.text("Out of fuel. Park at a bay or pump to refuel.")
    elif fuel > 0.:
        _dry_warned = false


func _save_fuel(db) -> void:
    var tanks: Dictionary = db.settings.get("vehicle_fuel", {})
    if is_equal_approx(float(tanks.get(id, 100.)), fuel): return
    if fuel >= 100.: tanks.erase(id)
    else: tanks[id] = snappedf(fuel, .1)
    db.settings.vehicle_fuel = tanks
    db.persist("settings", db.settings)


# Step off a rooftop pad by parachute. The helicopter flies itself back to where it
# was parked, so nothing is saved on the roof.
func _jump(stage) -> String:
    _save_fuel(stage.db)
    _restore(stage)
    var forward := Vector2(sin(heading), cos(heading))
    var pad := floor_height
    _glide = {"elapsed": 0., "from": position, "exit": position + forward * (size.y * .5 + 3.5),
        "top": pad, "open": 0., "speed": 3.7}
    id = ""
    kind = "parachute"
    speed = 0.
    bank = 0.
    altitude = pad
    floor_height = 0.
    gliding = true
    _unseat(stage)
    stage.player.visible = true
    _canopy = canopy()
    _canopy.scale = Vector3.ONE * .05
    stage.add_child(_canopy)
    _place_glider(stage)
    return L10n.text("Jump! A/D steer the parachute, W glides faster.")


func _glide_step(stage, dt: float, move: Vector2) -> void:
    var g := _glide
    g.elapsed += dt
    var t := minf(1., g.elapsed / GLIDE_LAUNCH)
    if t < 1.:
        position = (g.from as Vector2).lerp(g.exit, t)
        altitude = g.top + 4.8 * t * (1. - t)
    else:
        var forward := clampf(-move.y, 0., 1.)
        g.open = smoothstep(.08, .61, g.elapsed - GLIDE_LAUNCH)
        bank = move_toward(bank, -move.x * .28, dt * 1.4)
        heading -= move.x * dt * 1.62
        var glide: float = lerpf(g.speed, 3.5 + forward * 2.8, 1. - exp(-3. * dt))
        g.speed = glide
        var next := position + Vector2(sin(heading), cos(heading)) * glide * dt
        # Low down, buildings stop the glide; higher up it sails over them.
        if altitude > 3. or stage.db.native.can_stand(stage.db.area, next, stage.RADIUS):
            position = _inside(stage, next)
        var opened: float = g.open
        altitude = maxf(0., altitude - dt * lerpf(5.8, 2.45 + forward * .47, opened))
    _place_glider(stage)
    stage.db.heading = heading
    if altitude > 0.: return
    var at := position
    if not stage.db.native.can_stand(stage.db.area, at, stage.RADIUS): at = stage.free_spot(stage.db.area, at)
    notice = "Landed."
    _finish(stage, at)


func _place_glider(stage) -> void:
    stage.player.position = Vector3(position.x, altitude, position.y)
    stage.player.rotation.y = heading
    if is_instance_valid(_canopy):
        var open: float = _glide.get("open", 0.)
        _canopy.position = stage.player.position
        _canopy.rotation = Vector3(0., heading, bank)
        _canopy.scale = Vector3.ONE * maxf(.05, open)


## A ram-air canopy of sewn cells with lines down to the shoulders, as in the original.
static func canopy() -> Node3D:
    var rig := Node3D.new()
    rig.name = "Parachute"
    var colours := {"orange": Color("fa612c"), "navy": Color("163953"), "cream": Color("fff2cf")}
    var materials := {}
    for key: String in colours:
        var paint := StandardMaterial3D.new()
        paint.albedo_color = colours[key]
        paint.roughness = .8
        materials[key] = paint
    for i in range(-6, 7):
        var x := i * .383
        var end := absi(i)
        var cell := MeshInstance3D.new()
        var shape := BoxMesh.new()
        var chord := 1.95 - end * .079
        shape.size = Vector3(.49, .358, chord)
        cell.mesh = shape
        cell.material_override = materials["navy" if end == 6 or end < 2 else "cream" if end == 5 else "orange"]
        cell.position = Vector3(x, 3.48 - x * x * .143, 0.)
        cell.rotation.z = atan(-x * .286)
        rig.add_child(cell)
        if end % 2 == 0 and end > 0:
            var line := MeshInstance3D.new()
            var cord := CylinderMesh.new()
            cord.top_radius = .008
            cord.bottom_radius = .008
            var top := Vector3(x, 3.48 - x * x * .143 - .18, 0.)
            var shoulder := Vector3(signf(x) * .2, 1.45, 0.)
            cord.height = top.distance_to(shoulder)
            line.mesh = cord
            line.material_override = materials.navy
            line.position = (top + shoulder) * .5
            line.rotation.z = atan2(-(top - shoulder).x, (top - shoulder).y)
            rig.add_child(line)
    return rig


## Land here if the ground is open, otherwise climb back to `retry` metres.
func _touch_down(stage, retry: float) -> bool:
    if clear(stage, position, heading):
        altitude = 0.
        bank = 0.
        pitch = 0.
        if kind == "helicopter": speed = 0.
        return true
    altitude = retry
    if Time.get_ticks_msec() > _warned:
        notice = L10n.text("There’s no open ground to land on here.")
        _warned = Time.get_ticks_msec() + 2500
    return false


func _limits(stage) -> Vector2:
    var db = stage.db
    return Vector2(44., 44.) if db.outdoors(db.area) else db.dimensions(db.area)


func _inside(stage, at: Vector2) -> Vector2:
    var edge := _limits(stage) - Vector2.ONE * (size.length() * .5)
    return at.clamp(-edge.max(Vector2.ZERO), edge.max(Vector2.ZERO))
