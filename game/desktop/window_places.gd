extends RefCounted
## Save geometry under the same profile key used by app labels and computer copies.
const Apps = preload("res://desktop/linux_apps.gd")
const Surface = preload("res://desktop/monitor_surface.gd")
var space
var db
var _places = ClassDB.instantiate(&"NookenWindowPlaces")


func setup(manager) -> void:
    space = manager
    db = space.desk.app.db


func _record(id: int, create: bool) -> Variant:
    var info: Dictionary = space.feeds.info(id)
    var kind: Variant = info.get("kind")
    if not _places.can_remember(info, kind is String and Apps.available(kind)): return null
    var key: String = space.sessions.profile_id(info)
    var places: Variant = db.settings.get("window_places")
    if not places is Dictionary:
        if not create: return null
        places = {}
        db.settings.window_places = places
    if create and not places.get(key) is Dictionary: places[key] = {}
    return places.get(key)


func _place(id: int, create := false) -> Dictionary:
    var record: Variant = _record(id, create)
    return record if record is Dictionary else {}


func bind(id: int) -> void:
    var place := _place(id)
    var screen = space.desk.screens[id]
    var area: Variant = place.get("area")
    var known: bool = area is String and (db.outdoors(area) or db.spec(area).get("room", false))
    var restored: Dictionary = _places.restore_screen(place, known, Surface.SIZE, Surface.MAX_TILT)
    if restored.has("snap"): space._snaps[id] = restored.snap
    else: space._snaps.erase(id)
    screen.placed = restored.has("pose")
    screen.area = area if screen.placed else db.area
    screen.global_transform = restored.pose if screen.placed else space.desk._default_pose(id)
    # Dropped into the world: it stands there again, headset or not.
    screen.dropped = screen.placed and place.get("dropped") == true
    if restored.has("frame"): screen.set_frame(restored.frame, restored.stretch)


func save_screen(id: int, write := true) -> bool:
    if not Apps.running(space.feeds.info(id)): return false
    var screen = space.desk.screens[id]
    screen.placed = true
    var place: Variant = _record(id, true)
    if not place is Dictionary: return false
    if not _places.save_screen(place, screen.area, screen.global_transform, screen.frame, screen.stretch_content, Surface.SIZE):
        return false
    if screen.dropped: place.dropped = true
    else: place.erase("dropped")
    if write: db.remember(true)
    return true


func save_flat(id: int, at: Vector2, pixels: Vector2i) -> void:
    var place: Variant = _record(id, true)
    if place is Dictionary and _places.save_flat(place, space._snaps.get(id), space.room(), at, pixels):
        db.remember(true)


func floating(id: int) -> Dictionary:
    return _places.floating(_place(id), space.room())
