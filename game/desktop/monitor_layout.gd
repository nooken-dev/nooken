extends RefCounted
## The scene owns monitor nodes, live client sizes and the projection camera.
## The native layout owns placement, fit, clipping and the pending neighbour.
const Surface = preload("res://desktop/monitor_surface.gd")
const Layout := &"LandsideSpatialLayout"
var desk
var _manager
var pending: int:
    get: return _manager.pending() if _manager else -1
var anchor: int:
    get: return _manager.anchor() if _manager else -1


# The island trial has no host clients. It never needs a placement manager.
func _model():
    if not _manager: _manager = ClassDB.instantiate(Layout)
    return _manager


func remember_view(id: int) -> void:
    var views: Array = desk.workspace.views.values() if desk.workspace and desk.workspace.showing else [desk.flat]
    for view in views:
        if not view.visible or not desk.screens.has(view.id): continue
        var screen: Surface = desk.screens[view.id]
        var update: Dictionary = ClassDB.class_call_static(Layout, &"remember_view", view.id == id,
            view.display_rect.size, view.density, screen.flat_size, screen.frame, screen.placed)
        if update:
            screen.flat_size = update.flat_size
            screen.placed = update.placed


func facing() -> Basis:
    return ClassDB.class_call_static(Layout, &"facing", desk.app.stage.player.global_rotation.y)


func face(screen: Surface) -> void:
    screen.global_basis = ClassDB.class_call_static(Layout, &"face",
        desk.app.stage.player.global_position, screen.global_position, screen.scale)


func initial(index: int) -> Transform3D:
    var player: Node3D = desk.app.stage.player
    return ClassDB.class_call_static(Layout, &"initial", player.global_position, player.global_rotation.y, index)


func bring(id: int, save := true) -> void:
    var screen: Surface = desk.screens[id]
    var player: Node3D = desk.app.stage.player
    screen.area = desk.app.db.area
    screen.global_transform = ClassDB.class_call_static(Layout, &"bring", player.global_position,
        player.global_rotation.y, screen.aperture, screen.scale.x, screen.flat_size, screen.placed)
    screen.placed = true
    if save:
        desk.lens.frame_walk([screen])
        for other: Surface in desk.screens.values():
            if other != screen: other.recalled_at = Vector3.INF
        if desk.workspace: desk.workspace.places.save_screen(id)


func begin_edit() -> void:
    var active: Surface = desk.screens[desk.selected]
    if ClassDB.class_call_static(Layout, &"recall", active.area == desk.app.db.area, active.placed, active.flat_size):
        bring(active.id, false)
        desk.refresh_surfaces()
    var ids: Array[int] = [active.id]
    for screen: Surface in desk.screens.values():
        if screen.visible and screen != active: ids.append(screen.id)
    _arrange(ids, true)


func gather() -> void:
    var ids: Array[int] = []
    for id: int in desk.screens:
        if desk.assigned(id): ids.append(id)
    _arrange(ids)


func _arrange(ids: Array[int], editing := false) -> void:
    if ids.is_empty(): return
    var player: Node3D = desk.app.stage.player
    var model = _model()
    model.begin_group()
    for id in ids:
        var screen: Surface = desk.screens[id]
        model.include_screen(id, screen.aperture, screen.scale.x, screen.flat_size, screen.placed)
    var poses: Dictionary = model.arrange(player.global_position, player.global_rotation.y, desk.selected, editing)
    if poses.is_empty(): return
    desk.selected = poses.keys().front()
    var group: Array = []
    for id: int in poses:
        var screen: Surface = desk.screens[id]
        screen.area = desk.app.db.area
        screen.placed = true
        screen.global_transform = poses[id]
        group.append(screen)
    if desk.mode != desk.Mode.EDIT: desk.lens.frame_walk(group)


func clear_cap(aperture: Vector2, pose: Transform3D) -> Transform3D:
    return ClassDB.class_call_static(Layout, &"clear_cap", desk.app.stage.player.global_position.y, aperture, pose)


func resize(steps: float) -> void:
    if pending >= 0 or not desk.screens.has(desk.selected): return
    var screen: Surface = desk.screens[desk.selected]
    screen.global_transform = ClassDB.class_call_static(Layout, &"resize", desk.app.stage.player.global_position.y,
        screen.aperture, screen.global_transform, screen.scale.x, screen.stretch_content, steps)
    screen.placed = true
    fit_if_clipped(screen)
    desk.controls.edit_status()


func fit_if_clipped(screen: Surface) -> void:
    var camera: Camera3D = desk.lens
    if ClassDB.class_call_static(Layout, &"clipped", camera.get_viewport().get_visible_rect(), desk.spatial._project(camera,screen)):
        desk.lens.frame_group(desk.screens, false)


func free_slot(skip := -1) -> int:
    var states: Dictionary[int, String] = {}
    for id: int in desk.screens:
        states[id] = desk.feeds.info(id).get("state","")
    return ClassDB.class_call_static(Layout, &"free_slot", states, skip)


func can_add() -> bool:
    var allocate: bool = desk.can_allocate_screen()
    return _model().can_add(allocate, -1 if allocate else free_slot())


func beside(screen: Surface, direction: Vector2) -> Transform3D:
    return ClassDB.class_call_static(Layout, &"beside", screen.global_transform, screen.aperture, screen.scale.x, direction)


func open_edges(source: Surface, directions: PackedVector2Array) -> Dictionary:
    var transforms: Array[Transform3D] = []
    var apertures := PackedVector2Array()
    for other: Surface in desk.screens.values():
        if not other.visible or other == source: continue
        transforms.append(other.global_transform)
        apertures.append(other.aperture)
    return ClassDB.class_call_static(Layout, &"open_edges", source.global_transform,
        source.aperture, source.scale.x, directions, transforms, apertures)


func has_room(source: Surface, direction: Vector2) -> bool:
    return open_edges(source, PackedVector2Array([direction])).has(direction)


func label_position(projected: Vector2, size: Vector2, height: float) -> Vector2:
    return ClassDB.class_call_static(Layout, &"label", projected, size, height)


func button_position(viewport: Vector2, center: Vector2, edge: Vector2, direction: Vector2, size: Vector2) -> Vector2:
    return ClassDB.class_call_static(Layout, &"button", viewport, center, edge, direction, size)


func add(direction: Vector2) -> void:
    if not can_add() or not desk.assigned(desk.selected): return
    var source: Surface = desk.screens[desk.selected]
    if not has_room(source, direction): return
    var slot := free_slot()
    if slot < 0: slot = desk.add_screen()
    desk.selected = source.id
    if not _manager.reserve(source.id, slot): return
    var screen: Surface = desk.screens[slot]
    screen.area = source.area
    screen.preview = true
    screen.set_frame(source.aperture)
    screen.global_transform = beside(source, direction)
    desk.refresh_surfaces()
    desk.controls.clear()
    desk.controls.editor()
    desk.lens.frame_group(desk.screens)


func cancel() -> void:
    if not _manager: return
    var slot: int = _manager.cancel()
    if desk.screens.has(slot):
        var screen: Surface = desk.screens[slot]
        screen.preview = false
        screen.set_frame(Vector2.ZERO)
        screen.hide()
