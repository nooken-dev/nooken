extends RefCounted
## Only intentional moves are remembered. A compositor slot, application
## token or screen index can be recycled by a completely different project.
const Apps = preload("res://desktop/linux_apps.gd")
const Surface = preload("res://desktop/monitor_surface.gd")
var space
var db

func setup(manager) -> void:
    space = manager
    db = space.desk.app.db

func _place(id: int, create := false) -> Dictionary:
    var info: Dictionary = space.feeds.info(id)
    # Extra top-levels have no stable identity after the app exits. Never
    # replay or overwrite the original profile's saved position for them.
    if info.has("opener") or not Apps.running(info) or not Apps.valid(info): return {}
    var key: String = space.sessions.profile_id(info)
    var places: Dictionary = db.settings.get("window_places",{})
    if create and not places.has(key):
        places[key] = {}
        db.settings.window_places = places
    return places.get(key,{})

func _numbers(values, count: int) -> bool:
    if not values is Array or values.size() != count: return false
    for value in values:
        if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value): return false
    return true

func bind(id: int) -> void:
    var place := _place(id)
    var screen = space.desk.screens[id]
    # Even an app with no recorded position gets a clean starting pose.
    screen.area = db.area
    screen.global_transform = space.desk._default_pose(id)
    var snap = place.get("snap")
    if _numbers(snap,2) and snap[0] in [0.,.5,1.] and snap[1] in [0.,.5,1.]:
        space._snaps[id] = Vector2(snap[0],snap[1])
    var area = place.get("area")
    if not area is String or not (db.outdoors(area) or db.spec(area).get("room",false)): return
    var pose = place.get("pose")
    if not _numbers(pose,12): return
    var axes := Basis(Vector3(pose[3],pose[4],pose[5]),Vector3(pose[6],pose[7],pose[8]),Vector3(pose[9],pose[10],pose[11]))
    var origin := Vector3(pose[0],pose[1],pose[2])
    if not origin.is_finite() or not axes.is_finite() or axes.determinant() <= .001: return
    var scale := axes.get_scale()
    if scale[scale.min_axis_index()] < .17 or scale[scale.max_axis_index()] > 4.01: return
    screen.area = area
    # Level previously banked screens without rearranging the desk.
    var upright := Basis.from_euler(Surface.upright_angles(axes))
    screen.global_transform = Transform3D(upright * Basis.from_scale(scale),origin)
    screen.placed = true
    var frame = place.get("frame")
    if not _numbers(frame,2): return
    var extent := Vector2(frame[0], frame[1])
    var limit := Surface.SIZE * (4.01 / .17)
    if extent.x <= 0. or extent.y <= 0. or extent.x > limit.x or extent.y > limit.y: return
    var stretch = place.get("stretch_content")
    if not stretch is bool:
        # A positive density marked a reshaped screen in earlier saves.
        var density = place.get("frame_density", 0.)
        stretch = typeof(density) in [TYPE_INT, TYPE_FLOAT] and is_finite(density) and density > 0.
    screen.set_frame(extent, stretch)

func save_screen(id: int, write := true) -> bool:
    if not Apps.running(space.feeds.info(id)): return false
    var screen = space.desk.screens[id]
    screen.placed = true
    var t: Transform3D = screen.global_transform
    var a := t.basis
    var place := _place(id,true)
    place.area = screen.area
    if screen.frame == Vector2.ZERO: place.erase("frame")
    else: place.frame = [screen.frame.x,screen.frame.y]
    if screen.stretch_content: place.stretch_content = true
    else: place.erase("stretch_content")
    place.erase("frame_density")
    place.pose = [t.origin.x,t.origin.y,t.origin.z,a.x.x,a.x.y,a.x.z,a.y.x,a.y.y,a.y.z,a.z.x,a.z.y,a.z.z]
    if write: db.remember(true)
    return true

func save_flat(id: int, at: Vector2, pixels: Vector2i) -> void:
    var place := _place(id,true)
    if space._snaps.has(id):
        var edge: Vector2 = space._snaps[id]
        place.snap = [edge.x,edge.y]
    else:
        place.erase("snap")
        var room: Rect2 = space.room()
        var relative := ((at-room.position)/room.size).clamp(Vector2.ZERO,Vector2.ONE)
        place.floating = [relative.x,relative.y,pixels.x,pixels.y]
    db.remember(true)

func floating(id: int) -> Dictionary:
    var data = _place(id).get("floating")
    if not _numbers(data,4): return {}
    var room: Rect2 = space.room()
    var at := (room.position+Vector2(data[0],data[1]).clamp(Vector2.ZERO,Vector2.ONE)*room.size).round()
    var pixels := Vector2i(clampi(int(data[2]),64,8192),clampi(int(data[3]),64,4320))
    return {"at":at,"pixels":pixels}
