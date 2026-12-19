extends RefCounted
## A desk is an arc in front of the avatar. Its geometry is independent
## of the viewing camera, orbit, zoom and native client resolution.
const Surface = preload("res://desktop/monitor_surface.gd")
const GAP := .28
const TILT := .21
const RADIUS := 10.
const CLEARANCE := 1.82
var desk
var pending := -1
var anchor := -1


func remember_view(id: int) -> void:
    var views: Array = desk.workspace.views.values() if desk.workspace and desk.workspace.showing else [desk.flat]
    for view in views:
        if not view.visible or not view.display_rect.has_area() or not desk.screens.has(view.id): continue
        var screen: Surface = desk.screens[view.id]
        if view.id != id and screen.placed: continue
        var size: Vector2 = view.display_rect.size / view.density
        if screen.frame == Vector2.ZERO and screen.flat_size != Vector2.ZERO and not size.is_equal_approx(screen.flat_size):
            screen.placed = false
        screen.flat_size = size


func facing() -> Basis:
    return Basis(Vector3.UP, desk.app.stage.player.global_rotation.y + PI)


func _size_from_view(screen: Surface) -> void:
    if screen.placed or screen.flat_size == Vector2.ZERO: return
    var ratio := screen.flat_size / screen.aperture
    screen.scale = Vector3.ONE * clampf(minf(ratio.x, ratio.y) / Surface.PIXELS_PER_METRE,
        Surface.MIN_SCALE, Surface.MAX_SCALE)
    screen.placed = true


func _center(height: float, row: float, scale: float) -> Transform3D:
    var facing_axes := facing()
    var axes := facing_axes * Basis(Vector3.RIGHT, TILT)
    var foot: Vector3 = desk.app.stage.player.global_position
    # Keep the bottom above the cap, even at maximum zoom and scale.
    var base := foot + Vector3.UP * (CLEARANCE + row)
    var depth := maxf(1.96, 1.35 + sin(TILT)*height*.5)
    var center := base - facing_axes.z * depth + Vector3.UP * (cos(TILT)*height*.5)
    return Transform3D(axes.scaled(Vector3.ONE * scale), center)


func _side(pose: Transform3D, size: Vector2, next: Vector2, side: float, scale: float) -> Transform3D:
    # Join the two inner edges like a hinge. Wider panels need a wider
    # chord, and the tilted corners must still have a little clearance.
    var axes := pose.basis.orthonormalized()
    var angle := clampf(atan(size.x*.5/RADIUS) + atan(next.x*.5/RADIUS), .23, .46)
    # The centre of an extra-wide wing must stay ahead of the avatar.
    angle = minf(angle, asin(minf(1.,2.86/(next.x+GAP))))
    var turn := Basis(Vector3.UP, -side * angle) * axes
    var gap := GAP + minf(size.y,next.y) * absf(axes.z.y) * tan(angle*.5)
    var offset := (axes.x * (size.x+gap) + turn.x * (next.x+gap)) * (.5*side)
    return Transform3D(turn.scaled(Vector3.ONE * scale), pose.origin + offset)


func initial(index: int) -> Transform3D:
    var size := Surface.SIZE + Vector2.ONE * Surface.RIM * 2.
    var pose := _center(size.y, floorf(index / 3.) * (size.y + GAP), 1.)
    if index % 3 == 0: return pose
    return _side(pose,size,size,-1. if index % 3 == 1 else 1.,1.)


func bring(id: int, save := true) -> void:
    var screen: Surface = desk.screens[id]
    screen.area = desk.app.db.area
    _size_from_view(screen)
    screen.global_transform = _center(_extent(screen).y, 0., screen.scale.x)
    screen.placed = true
    if save:
        desk.lens.frame_walk([screen])
        for other: Surface in desk.screens.values():
            if other != screen: other.recalled_at = Vector3.INF
        if desk.workspace: desk.workspace.places.save_screen(id)


func _extent(screen: Surface) -> Vector2:
    return (screen.aperture + Vector2.ONE * Surface.RIM * 2.) * screen.scale.x


func begin_edit() -> void:
    var active: Surface = desk.screens[desk.selected]
    if active.area != desk.app.db.area or (not active.placed and active.flat_size != Vector2.ZERO):
        bring(active.id, false)
        desk.refresh_surfaces()
    var fresh: Array[int] = [active.id]
    for screen: Surface in desk.screens.values():
        if not screen.visible or screen == active: continue
        # Respect an existing layout. A newly tiled desk has no independent
        # positions yet, so size each frame from its own flat view.
        if screen.placed or screen.flat_size == Vector2.ZERO: return
        fresh.append(screen.id)
    if fresh.size() > 1: _arrange(fresh)


func gather() -> void:
    var ids: Array[int] = []
    for id: int in desk.screens:
        if desk.assigned(id): ids.append(id)
    if ids.is_empty(): return
    if desk.selected in ids:
        ids.erase(desk.selected)
        ids.push_front(desk.selected)
    else:
        desk.selected = ids.front()
    _arrange(ids)


func _arrange(ids: Array[int]) -> void:
    var row := 0.
    for first in range(0, ids.size(), 3):
        var end := mini(first + 3, ids.size())
        var height := 0.
        for i in range(first, end):
            var screen: Surface = desk.screens[ids[i]]
            _size_from_view(screen)
            height = maxf(height, _extent(screen).y)
        var middle: Surface = desk.screens[ids[first]]
        var pose := _center(height, row, middle.scale.x)
        for i in range(first, end):
            var screen: Surface = desk.screens[ids[i]]
            screen.area = desk.app.db.area
            screen.placed = true
            screen.global_transform = pose if screen == middle else _side(pose, _extent(middle),
                _extent(screen), -1. if i == first+1 else 1., screen.scale.x)
        row += height * cos(TILT) + GAP
    if desk.mode != desk.Mode.EDIT:
        desk.lens.frame_walk(ids.map(func(id): return desk.screens[id]))


func clear_cap(aperture: Vector2, pose: Transform3D) -> Transform3D:
    var half := aperture*.5 + Vector2.ONE * Surface.RIM
    var low: float = desk.app.stage.player.global_position.y + CLEARANCE
    var rise := absf(pose.basis.x.y)*half.x + absf(pose.basis.y.y)*half.y
    pose.origin.y = maxf(pose.origin.y, low + rise)
    return pose


func resize(steps: float) -> void:
    if pending >= 0 or not desk.screens.has(desk.selected): return
    var screen: Surface = desk.screens[desk.selected]
    var pose := screen.global_transform
    var old := screen.scale.x
    var low := Surface.MIN_SCALE
    var high := Surface.MAX_SCALE
    if screen.frame_density > 0.:
        var shape := screen.aperture / Surface.SIZE
        low = minf(old, low / minf(1., minf(shape.x, shape.y)))
        high = maxf(old, high / maxf(1., maxf(shape.x, shape.y)))
    var scale := clampf(old * pow(1.1, steps), low, high)
    pose.basis = pose.basis.orthonormalized().scaled(Vector3.ONE * scale)
    screen.global_transform = clear_cap(screen.aperture, pose)
    screen.placed = true
    fit_if_clipped(screen)
    desk.controls.edit_status()


func fit_if_clipped(screen: Surface) -> void:
    # Let the user see the change in size. Only pull back when a handle
    # would otherwise slip behind the toolbar or off the viewport.
    var camera: Camera3D = desk.lens
    var room := camera.get_viewport().get_visible_rect().grow_individual(-65.,-147.,-65.,-110.)
    for point in desk.spatial._project(camera,screen):
        if not room.has_point(point):
            desk.lens.frame_group(desk.screens, false)
            return


func free_slot(skip := -1) -> int:
    for id: int in desk.screens:
        if id == skip: continue
        if desk.feeds.info(id).get("state","") in ["", "closed", "error"]: return id
    return -1


func can_add() -> bool:
    return pending < 0 and (desk.screens.size() < desk.LIMIT or free_slot() >= 0)


func beside(screen: Surface, direction: Vector2) -> Transform3D:
    var pose := screen.global_transform
    var size := _extent(screen)
    if direction.x:
        return _side(pose, size, size, direction.x, screen.scale.x)
    pose.origin -= Vector3.UP * direction.y * (size.y * cos(TILT) + GAP)
    return pose


func has_room(source: Surface, direction: Vector2) -> bool:
    var slot := beside(source, direction).affine_inverse()
    var size := source.aperture * .5 + Vector2.ONE * Surface.RIM
    for other: Surface in desk.screens.values():
        if not other.visible or other == source: continue
        var relative := slot * other.global_transform
        var half := other.aperture * .5 + Vector2.ONE * Surface.RIM
        var extent := relative.basis.x.abs() * half.x + relative.basis.y.abs() * half.y
        var offset := relative.origin.abs()
        if offset.z > extent.z + .1: continue
        if offset.x < size.x + extent.x and offset.y < size.y + extent.y: return false
    return true


func add(direction: Vector2) -> void:
    if not can_add() or not desk.assigned(desk.selected): return
    if not has_room(desk.screens[desk.selected],direction): return
    anchor = desk.selected
    var source: Surface = desk.screens[anchor]
    pending = free_slot()
    if pending < 0: pending = desk.add_screen()
    desk.selected = anchor
    if pending < 0: return
    var screen: Surface = desk.screens[pending]
    screen.area = source.area
    screen.preview = true
    screen.set_frame(source.aperture)
    screen.global_transform = beside(source, direction)
    desk.refresh_surfaces()
    desk.controls.clear()
    desk.controls.editor()
    desk.lens.frame_group(desk.screens)


func cancel() -> void:
    if desk.screens.has(pending):
        var screen: Surface = desk.screens[pending]
        screen.preview = false
        screen.set_frame(Vector2.ZERO)
        screen.hide()
    pending = -1
    anchor = -1
