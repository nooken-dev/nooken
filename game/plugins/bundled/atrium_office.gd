extends Node
## The Atrium office and lounge pieces from Builder, each working like the base Nooken piece it
## stands for. The pieces keep their Atrium look; what they do is Nooken's own:
##   Briefing, Research and Agent desks      sit in the chair, then the base computer (its apps,
##                                           "open first", Pip chat, windows; agents work at it)
##   Dispatch, Review, Campaign, Control      the base computer, standing
##   Task board, Output gallery               the base Research board (notes, pins, files)
##   Document archive                         the base filing cabinet (island archive)
##   Skills library                           the app launcher
##   Switchboard                              Settings › Connections
##   Mailroom                                 the base mailbox (deliveries)
##   Lounge projector, Studio display         a screen: any open app window, or a photo
##   Meeting lounge (sofa), Meeting table     sit
## Plants keep Builder's Details. The Gideon board and the piano belong to their own plugins.
## Nothing here reads Gideon or the network.

const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Boards := preload("res://features/board/kit.gd")
const ID := "puffin.atrium_office"
const MANIFEST := {"id": ID, "name": "Atrium office pieces", "version": "2.0.0", "min_game_version": "1.6.0",
	"description": "The Atrium desks, boards, cabinets and screens work like the island’s own computer, board, cabinet, mailbox and screens.",
	"permissions": [], "access": []}
const BADGE := "board"
const SCREEN := "atrium_office_screen"
const COLLECTIONS := ["atrium-office", "atrium-lounge"]
## Each piece and the base Nooken piece it works like. `seat` pieces sit you down first.
const PIECES := {
	"desk": {"base": "computer", "seat": "desk"},
	"research": {"base": "computer", "seat": "desk"},
	"hiring": {"base": "computer", "seat": "desk"},
	"dispatch": {"base": "computer"},
	"review": {"base": "computer"},
	"market": {"base": "computer"},
	"controls": {"base": "computer"},
	"wall": {"base": "board"},
	"board": {"base": "board"},
	"filing": {"base": "cabinet"},
	"shelf": {"base": "launcher"},
	"phone": {"base": "phone"},
	"mail": {"base": "mailbox"},
	"projector": {"base": "screen"},
	"monitor": {"base": "screen"},
	"sofa": {"base": "sofa", "seat": "sofa"},
	"calendar": {"base": "table", "seat": "table"},
}
## Where the picture sits on each screen model, as fractions of its box (makeDisplay in screens.js,
## scaled by the exporter): centre height and width. The original screens are 1800 × 860.
const SCREEN_FIT := {"projector": Vector2(.634, .943), "monitor": Vector2(.654, .932)}
const SCREEN_ASPECT := 860. / 1800.
## The original desk chair sits .26 of the model's 1.55 m depth in from the front; the sofa's three
## cushions are .767 m apart on a 2.68 m couch, seats a little ahead of the middle.
const DESK_SEAT := .26 / 1.552
const SOFA_CUSHION := .767 / 2.684
## Meeting-table chairs stand this far out past the table's edge, in metres.
const TABLE_CHAIR := .38
const SIT_RATE := 2.55
const SCAN_SECONDS := 1.
const MOST_PHOTOS := 24

var _app
var _manager
## Where the player sits now: {"id", "kind": "desk"/"sofa"/"table", "seat": Transform3D, "from": Vector3, "t"}.
var seated := {}
## Placed screens showing something: object id → {"face": MeshInstance3D, "show", "slot", "piece"}.
var screens := {}
## Uses, for QA and the report: piece → times used.
var uses := {}
var _scan := 0.
var _photos := {}


func activate(app, manager) -> void:
	process_priority = 10
	_app = app
	_manager = manager
	# Desks and consoles are computers to the rest of the game: "open first", agents at desks.
	for collection: String in COLLECTIONS:
		for piece: String in PIECES:
			if PIECES[piece].base == "computer": _app.db.roles["shared.%s.%s" % [collection, piece]] = "computer"
	manager.add_hook(ID, &"object_action", _object_action)
	manager.add_hook(ID, &"screen_drop", screen_drop)
	manager.add_hook(ID, &"take_keys", _keys)
	manager.add_hook(ID, &"hold_walking", func() -> bool: return not seated.is_empty())
	manager.register_page(ID, SCREEN, _screen_page)


func deactivate() -> void:
	stand()
	for id: String in screens.keys(): _unbind_screen(id)
	if _app and _app.db:
		for kind: String in _app.db.roles.keys():
			if piece_of(kind): _app.db.roles.erase(kind)


# --- Which piece ---------------------------------------------------------------------------

## The piece name of an Atrium office or lounge object ("desk", "sofa"…), or "".
static func piece_of(kind: String) -> String:
	if not kind.begins_with("shared."): return ""
	var parts := kind.split(".")
	if parts.size() != 3 or not parts[1] in COLLECTIONS: return ""
	return parts[2] if PIECES.has(parts[2]) else ""


## The base Nooken piece an object works like ("computer", "board"…), or "".
static func base_of(kind: String) -> String:
	var piece := piece_of(kind)
	return PIECES[piece].base if piece else ""


func _piece(id: String) -> String:
	return piece_of(str(_app.db.objects.get(id, {}).get("kind", "")))


func _title(id: String) -> String:
	return str(_app.db.title(id)) if _app.db.objects.has(id) else "Station"


func _hand_kind() -> String:
	var db = _app.db
	return str(db.objects[db.hand].kind) if db.hand and db.objects.has(db.hand) else ""


func _object_action(id: String) -> Dictionary:
	var piece := _piece(id)
	if not piece: return {}
	var def: Dictionary = PIECES[piece]
	if seated.get("id", "") == id: return {"world_label": "Stand up", "use": stand}
	var label := ""
	match def.base:
		"computer":
			label = ("Sit at " + _title(id)) if def.get("seat", "") else computer_label(id)
			return {"world_label": label, "use": use.bind(id), "label": "Computer", "page": "computer", "icon": "laptop"}
		"board":
			var db = _app.db
			var pin: bool = db.hand != "" and (db.spec(db.hand).get("file", false) or _hand_kind() == "link")
			label = ("Pin " + db.title(db.hand)) if pin else "Research board"
			return {"world_label": label, "use": use.bind(id), "label": "Research board", "page": "board", "icon": "pin"}
		"cabinet":
			var can: bool = _app.modules.has("archive") and _app.modules.archive.can_archive(_app.db.hand)
			label = ("Archive " + _app.db.title(_app.db.hand)) if can else "Island archive"
			return {"world_label": label, "use": use.bind(id), "label": "Island archive", "page": "archive", "icon": "folder"}
		"launcher": return {"world_label": "Apps", "use": use.bind(id), "label": "Apps", "page": "quick_find", "icon": "grid"}
		"phone": return {"world_label": "Connections", "use": use.bind(id), "label": "Connections", "page": "connections", "icon": "phone"}
		"mailbox": return {"world_label": "Deliveries", "use": use.bind(id), "label": "Deliveries", "page": "bag", "icon": "bag"}
		"screen":
			label = ("Show " + _app.db.title(_app.db.hand)) if _hand_kind() == "photo" else "Screen · " + screen_label(id)
			return {"world_label": label, "use": use.bind(id), "label": "Screen", "page": SCREEN, "icon": "desktop"}
	return {"world_label": "Sit down", "use": use.bind(id)}


## The base computer's prompt (island.gd label_for, "computer").
func computer_label(id: String) -> String:
	return "Open desktop · " + _title(id)


## E at a piece, once the player has walked up to it.
func use(id: String) -> void:
	var piece := _piece(id)
	if not piece or not _app.stage.nodes.has(id): return
	uses[piece] = int(uses.get(piece, 0)) + 1
	var def: Dictionary = PIECES[piece]
	if def.get("seat", ""):
		if not sit(id): return
		if def.base != "computer":
			_app.toast(L10n.text("Sitting at the %s  ·  E or a walking key to stand") % _title(id).to_lower(), "person")
			return
	else: _app.stage.player.gesture("tap", _centre(id))
	match def.base:
		"computer": _use_computer(id)
		"board": _use_board(id)
		"cabinet": _use_cabinet(id)
		"launcher": _app.open("quick_find")
		"phone": _app.open("connections")
		"mailbox": _app.open("bag", {"deliver": true})
		"screen":
			if _hand_kind() == "photo":
				set_screen(id, {"photo": _app.db.hand})
				_app.toast(L10n.text("%s shows %s") % [_title(id), _app.db.title(_app.db.hand)], "desktop")
			else: _app.open(SCREEN, {"id": id})


## As island.gd use(): "computer".
func _use_computer(id: String) -> void:
	_app.open("computer", {"id": id})


## As island.gd use(): "board". A file or link in hand is pinned; otherwise the board opens.
func _use_board(id: String) -> void:
	var db = _app.db
	if _app.modules.has("board") and db.hand and (db.spec(db.hand).get("file", false) or _hand_kind() == "link"):
		if _app.modules.board.pin_item(db.hand, Boards.project_for(db, db.objects[id])): _app.stage.player.gesture("place")
	elif _app.pages.has("board"): _app.open("board", {"id": id})
	else: _app.open("item", {"id": id})


## As island.gd use(): "cabinet". A file in hand is archived; otherwise the archive opens.
func _use_cabinet(id: String) -> void:
	_app.stage.player.gesture("place", _centre(id))
	if _app.modules.archive.can_archive(_app.db.hand): _app.modules.archive.single(_app.db.hand)
	else: _app.open("archive")


# --- Sitting ---------------------------------------------------------------------------------

func _frame(id: String) -> Transform3D:
	var entry: Dictionary = _app.stage.boxes.get(id, {})
	var pose: Dictionary = entry.get("draw", entry)
	if pose.has("inv"): return (pose.inv as Transform3D).affine_inverse()
	return Transform3D(Basis(), _app.stage.nodes[id].global_position) if _app.stage.nodes.has(id) else Transform3D()


func _box(id: String) -> AABB:
	return _app.stage.boxes.get(id, {}).get("box", AABB(Vector3(-.5, 0., -.5), Vector3.ONE))


func _centre(id: String) -> Vector3:
	return _frame(id) * _box(id).get_center()


## Where to sit on a piece, facing the way you would: at a desk the chair faces the desk (-Z); on
## the sofa the nearest cushion faces out (+Z); at the meeting table the nearest chair faces in.
func seat_for(id: String) -> Transform3D:
	var frame := _frame(id)
	var box := _box(id)
	var basis := frame.basis.orthonormalized()
	var middle := box.get_center()
	var kind: String = PIECES.get(_piece(id), {}).get("seat", "")
	if kind == "desk":
		var at := Vector3(middle.x, box.position.y, box.end.z - box.size.z * DESK_SEAT)
		return Transform3D(basis * Basis(Vector3.UP, PI), frame * at)
	var spots := []
	if kind == "table":
		for side: Vector3 in [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]:
			var out := Vector3(side.x * (box.size.x * .5 + TABLE_CHAIR), 0., side.z * (box.size.z * .5 + TABLE_CHAIR))
			spots.append([Vector3(middle.x, box.position.y, middle.z) + out, Basis(Vector3.UP, atan2(-side.x, -side.z))])
	else:
		for slot in [-1., 0., 1.]:
			spots.append([Vector3(middle.x + slot * box.size.x * SOFA_CUSHION, box.position.y, middle.z + box.size.z * .1), Basis()])
	var best: Array = []
	var player: Vector3 = _app.stage.player.global_position
	for spot: Array in spots:
		if best.is_empty() or (frame * (spot[0] as Vector3)).distance_to(player) < (frame * (best[0] as Vector3)).distance_to(player):
			best = spot
	return Transform3D(basis * (best[1] as Basis), frame * (best[0] as Vector3))


func sit(id: String) -> bool:
	if _app.stage.driving.active: return false
	stand()
	var piece := _piece(id)
	seated = {"id": id, "kind": PIECES[piece].seat, "seat": seat_for(id), "from": _app.stage.player.global_position, "t": 0.}
	_app.stage.footpath.cancel()
	_app.stage.player_action = "sit"
	return true


func stand() -> void:
	if seated.is_empty(): return
	seated = {}
	if not _app or not _app.stage or not _app.stage.player: return
	_app.stage.player.set_interest()
	_app.stage.player_action = ""
	var at: Vector2 = _app.db.player
	_app.stage.player.position = Vector3(at.x, _app.stage.altitude(at), at.y)


## While seated, E, Space, Escape and the walking keys stand you up.
func _keys(event: InputEventKey) -> bool:
	if seated.is_empty() or event.echo: return false
	if event.keycode in [KEY_E, KEY_SPACE, KEY_ESCAPE, KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		stand()
		return true
	return false


func _process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.:
		_scan = SCAN_SECONDS
		scan()
	_live_windows()
	if seated.is_empty(): return
	var id: String = seated.id
	if not _app.db.objects.has(id) or not _app.stage.nodes.has(id) or _app.stage.driving.active or _app.mode == "build":
		stand()
		return
	var player: Node3D = _app.stage.player
	seated.t = minf(1., seated.t + delta * SIT_RATE)
	var seat: Transform3D = seated.seat
	player.global_position = (seated.from as Vector3).lerp(seat.origin, smoothstep(0., 1., seated.t))
	player.rotation.y = seat.basis.get_euler().y
	_app.stage.player_action = "sit"


# --- Screens ---------------------------------------------------------------------------------
# A screen shows one of Nooken's open app windows (the same live pixels the in-world screens
# use) or a photo from the island. The choice is kept in settings, per screen.

## Open app windows: [{"slot", "title", "texture"}].
func windows() -> Array:
	var found := []
	var feeds = _app.feeds
	for slot: int in feeds.clients:
		var info: Dictionary = feeds.info(slot)
		if info.get("state", "") in ["", "closed", "error"]: continue
		var texture: Texture2D = feeds.texture(slot)
		if not texture: continue
		found.append({"slot": slot, "title": str(info.get("title", "Window %d" % (slot + 1))), "texture": texture})
	return found


## Photos on the island, newest first.
func photos() -> Array:
	var found := []
	for o: Dictionary in _app.db.objects.values():
		if o.kind == "photo" and o.get("asset", ""): found.append(o)
	found.sort_custom(func(a, b): return str(a.id) > str(b.id))
	return found.slice(0, MOST_PHOTOS)


func screen_show(id: String) -> Dictionary:
	var saved: Variant = _app.db.settings.get("atrium_office_screens", {})
	var show: Variant = saved.get(id, {}) if saved is Dictionary else {}
	return show if show is Dictionary else {}


func screen_label(id: String) -> String:
	var show := screen_show(id)
	if show.has("window"): return str(show.window)
	if show.has("photo"): return _app.db.title(show.photo) if _app.db.objects.has(show.photo) else "Photo"
	return "Off"


## Show a window ({"window": title, "slot": n}), a photo ({"photo": id}) or nothing ({}).
func set_screen(id: String, show: Dictionary) -> void:
	var saved: Variant = _app.db.settings.get("atrium_office_screens", {})
	var next: Dictionary = saved.duplicate() if saved is Dictionary else {}
	if show.is_empty(): next.erase(id)
	else: next[id] = show
	_app.db.settings.atrium_office_screens = next
	_app.db.remember()
	scan()


## The `screen_drop` hook (island.screen_drop): an app window or a photo dragged onto a
## placed screen shows there, as choosing it on the screen's page does.
## A window moves: one on a screen has no frame of its own in the world. `{"showing": slot}` asks
## which screen shows it; `{"lift": true}` takes it off the screen at `point` (anywhere at INF).
func screen_drop(point: Vector2, what: Dictionary, release: bool) -> Dictionary:
	if what.has("showing"):
		var showing := _screens_showing(int(what.showing))
		return {"title": _title(showing[0])} if showing else {}
	if what.has("lift") and not point.is_finite():
		var showing := _screens_showing(int(what.get("window", -1)))
		if showing.is_empty(): return {}
		if release:
			for id: String in showing: set_screen(id, {})
		return {"window": int(what.window), "title": _title(showing[0])}
	if not point.is_finite(): return {}
	var id: String = _app.stage.pick(point)
	if PIECES.get(_piece(id), {}).get("base", "") != "screen": return {}
	var show := {}
	if what.has("lift"):
		var current := screen_show(id)
		var slot := _window_slot(current) if current.has("window") else -1
		if slot < 0: return {}
		if release: set_screen(id, {})
		var entry: Dictionary = screens.get(id, {})
		var at: Vector3 = entry.face.global_position if entry and is_instance_valid(entry.face) else Vector3.INF
		return {"window": slot, "title": L10n.text("Take it off %s") % _title(id), "note": L10n.text("Drag it off   ·   Esc cancels"), "at": at}
	if what.has("window"):
		for entry: Dictionary in windows():
			if entry.slot == int(what.window): show = {"window": entry.title, "slot": entry.slot}
		if show.is_empty(): return {"error": L10n.text("Only an open app window can be shown here.")} if release else {}
	elif what.has("item"):
		var o: Dictionary = _app.db.objects.get(str(what.item), {})
		if o.get("kind", "") != "photo" or not o.get("asset", ""): return {}
		show = {"photo": o.id}
	else: return {}
	if release: _choose(id, show)
	return {"title": L10n.text("Show on %s") % _title(id), "name": _title(id), "note": L10n.text("Release to show it   ·   Esc cancels")}


func _screen_page(params: Dictionary) -> void:
	var id := str(params.get("id", ""))
	if PIECES.get(_piece(id), {}).get("base", "") != "screen":
		_app.back()
		return
	var frame: VBoxContainer = _app.ui.window(_title(id), U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT), "Screen")
	frame.name = "AtriumOfficeScreen"
	U.wrap(U.txt(frame, L10n.text("Show any open app window here, or a photo. You can also drag a window or a photo onto the screen."),
		U.SMALL, U.SOFT, U.REGULAR))
	var list := U.col(U.scroll(frame), U.SNUG)
	U.stretch(list)
	var show := screen_show(id)
	var off := U.button(list, L10n.text("Off"), _choose.bind(id, {}), U.FACE, U.INK, "check" if show.is_empty() else "power")
	off.name = "ScreenOff"
	U.set_choice(off, show.is_empty(), false)
	U.txt(list, L10n.text("App windows"), U.SMALL, U.DARK, U.HEAVY)
	var open := windows()
	if open.is_empty(): U.wrap(U.txt(list, L10n.text("No app windows are open. Open one from Apps, then choose it here."), U.SMALL, U.SOFT))
	for entry: Dictionary in open:
		var picked: bool = show.get("window", "") == entry.title and int(show.get("slot", -1)) == entry.slot
		var pick := U.button(list, entry.title, _choose.bind(id, {"window": entry.title, "slot": entry.slot}), U.FACE, U.INK,
			"check" if picked else "desktop")
		pick.name = "ScreenWindow%d" % entry.slot
		U.set_choice(pick, picked, false)
	U.txt(list, L10n.text("Photos"), U.SMALL, U.DARK, U.HEAVY)
	var pictures := photos()
	if pictures.is_empty(): U.wrap(U.txt(list, L10n.text("No photos on the island yet. Import one into your pockets."), U.SMALL, U.SOFT))
	for o: Dictionary in pictures:
		var picked: bool = show.get("photo", "") == o.id
		var pick := U.button(list, _app.db.title(o.id), _choose.bind(id, {"photo": o.id}), U.FACE, U.INK, "check" if picked else "photo")
		pick.name = "ScreenPhoto_" + str(o.id).validate_node_name()
		U.set_choice(pick, picked, false)
	var buttons := Layout.flow(frame)
	if _app.pages.has("quick_find"):
		U.button(buttons, L10n.text("Apps"), _open_apps, U.FOG, U.INK, "grid", U.LARGE).name = "ScreenApps"
	if show.has("window") and _app.monitors.screens.has(int(show.slot)):
		U.button(buttons, L10n.text("Use window"), _use_window.bind(int(show.slot)), U.MINT, U.PINE, "desktop", U.LARGE).name = "ScreenUse"
	U.stretch(U.button(buttons, L10n.text("Done"), _app.close_all, U.ACTIVE, U.ACTIVE_INK, "check", U.LARGE)).name = "OfficeDone"


func _choose(id: String, show: Dictionary) -> void:
	# A window moves here: any other board or screen showing it lets it go.
	if show.has("window") and _app.has_method("screen_drop"):
		_app.screen_drop(Vector2.INF, {"lift": true, "window": int(show.slot)}, true)
	set_screen(id, show)
	_app.toast(_title(id) + ": " + screen_label(id), "desktop")
	_app.redraw()


func _open_apps() -> void:
	_app.close_all()
	_app.open("quick_find")


func _use_window(slot: int) -> void:
	_app.close_all()
	_app.monitors.focus_screen(slot)


## Placed screens whose saved choice is the window in `slot` now, in any place.
func _screens_showing(slot: int) -> Array:
	var found := []
	if slot < 0: return found
	var saved: Variant = _app.db.settings.get("atrium_office_screens", {})
	if not saved is Dictionary: return found
	for id: String in saved:
		var show: Variant = saved[id]
		if show is Dictionary and show.has("window") and _window_slot(show) == slot: found.append(id)
	return found


## The window a screen shows now: its saved slot if that still holds the same title, else any
## window with that title, else -1.
func _window_slot(show: Dictionary) -> int:
	var open := windows()
	for entry: Dictionary in open:
		if entry.slot == int(show.get("slot", -1)) and entry.title == show.window: return entry.slot
	for entry: Dictionary in open:
		if entry.title == show.window: return entry.slot
	return -1


## Bind or drop each placed screen's picture to match its choice.
func scan() -> void:
	if not _app or not _app.stage: return
	var wanted := {}
	for id: String in _app.stage.nodes:
		var piece := _piece(id)
		if PIECES.get(piece, {}).get("base", "") != "screen": continue
		var node: Node = _app.stage.nodes[id]
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		var show := screen_show(id)
		var texture: Texture2D = null
		var slot := -1
		if show.has("window"):
			slot = _window_slot(show)
			texture = _app.feeds.texture(slot) if slot >= 0 else null
		elif show.has("photo"): texture = _photo(str(show.photo))
		if not texture: continue
		wanted[id] = true
		_bind_screen(id, piece, node, show, slot, texture)
	for id: String in screens.keys():
		if not wanted.has(id): _unbind_screen(id)


## Window pixels change every frame; keep each window screen on the feed's current texture.
func _live_windows() -> void:
	for id: String in screens:
		var entry: Dictionary = screens[id]
		if entry.slot < 0 or not is_instance_valid(entry.face): continue
		var texture: Texture2D = _app.feeds.texture(entry.slot)
		var material := entry.face.material_override as StandardMaterial3D
		if texture and material and material.albedo_texture != texture:
			material.albedo_texture = texture
			_fit(id, entry, texture)


func _photo(photo_id: String) -> Texture2D:
	var o: Dictionary = _app.db.objects.get(photo_id, {})
	if o.is_empty(): return null
	var path: String = _app.db.image_path(o, false)
	if not FileAccess.file_exists(path): path = _app.db.image_path(o, true)
	if _photos.has(path): return _photos[path]
	var image: Image = Image.load_from_file(path) if FileAccess.file_exists(path) else null
	var texture: Texture2D = ImageTexture.create_from_image(image) if image else null
	if texture: _photos[path] = texture
	return texture


func _bind_screen(id: String, piece: String, node: Node3D, show: Dictionary, slot: int, texture: Texture2D) -> void:
	var entry: Dictionary = screens.get(id, {})
	if entry and (not is_instance_valid(entry.face) or entry.face.get_parent() != node):
		_unbind_screen(id)
		entry = {}
	if entry.is_empty():
		var face := MeshInstance3D.new()
		face.name = "OfficeScreen"
		face.mesh = QuadMesh.new()
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		face.material_override = material
		node.add_child(face)
		entry = {"face": face, "show": {}, "slot": -1, "piece": piece}
		screens[id] = entry
	entry.show = show
	entry.slot = slot
	(entry.face.material_override as StandardMaterial3D).albedo_texture = texture
	_fit(id, entry, texture)


## Fit the picture inside the screen, keeping its shape, centred on the model's display.
func _fit(id: String, entry: Dictionary, texture: Texture2D) -> void:
	var box := _box(id)
	var fit: Vector2 = SCREEN_FIT[entry.piece]
	var area := Vector2(box.size.x * fit.y, box.size.x * fit.y * SCREEN_ASPECT)
	var pixels := texture.get_size()
	var size := area
	if pixels.x > 0. and pixels.y > 0.:
		var aspect := pixels.x / pixels.y
		size = Vector2(area.x, area.x / aspect) if aspect >= area.x / area.y else Vector2(area.y * aspect, area.y)
	(entry.face.mesh as QuadMesh).size = size
	var middle := box.get_center()
	entry.face.global_transform = _frame(id) * Transform3D(Basis(), Vector3(middle.x, box.position.y + box.size.y * fit.x, middle.z + .03))


func _unbind_screen(id: String) -> void:
	var entry: Dictionary = screens.get(id, {})
	screens.erase(id)
	if entry and is_instance_valid(entry.face): entry.face.queue_free()


## What a bound screen shows now, for QA: {"show", "slot", "texture"}, or {} when off.
func screen_display(id: String) -> Dictionary:
	var entry: Dictionary = screens.get(id, {})
	if entry.is_empty() or not is_instance_valid(entry.face): return {}
	return {"show": entry.show, "slot": entry.slot, "texture": (entry.face.material_override as StandardMaterial3D).albedo_texture}
