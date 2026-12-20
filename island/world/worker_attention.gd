extends RefCounted
## Project the space each routine needs in the parts of the island still visible.
## Window frames and camera projections are both in viewport coordinates.
const Umbrella := preload("res://people/attention_umbrella.gd")
const Balloons := preload("res://people/attention_balloons.gd")
const Knock := preload("res://people/attention_knock.gd")
const Art := preload("res://people/attention_art.gd")
const SAMPLES := [.1, .3, .5, .7, .9]
const FOREGROUND_X := [.50, .35, .65, .20, .80, .10, .90]
const FOREGROUND_Y := [.965, .92, .84, .75, .64, .52, .36]
const SKY_DEPTHS := [12., 16., 20., 25., 31., 38., 46., 55., 66.]
enum Routine { NONE, KNOCK, UMBRELLA, BALLOONS, WAVE }
var camera: Camera3D
var viewport: Rect2
var windows: Array[Rect2]
var visible := true
var reduced_motion := false
var outdoors := true
var raining := false
var _exposed: Array[Rect2] = []
var _sampled := false

func _init(view: Camera3D, bounds: Rect2, frames: Array[Rect2]) -> void:
    camera = view
    viewport = bounds
    windows = frames

func allows(routine: Routine) -> bool:
    match routine:
        Routine.KNOCK: return not reduced_motion
        Routine.UMBRELLA: return raining
        Routine.BALLOONS: return outdoors and not reduced_motion
        Routine.WAVE: return true
        _: return false

func fits(world, actor, at: Vector2, routine: Routine, hand: int, margin := .0) -> bool:
    if not at.is_finite(): return false
    var height: float = actor.pick_height()
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var half_width := .60 if actor.kind == "axolotl" else .55
    var width := 2. * half_width
    var bottom := feet if routine == Routine.KNOCK else feet + Vector3.UP * height * .44
    var top := feet + Vector3.UP * (height + .12)
    if camera.is_position_behind(top) or camera.is_position_behind(bottom): return false
    # Include room beside the model for a raised paw.
    var side := camera.global_basis.x * half_width
    var body := Rect2(camera.unproject_position(top - side), Vector2.ZERO)
    body = body.expand(camera.unproject_position(top + side))
    body = body.expand(camera.unproject_position(bottom - side))
    body = body.expand(camera.unproject_position(bottom + side))
    if not _uncovered(body.grow(margin)): return false
    var sweep: Rect2
    match routine:
        Routine.KNOCK:
            var shoes := AABB(Vector3(-half_width, -.025, -.36), Vector3(width, .20, .77))
            var footing := Art.projected(camera, shoes, Transform3D(Art.face_camera(camera, feet), feet))
            if not footing.has_area() or not _uncovered(footing.grow(margin)): return false
            sweep = Knock.sweep_bounds(camera, feet, height, hand)
        Routine.UMBRELLA: sweep = Umbrella.sweep_bounds(camera, feet, height, hand, reduced_motion)
        _: return true
    return sweep.has_area() and _uncovered(sweep.grow(margin))

func _uncovered(frame: Rect2) -> bool:
    if not viewport.encloses(frame): return false
    for window: Rect2 in windows:
        if window.intersects(frame): return false
    return true

func clear_sight(world, actor, at: Vector2, routine: Routine, hand: int) -> bool:
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var height: float = actor.pick_height()
    var head := feet + Vector3.UP * height * .86
    if not _clear_ray(world, head): return false
    match routine:
        Routine.KNOCK: return _clear_ray(world, Knock.estimated_impact(camera, feet, height, hand))
        Routine.UMBRELLA: return _clear_ray(world, Umbrella.estimated_grip(camera, feet, height, hand) * Umbrella.TIP)
        _: return true

func available_hand(world, actor, at: Vector2, routine: Routine, preferred: int, margin: float) -> int:
    for hand: int in [preferred, 1 - preferred]:
        if fits(world, actor, at, routine, hand, margin) and clear_sight(world, actor, at, routine, hand):
            return hand
    return -1

func _clear_ray(world, target: Vector3) -> bool:
    var screen := camera.unproject_position(target)
    var id: String = world.pick(screen, "solid", [], camera)
    if id.is_empty(): return true
    var box: Dictionary = world.boxes[id]
    var eye := camera.project_ray_origin(screen)
    if box.has("passage"): return is_inf(box.passage.distance(eye, target))
    return box.box.intersects_segment(box.inv * eye, box.inv * target) == null

static func _cut(area: Rect2, window: Rect2, exposed: Array[Rect2]) -> void:
    var cut := area.intersection(window)
    if not cut.has_area():
        exposed.append(area)
        return
    for piece: Rect2 in [
        Rect2(area.position, Vector2(area.size.x, cut.position.y - area.position.y)),
        Rect2(Vector2(area.position.x, cut.end.y), Vector2(area.size.x, area.end.y - cut.end.y)),
        Rect2(Vector2(area.position.x, cut.position.y), Vector2(cut.position.x - area.position.x, cut.size.y)),
        Rect2(Vector2(cut.end.x, cut.position.y), Vector2(area.end.x - cut.end.x, cut.size.y)),
    ]:
        if piece.has_area(): exposed.append(piece)

func _exposed_areas() -> Array[Rect2]:
    if not _sampled:
        _sampled = true
        _exposed = [viewport]
        for window: Rect2 in windows:
            var remainder: Array[Rect2] = []
            for area: Rect2 in _exposed: _cut(area, window, remainder)
            _exposed = remainder
    return _exposed

func spots(world, actor, start: Vector2, routine: Routine) -> Array[Vector2]:
    var foreground := routine == Routine.KNOCK
    var candidates: Array[Vector2] = [start]
    if routine == Routine.UMBRELLA:
        var side := Vector2(camera.global_basis.x.x, camera.global_basis.x.z).normalized()
        for distance: float in [.38, .68, 1.02, 1.48, 2.08]:
            for direction in 8:
                candidates.append(start + side.rotated(direction * TAU / 8.) * distance)
    var height: float = world.altitude(start) if foreground else world.altitude(start) + actor.pick_height() * .80
    var plane := Plane(Vector3.UP, height)
    for area: Rect2 in _exposed_areas():
        for y: float in (FOREGROUND_Y if foreground else SAMPLES):
            for x: float in (FOREGROUND_X if foreground else SAMPLES):
                var screen := area.position + area.size * Vector2(x, y)
                var hit: Variant = plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
                if hit != null: candidates.append(Vector2(hit.x, hit.z))
    if not foreground:
        candidates.sort_custom(func(a: Vector2, b: Vector2): return a.distance_squared_to(start) < b.distance_squared_to(start))
        return candidates
    var scores: Dictionary[Vector2, float] = {}
    var origin := camera.unproject_position(Vector3(start.x, world.altitude(start), start.y))
    for at: Vector2 in candidates:
        var feet := Vector3(at.x, world.altitude(at), at.y)
        var screen := camera.unproject_position(feet)
        var travel := start.distance_to(at)
        var foreground_y := (screen.y - viewport.position.y) / viewport.size.y
        if foreground_y >= .59 and foreground_y <= .94 and travel <= 16. and not camera.is_position_behind(feet):
            scores[at] = screen.y - viewport.size.y * .004 * travel - .08 * absf(screen.x - origin.x)
    candidates.assign(scores.keys())
    candidates.sort_custom(func(a: Vector2, b: Vector2): return scores[a] > scores[b])
    return candidates

func balloon_fits(feet: Vector3, margin := .0) -> bool:
    if not feet.is_finite(): return false
    var frame := Balloons.sweep_bounds(camera, feet)
    return frame.has_area() and _uncovered(frame.grow(margin))

func balloon_sight(world, feet: Vector3) -> bool:
    return feet.y > world.altitude(Vector2(feet.x, feet.z)) + .72 \
        and _clear_ray(world, feet) and _clear_ray(world, feet + Vector3.UP * 2.33)

func balloon_spot(world, actor) -> Vector3:
    var sky := Rect2(viewport.position, viewport.size * Vector2(1., .32))
    var reserved: Array[Rect2] = []
    for guest: Dictionary in world.visitors.values():
        var work = guest.get("work")
        if work and guest.actor != actor and work.attention_air.is_finite():
            reserved.append(Balloons.sweep_bounds(camera, work.attention_air).grow(8.))
    for depth: float in SKY_DEPTHS:
        for hole: Rect2 in _exposed_areas():
            var area := hole.intersection(sky)
            if not area.has_area(): continue
            # The dock can split one usable sky lane into several smaller rectangles.
            for y: float in [.54, .79, .29, .93, .10]:
                for x: float in FOREGROUND_X:
                    var screen := area.position + area.size * Vector2(x, y)
                    var feet := camera.project_position(screen, depth) - Vector3.UP * Balloons.HEIGHT * .47
                    if not balloon_fits(feet, 6.) or not balloon_sight(world, feet): continue
                    var frame := Balloons.sweep_bounds(camera, feet)
                    if not reserved.any(func(other: Rect2): return other.intersects(frame)):
                        return feet
    return Vector3.INF
