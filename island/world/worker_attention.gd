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
const SKY_DEPTHS := [8.4, 9.5, 10.6, 12.0, 14.0, 16.5, 19.0]
enum Routine { NONE, KNOCK, UMBRELLA, BALLOONS, WAVE, FLAGS, BELL, BUBBLES, LOOKOUT, GLIDER }
const ACTS := {
    Routine.FLAGS: preload("res://people/attention_flags.gd"),
    Routine.BELL: preload("res://people/attention_bell.gd"),
    Routine.BUBBLES: preload("res://people/attention_bubbles.gd"),
    Routine.LOOKOUT: preload("res://people/attention_lookout.gd"),
    Routine.GLIDER: preload("res://people/attention_glider.gd"),
}
const GROUND := [Routine.KNOCK, Routine.FLAGS, Routine.BELL, Routine.BUBBLES, Routine.LOOKOUT, Routine.GLIDER]
var camera: Camera3D
var viewport: Rect2
var windows: Array[Rect2]
var visible := true
var reduced_motion := false
var outdoors := true
var raining := false
var _exposed: Array[Rect2] = []
var _sampled := false
var _foliage: Array[AABB] = []
var _checked_foliage := false

func _init(view: Camera3D, bounds: Rect2, frames: Array[Rect2]) -> void:
    camera = view
    viewport = bounds
    windows = frames

func allows(routine: Routine) -> bool:
    match routine:
        Routine.UMBRELLA: return raining
        Routine.BALLOONS: return outdoors and not reduced_motion
        Routine.WAVE: return true
        _: return routine in GROUND and not reduced_motion

static func act_bounds(view: Camera3D, feet: Vector3, routine: Routine, hand: int) -> Rect2:
    var bounds: AABB = ACTS[routine].BOUNDS
    if hand == 0: bounds.position.x = -bounds.end.x
    var stance := Art.face_camera(view, feet)
    var frame := Art.projected(view, bounds, Transform3D(stance, feet))
    if routine == Routine.GLIDER and frame.has_area():
        # The nearest part of the loop is much narrower than the entire arc.
        # Reserve the wingspan at each turn, at its own depth.
        for key: Vector3 in ACTS[routine].SIGHT:
            var center := feet + stance * Vector3(key.x * Knock.side(hand), key.y, key.z)
            if view.is_position_behind(center): return Rect2()
            var screen := view.unproject_position(center)
            var radius := screen.distance_to(view.unproject_position(center + view.global_basis.x * .49))
            frame = frame.merge(Rect2(screen, Vector2.ZERO).grow(radius))
    return frame

func fits(world, actor, at: Vector2, routine: Routine, hand: int, margin := .0) -> bool:
    if not at.is_finite(): return false
    var height: float = actor.pick_height()
    var feet := Vector3(at.x, world.altitude(at), at.y)
    var half_width := .60 if actor.kind == "axolotl" else .55
    var width := 2. * half_width
    var bottom := feet if routine in GROUND else feet + Vector3.UP * height * .44
    var top := feet + Vector3.UP * (height + .12)
    if camera.is_position_behind(top) or camera.is_position_behind(bottom): return false
    if routine in GROUND and camera.unproject_position(feet).y < viewport.position.y + .56 * viewport.size.y:
        return false
    if routine in ACTS:
        var frame := act_bounds(camera, feet, routine, hand)
        return frame.has_area() and _uncovered(frame.grow(margin))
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
    var cheek := camera.global_basis.x * .29
    if not _clear_ray(world, head - cheek) or not _clear_ray(world, head + cheek): return false
    if routine in ACTS:
        var stance := Art.face_camera(camera, feet)
        for key: Vector3 in ACTS[routine].SIGHT:
            var point := feet + stance * Vector3(key.x * Knock.side(hand), key.y, key.z)
            if not _clear_ray(world, point): return false
        if routine == Routine.BELL:
            var axle := feet + stance * Vector3(.92 * Knock.side(hand), .0, .21)
            var at_cart := Vector2(axle.x, axle.z)
            if absf(world.altitude(at_cart) - feet.y) > .09 or not world.db.native.can_stand(world.db.area, at_cart, .43):
                return false
        if routine == Routine.LOOKOUT and not world.db.native.can_stand(world.db.area, at, .52):
            return false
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
    var eye := camera.project_ray_origin(screen)
    if world.player.visible and world.player.pick_bounds().grow(.065).intersects_segment(eye, target) != null:
        return false
    # Leaves and fruit extend beyond the smaller selection box. Share the
    # visible crowns between all candidate sightlines in this frame.
    if not _checked_foliage:
        _checked_foliage = true
        for key in world.blocks:
            if world.blocks[key].kind not in ["pear_tree", "fir", "cherry_tree", "palm"]: continue
            var tree := world.nodes[key] as MeshInstance3D
            if tree and tree.visible and world.hidden.get(key, .0) <= .48:
                _foliage.append(tree.global_transform * tree.get_aabb())
    for bounds: AABB in _foliage:
        if bounds.intersects_segment(eye, target) != null: return false
    var id: String = world.pick(screen, "solid", [], camera)
    if id.is_empty(): return true
    var box: Dictionary = world.boxes[id]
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
    var foreground := routine in GROUND or routine == Routine.UMBRELLA
    var candidates: Array[Vector2] = [start]
    var centering: Dictionary[Vector2, float] = {}
    var height: float = world.altitude(start) if foreground else world.altitude(start) + actor.pick_height() * .80
    var plane := Plane(Vector3.UP, height)
    for area: Rect2 in _exposed_areas():
        if routine in GROUND and area.end.y < viewport.position.y + viewport.size.y * .56: continue
        for y: float in (FOREGROUND_Y if foreground else SAMPLES):
            for x: float in (FOREGROUND_X if foreground else SAMPLES):
                var screen := area.position + area.size * Vector2(x, y)
                var hit: Variant = plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
                if hit == null: continue
                var at := Vector2(hit.x, hit.z)
                candidates.append(at)
                if routine in ACTS: centering[at] = absf(screen.x - area.get_center().x)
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
        if camera.is_position_behind(feet) or foreground_y > .94: continue
        var cost := viewport.size.y * .003 * travel + .048 * absf(screen.x - origin.x)
        if routine == Routine.UMBRELLA:
            # Start close, leaving a little ground in front for the frightened run.
            scores[at] = -absf(foreground_y - .69) * viewport.size.y - cost
        elif routine in ACTS and foreground_y >= .56:
            scores[at] = -absf(foreground_y - .81) * viewport.size.y - cost - .28 * centering.get(at, .0)
        elif foreground_y >= .59:
            scores[at] = screen.y - cost
    candidates.assign(scores.keys())
    candidates.sort_custom(func(a: Vector2, b: Vector2): return scores[a] > scores[b])
    return candidates

func _head_height(actor) -> float:
    return actor.head_center().y - actor.global_position.y - actor.attention_offset.y

func balloon_fits(actor, feet: Vector3, margin := .0) -> bool:
    if not feet.is_finite(): return false
    var frame := Balloons.signal_bounds(camera, feet, _head_height(actor))
    return frame.has_area() and _uncovered(frame.grow(margin))

func balloon_sight(world, actor, feet: Vector3) -> bool:
    var head_height := _head_height(actor)
    return _clear_ray(world, feet + Vector3.UP * head_height) \
        and _clear_ray(world, Balloons.lantern_center(camera, feet, head_height))

func _clear_launch_column(world, ground: Vector3, feet: Vector3) -> bool:
    var top := feet + Vector3.UP * Balloons.HEIGHT
    for box: Dictionary in world.boxes.values():
        if world.db.catalog.get(box.kind, {}).get("walk", false): continue
        var bounds: AABB = box.box
        if bounds.grow(.24).intersects_segment(box.inv * (ground + Vector3.UP * .64), box.inv * top) != null:
            return false
    return true

func balloon_spot(world, actor, can_launch: Callable) -> Vector3:
    var sky := Rect2(viewport.position, viewport.size * Vector2(1., .32))
    var head_height := _head_height(actor)
    var lanes: Array[Rect2] = []
    for hole: Rect2 in _exposed_areas():
        var lane := hole.intersection(sky)
        if lane.has_area(): lanes.append(lane)
    lanes.sort_custom(func(a: Rect2, b: Rect2): return a.get_area() > b.get_area())
    var reserved: Array[Rect2] = []
    for guest: Dictionary in world.visitors.values():
        var work = guest.get("work")
        if work and guest.actor != actor and work.attention_air.is_finite():
            reserved.append(Balloons.signal_bounds(camera, work.attention_air, _head_height(guest.actor)).grow(12.))
    for depth: float in SKY_DEPTHS:
        for area: Rect2 in lanes:
            for y: float in [.56, .42, .70, .30, .82, .18]:
                for x: float in FOREGROUND_X:
                    var screen := area.position + area.size * Vector2(x, y)
                    var feet := camera.project_position(screen, depth) - Vector3.UP * head_height
                    var at := Vector2(feet.x, feet.z)
                    var ground := Vector3(at.x, world.altitude(at), at.y)
                    var rise := feet.y - ground.y
                    if rise < .97 or rise > 9.: continue
                    var frame := Balloons.signal_bounds(camera, feet, head_height)
                    if not frame.has_area() or not _uncovered(frame.grow(8.)): continue
                    if reserved.any(func(other: Rect2): return other.intersects(frame)): continue
                    if can_launch.call(at) and _clear_launch_column(world, ground, feet) and balloon_sight(world, actor, feet):
                        return feet
    return Vector3.INF
