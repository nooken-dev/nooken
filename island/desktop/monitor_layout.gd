extends RefCounted
## Positions are in the walking camera's coordinate system, even while the
## separate arrangement lens is active. A slot number has no spatial meaning.
const Surface = preload("res://desktop/monitor_surface.gd")
const GAP := .27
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


func _front(screen: Surface) -> Transform3D:
    var camera: Camera3D = desk.app.stage.camera
    var player: Vector3 = desk.app.stage.player.global_position
    var axes := camera.global_basis.orthonormalized()
    var forward := Vector3(-axes.z.x, 0., -axes.z.z).normalized()
    var view := camera.get_viewport().get_visible_rect().size
    var aim := view * Vector2(.5, .48)
    # Intersect the actual view ray with a vertical plane ahead of the
    # player. Keep a little room for the HUD and the arrangement handles.
    var unit := 2. * tan(deg_to_rad(camera.fov * .5)) / view.y
    # project_position() can still refer to the previous orbit when the
    # picker just took over. Use the walking camera's current transform.
    var ray := -axes.z + axes.y * ((view.y * .5 - aim.y) * unit)
    var depth := maxf(1., (player + forward * 1.4 - camera.global_position).dot(forward) / maxf(.1, ray.dot(forward)))
    var room := (view - Vector2(180., 326.)).max(view * .5)
    var size := screen.aperture + Vector2.ONE * Surface.RIM * 2.
    var rise := size.y * .5 * absf(axes.y.y)
    var height := camera.global_position.y - player.y - .04
    var scale := screen.scale.x
    if not screen.placed and screen.flat_size != Vector2.ZERO:
        var fit := (screen.flat_size / screen.aperture).min(room / size)
        var per_depth := minf(fit.x, fit.y) * unit
        # Solve for clearance along the same view ray. Lifting a large
        # panel vertically instead would push its title above the viewport.
        depth = clampf(height / maxf(.01, rise * per_depth - ray.y), 1., depth)
        scale = clampf(per_depth * depth, .18, 4.)
    var minimum := size * scale / room / unit
    var clearance := (height - rise * scale) / maxf(.01, -ray.y)
    depth = maxf(minf(depth,clearance), maxf(minimum.x, minimum.y))
    var center := camera.global_position + ray * depth
    return Transform3D(axes.scaled(Vector3.ONE * scale), center)


func bring(id: int, save := true) -> void:
    var screen: Surface = desk.screens[id]
    screen.area = desk.app.db.area
    screen.global_transform = _front(screen)
    screen.placed = true
    screen.recalled_at = desk.app.stage.camera.global_position
    if save:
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
    for id in ids:
        var screen: Surface = desk.screens[id]
        if not screen.placed and screen.flat_size != Vector2.ZERO:
            screen.scale = _front(screen).basis.get_scale()
            screen.placed = true
    var start := _front(desk.screens[desk.selected])
    var axes := start.basis.orthonormalized()
    # Lay out each row from the centre outwards. Both spacing and row
    # height depend on the real frames, including each user's scale.
    var bottom := 0.
    for first in range(0, ids.size(), 3):
        var height := 0.
        for i in range(first, mini(first + 3, ids.size())):
            height = maxf(height, _extent(desk.screens[ids[i]]).y)
        if first == 0: bottom = -height * .5
        var middle := _extent(desk.screens[ids[first]]).x
        for i in range(first, mini(first + 3, ids.size())):
            var screen: Surface = desk.screens[ids[i]]
            var x: float = [0., -1., 1.][i - first]
            var offset := x * ((middle + _extent(screen).x) * .5 + GAP)
            screen.area = desk.app.db.area
            screen.recalled_at = desk.app.stage.camera.global_position
            screen.global_transform = Transform3D(axes.scaled(Vector3.ONE * screen.scale.x),
                start.origin + axes.x * offset + axes.y * (bottom + height * .5))
        bottom += height + GAP


func free_slot(skip := -1) -> int:
    for id: int in desk.screens:
        if id == skip: continue
        if desk.feeds.info(id).get("state","") in ["", "closed", "error"]: return id
    return -1


func can_add() -> bool:
    return pending < 0 and (desk.screens.size() < desk.LIMIT or free_slot() >= 0)


func beside(screen: Surface, direction: Vector2) -> Vector3:
    var axes := screen.global_basis.orthonormalized()
    var gap := (_extent(screen) + Vector2.ONE * GAP) * direction
    return screen.global_position + axes.x * gap.x - axes.y * gap.y


func has_room(source: Surface, direction: Vector2) -> bool:
    var center := source.to_local(beside(source, direction))
    var size := source.aperture + Vector2.ONE * Surface.RIM * 2.
    var slot := Rect2(Vector2(center.x,center.y) - size * .5, size)
    for other: Surface in desk.screens.values():
        if not other.visible or other == source: continue
        var relative := source.global_transform.affine_inverse() * other.global_transform
        var half := other.aperture * .5 + Vector2.ONE * Surface.RIM
        var extent := relative.basis.x.abs() * half.x + relative.basis.y.abs() * half.y
        if absf(relative.origin.z) > extent.z + .1: continue
        var radius := Vector2(extent.x, extent.y)
        if slot.intersects(Rect2(Vector2(relative.origin.x,relative.origin.y) - radius, radius * 2.)): return false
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
    screen.global_transform = Transform3D(source.global_basis, beside(source, direction))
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
