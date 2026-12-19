extends RefCounted
## Project the space a standing visitor needs for a lantern or a knock.
## Window frames and camera projections are both in viewport coordinates.
const Lantern := preload("res://people/attention_lantern.gd")
const Knock := preload("res://people/attention_knock.gd")
const SAMPLES := [.1, .3, .5, .7, .9]
const LANTERN_SAMPLES := [.08, .22, .36, .5, .64, .78, .92]
var camera: Camera3D
var viewport: Rect2
var windows: Array[Rect2]
var knock_enabled := true
var _exposed: Array[Rect2] = []
var _sampled := false

func _init(view: Camera3D, bounds: Rect2, frames: Array[Rect2]) -> void:
    camera = view
    viewport = bounds
    windows = frames

func fits(world, actor, at: Vector2, margin := 0., lantern := false, hand := -1) -> bool:
    var height: float = actor.pick_height()
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var chest := feet + Vector3.UP * height * .44
    var top := feet + Vector3.UP * (height + .12)
    if camera.is_position_behind(top) or camera.is_position_behind(chest): return false
    # Include room beside the model for a raised paw.
    var side := camera.global_basis.x * (.60 if actor.kind == "axolotl" else .55)
    var body := Rect2(camera.unproject_position(top - side), Vector2.ZERO)
    body = body.expand(camera.unproject_position(top + side))
    body = body.expand(camera.unproject_position(chest - side))
    body = body.expand(camera.unproject_position(chest + side))
    if not _uncovered(body.grow(margin)): return false
    if not lantern: return true
    if hand >= 0: return _lantern_uncovered(feet, height, hand, margin)
    return _lantern_uncovered(feet, height, 0, margin) or _lantern_uncovered(feet, height, 1, margin)

func _lantern_uncovered(feet: Vector3, height: float, hand: int, margin: float) -> bool:
    var sweep := Lantern.sweep_bounds(camera, feet, height, hand)
    return sweep.has_area() and _uncovered(sweep.grow(margin))

func _uncovered(frame: Rect2) -> bool:
    if not viewport.encloses(frame): return false
    for window: Rect2 in windows:
        if window.intersects(frame): return false
    return true

func clear_sight(world, actor, at: Vector2, lantern := false, hand := 0) -> bool:
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var height: float = actor.pick_height()
    var head := feet + Vector3.UP * height * .86
    if not _clear_ray(world, head): return false
    if not lantern: return true
    var light := Lantern.estimated_grip(camera, feet, height, hand) * (Lantern.turn(0., true, hand) * Lantern.LIGHT_AT)
    return _clear_ray(world, light) or _clear_ray(world, light + Vector3.UP * .15)

func available_hand(world, actor, at: Vector2, preferred: int, margin: float) -> int:
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var height: float = actor.pick_height()
    for hand: int in [preferred, 1 - preferred]:
        if _lantern_uncovered(feet, height, hand, margin) and clear_sight(world, actor, at, true, hand):
            return hand
    return -1

func knock_fits(world, actor, at: Vector2, hand: int, margin := 0.) -> bool:
    if not at.is_finite() or not fits(world, actor, at, margin): return false
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var shape := Knock.sweep_bounds(camera, feet, actor.pick_height(), hand)
    return shape.has_area() and _uncovered(shape.grow(margin))

func knock_sight(world, actor, at: Vector2, hand: int) -> bool:
    var feet := Vector3(at.x, world.altitude(at), at.y)
    return clear_sight(world, actor, at) and _clear_ray(world, Knock.estimated_impact(camera, feet, actor.pick_height(), hand))

func knock_hand(world, actor, at: Vector2, preferred: int) -> int:
    for hand: int in [preferred, 1 - preferred]:
        if knock_fits(world, actor, at, hand, 9.) and knock_sight(world, actor, at, hand):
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

func knock_spots(world, actor, start: Vector2) -> Array[Vector2]:
    var candidates: Array[Vector2] = []
    var scores: Dictionary[Vector2, float] = {}
    var anchor: float = actor.pick_height() * .74
    var plane := Plane(Vector3.UP, world.altitude(start) + anchor)
    var start_depth := -camera.to_local(Vector3(start.x, plane.d, start.y)).z
    if start_depth <= 8.8 and (knock_fits(world, actor, start, 0, 9.) or knock_fits(world, actor, start, 1, 9.)):
        scores[start] = start_depth
        candidates.append(start)
    for area: Rect2 in _exposed_areas():
        # Start with the strips nearest the bottom of the view. Project a
        # face-height point so a large head can still fit at the new depth.
        for y: float in [.95, .86, .75, .63, .51, .39, .27]:
            for x: float in [.50, .35, .65, .20, .80, .10, .90]:
                var screen := area.position + area.size * Vector2(x, y)
                var hit: Variant = plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
                if hit == null: continue
                var at := Vector2(hit.x, hit.z)
                var travel := start.distance_to(at)
                var depth := -camera.to_local(Vector3(at.x, world.altitude(at) + anchor, at.y)).z
                if travel > 11. or depth > maxf(6.5, start_depth + .36): continue
                if not knock_fits(world, actor, at, 0, 9.) and not knock_fits(world, actor, at, 1, 9.): continue
                scores[at] = depth + .17 * travel
                candidates.append(at)
    candidates.sort_custom(func(a: Vector2, b: Vector2): return scores[a] < scores[b])
    return candidates

func spots(world, actor, start: Vector2, lantern := false) -> Array[Vector2]:
    _exposed_areas()
    var candidates: Array[Vector2] = []
    if lantern:
        # The lantern stands to one side of the visitor. Try short steps
        # around the current spot before sampling the larger open areas.
        var side := Vector2(camera.global_basis.x.x, camera.global_basis.x.z).normalized()
        for distance: float in [.38, .68, 1.02, 1.48, 2.08]:
            for direction in 8:
                var nearby := start + side.rotated(direction * TAU / 8.) * distance
                if fits(world, actor, nearby, 10., true): candidates.append(nearby)
    var height: float = world.altitude(start) + actor.pick_height() * (.94 if lantern else .72)
    var plane := Plane(Vector3.UP, height)
    var samples := LANTERN_SAMPLES if lantern else SAMPLES
    for area: Rect2 in _exposed:
        for y: float in samples:
            for x: float in samples:
                var screen := area.position + area.size * Vector2(x,y)
                var hit = plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
                if hit == null: continue
                var at := Vector2(hit.x, hit.z)
                if fits(world, actor, at, 10., lantern): candidates.append(at)
    candidates.sort_custom(func(a: Vector2, b: Vector2): return a.distance_squared_to(start) < b.distance_squared_to(start))
    return candidates
