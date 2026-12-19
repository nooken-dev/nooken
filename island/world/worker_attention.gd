extends RefCounted
## Project the space a standing visitor and their sign need. Window frames and
## camera projections are both in viewport coordinates.
const Sign := preload("res://people/attention_sign.gd")
const SAMPLES := [.1, .3, .5, .7, .9]
var camera: Camera3D
var viewport: Rect2
var windows: Array[Rect2]
var _exposed: Array[Rect2] = []
var _sampled := false

func _init(view: Camera3D, bounds: Rect2, frames: Array[Rect2]) -> void:
    camera = view
    viewport = bounds
    windows = frames

func fits(world, actor, at: Vector2, margin := 0., placard := false) -> bool:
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
    if not placard: return true
    var board := Sign.layout(camera, feet, height)
    return not camera.is_position_behind(board.origin) \
        and _uncovered(Sign.screen_rect(camera, board, Sign.LIFT).grow(margin))

func _uncovered(frame: Rect2) -> bool:
    if not viewport.encloses(frame): return false
    for window: Rect2 in windows:
        if window.intersects(frame): return false
    return true

func clear_sight(world, actor, at: Vector2, placard := false) -> bool:
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var height: float = actor.pick_height()
    var head := feet + Vector3.UP * height * .86
    return _clear_ray(world, head) and (not placard or _clear_ray(world, Sign.layout(camera, feet, height).origin))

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

func spots(world, actor, start: Vector2, placard := false) -> Array[Vector2]:
    if not _sampled:
        _sampled = true
        _exposed = [viewport]
        for window: Rect2 in windows:
            var remainder: Array[Rect2] = []
            for area: Rect2 in _exposed: _cut(area, window, remainder)
            _exposed = remainder
    var candidates: Array[Vector2] = []
    var height: float = world.altitude(start) + actor.pick_height() * (.94 if placard else .72)
    var plane := Plane(Vector3.UP, height)
    for area: Rect2 in _exposed:
        for y: float in SAMPLES:
            for x: float in SAMPLES:
                var screen := area.position + area.size * Vector2(x,y)
                var hit = plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
                if hit == null: continue
                var at := Vector2(hit.x, hit.z)
                if fits(world, actor, at, 10., placard): candidates.append(at)
    candidates.sort_custom(func(a: Vector2, b: Vector2): return a.distance_squared_to(start) < b.distance_squared_to(start))
    return candidates
