extends Node
## The Atrium office: the back-wall board and placed boards, the desk screens, your
## agents as penguins, and "Gather the office". Everything comes from Nooken itself
## (source.gd): a board shows an open app or a photo, as a meeting TV and a Gallery
## frame do; desk screens show what Nooken's Computer screen shows; penguins are
## Nooken's own crew. Nothing here talks to the network.

const Source := preload("res://plugins/bundled/atrium_gideon/source.gd")
const Board := preload("res://plugins/bundled/atrium_gideon/board.gd")
const Penguins := preload("res://plugins/bundled/atrium_gideon/penguins.gd")
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const ID := "puffin.atrium_gideon"
const MANIFEST := {"id": ID, "name": "Atrium office board", "version": "2.0.0", "min_game_version": "1.6.0",
	"description": "The Atrium's office board shows an open app or a photo, desk screens follow the open project, and your agents walk the office as penguins.",
	"permissions": []}
const BADGE := "board"
const ATRIUM := "gideon.atrium-island:island"
const GATHER := "atrium_gather"
const BOARD_ACTION := "atrium_board"
## The board's own page: what it shows, from E at a board or the HUD.
const PAGE := "atrium_board_screen"
## A placed board: any Builder collection object with this id.
const PIECE := ".gideon-board"
const SCAN_SECONDS := 2.
const GATHER_WAIT_MS := 15000

var source: Node
var board: Node
var penguins: Node3D
var _app
var _manager
var _scan := Timer.new()
var _gather_until := 0
var _rescan := false
var _pieces: Array = []
## Apps on boards: board key → window id while the app is open. The app itself is saved
## ({"app"}), so it comes back to its board when it opens again.
var _windows := {}


func activate(app, manager) -> void:
	_app = app
	_manager = manager
	source = Source.new()
	source.name = "Source"
	add_child(source)
	source.setup(app)
	board = Board.new()
	board.name = "Board"
	board.source = source
	add_child(board)
	penguins = Penguins.new()
	penguins.name = "AtriumPenguins"
	penguins.visible = false
	penguins.player_at = func() -> Vector3: return _app.stage.player.global_position if _app.stage.player else Vector3.INF
	penguins.walk = _walk_step
	penguins.floor_at = func(at: Vector3) -> float: return _app.stage.altitude(Vector2(at.x, at.z))
	_app.stage.add_child(penguins)
	_app.stage.area_changed.connect(_on_area)
	_app.stage.room_shell.child_entered_tree.connect(_on_scenery)
	_scan.wait_time = SCAN_SECONDS
	_scan.timeout.connect(scan)
	add_child(_scan)
	_scan.start()
	manager.add_hook(ID, &"hud_actions", func(): return {GATHER: ["Gather the office", "group"],
		BOARD_ACTION: ["Office board", "pin"]})
	manager.add_hook(ID, &"hud_action", _hud_action)
	manager.add_hook(ID, &"object_action", _object_action)
	manager.add_hook(ID, &"screen_drop", screen_drop)
	manager.register_page(ID, PAGE, _board_page)
	_rescan = true
	scan.call_deferred()


func deactivate() -> void:
	_scan.stop()
	if _app.stage.area_changed.is_connected(_on_area): _app.stage.area_changed.disconnect(_on_area)
	if _app.stage.room_shell.child_entered_tree.is_connected(_on_scenery):
		_app.stage.room_shell.child_entered_tree.disconnect(_on_scenery)
	board.unbind()
	if is_instance_valid(penguins): penguins.queue_free()


func _hud_action(id: String) -> bool:
	if id == GATHER:
		var problem := gather()
		if problem: _app.toast(problem, "help")
		return true
	if id == BOARD_ACTION:
		if not board.screens.has("board"):
			_app.toast(L10n.text("Go to the Atrium office or place a board to use it."), "pin")
			return true
		_app.open(PAGE, {"id": board.screens.board.piece})
		return true
	return false


func _object_action(id: String) -> Dictionary:
	var kind := str(_app.db.objects.get(id, {}).get("kind", ""))
	if not is_board_piece(kind): return {}
	var name := screen_name(id)
	return {"world_label": name + " · " + what_label(screen_of(id)), "label": name, "page": PAGE, "icon": "pin"}


## What a screen is called: the wall board is the Office board, a placed one keeps its Builder name.
func screen_name(key: String) -> String:
	if not key or is_board_piece(str(_app.db.objects.get(key, {}).get("kind", ""))): return L10n.text("Office board")
	return _app.db.title(key)


## The `screen_drop` hook: an app window or photo dropped on a board. (The Lounge projector and
## Studio display belong to the Atrium office plugin, which answers for them.)
## Photos stay where they are; the screen shows them, as a Gallery frame shows its photo.
## A window moves: one on a board has no frame of its own in the world. `{"showing": slot}` asks
## which board shows it; `{"lift": true}` takes it off the board at `point` (anywhere at INF).
func screen_drop(point: Vector2, what: Dictionary, release: bool) -> Dictionary:
	if what.has("showing"):
		var key: Variant = _key_showing(int(what.showing))
		return {"title": screen_name(key)} if key != null else {}
	if what.has("lift") and not point.is_finite():
		var key: Variant = _key_showing(int(what.get("window", -1)))
		if key == null: return {}
		if release: show_on(key, {})
		return {"window": int(what.window), "title": screen_name(key)}
	if not point.is_finite(): return {}
	var screen: String = board.screen_at(_app.stage.camera, point)
	if not screen: return {}
	# Another piece in front of the board (a projector, a display) takes its own drops.
	var front: String = _app.stage.pick(point)
	if front and _app.db.objects.has(front) and not is_board_piece(str(_app.db.objects[front].get("kind", ""))): return {}
	var key: String = board.screens[screen].piece
	var show := {}
	if what.has("lift"):
		var row: Dictionary = source.window(str(board.shows.get(screen, {}).get("window", "")))
		if row.is_empty(): return {}
		if release: show_on(key, {})
		return {"window": int(row.slot), "title": L10n.text("Take it off %s") % screen_name(key),
			"note": L10n.text("Drag it off   ·   Esc cancels"), "at": board.face_center(screen)}
	if what.has("window"):
		var row: Dictionary = source.window_in(int(what.window))
		if row.is_empty(): return {"error": L10n.text("Only an open app on this desk can be shown here.")} if release else {}
		show = {"window": row.id}
	elif what.has("item"):
		var id := str(what.item)
		if not source.photo(id): return {}
		show = {"photo": id}
	else: return {}
	var title := L10n.text("Show on %s") % screen_name(key)
	if release:
		show_on(key, show)
		_app.toast(screen_name(key) + ": " + what_label(screen), "pin")
	return {"title": title, "name": screen_name(key), "note": L10n.text("Release to show it   ·   Esc cancels")}


## The board key showing the window in a compositor slot, or null.
func _key_showing(slot: int) -> Variant:
	var row: Dictionary = source.window_in(slot)
	if row.is_empty(): return null
	for key: String in _windows:
		if _windows[key] == row.id: return key
	return null


## The screen a key paints: a placed piece's id, or "" for the wall board.
func screen_of(key: String) -> String:
	for id: String in board.screens:
		var screen: Dictionary = board.screens[id]
		if screen.kind == "board" and screen.piece == key: return id
	return ""


## What a board shows, in words.
func what_label(screen: String) -> String:
	var what: Dictionary = board.shows.get(screen, {})
	if what.has("window"):
		var row: Dictionary = source.window(str(what.window))
		return row.name if row else L10n.text("An app that has closed")
	if what.has("photo") and _app.db.objects.has(str(what.photo)): return _app.db.title(str(what.photo))
	return L10n.text("Nothing yet")


## Saved photos: the wall board's in atrium_board, placed boards' in atrium_board_pieces.
func _saved(key: String) -> Dictionary:
	var stored: Variant = _app.db.settings.get("atrium_board_pieces" if key else "atrium_board")
	if not stored is Dictionary: return {}
	var entry: Variant = stored.get(key) if key else stored
	if not entry is Dictionary: return {}
	if entry.get("app") is String and entry.app: return {"app": str(entry.app)}
	return {"photo": str(entry.photo)} if entry.get("photo") is String and entry.photo else {}


func _save(key: String, what: Dictionary) -> void:
	var keep := {"photo": what.photo} if what.has("photo") else {}
	if what.has("window"):
		var app_key := str(source.window(str(what.window)).get("app", ""))
		if app_key: keep = {"app": app_key}
	if key:
		var stored: Variant = _app.db.settings.get("atrium_board_pieces")
		var pieces: Dictionary = stored.duplicate() if stored is Dictionary else {}
		if keep: pieces[key] = keep
		else: pieces.erase(key)
		_app.db.settings.atrium_board_pieces = pieces
	else:
		_app.db.settings.atrium_board = keep
	_app.db.remember()


## Show an open app (`{"window": id}`), a photo (`{"photo": id}`) or nothing on one board.
## `key` is a placed board's object id, or "" for the wall board. Photos are kept; apps last while open.
func show_on(key: String, what: Dictionary) -> void:
	if what.has("window"):
		# One window, one place: it leaves any other board.
		for other: String in _windows.keys():
			if other != key and _windows[other] == str(what.window): show_on(other, {})
		_windows[key] = str(what.window)
	else: _windows.erase(key)
	_save(key, what)
	var screen := screen_of(key)
	if screen: board.show_on(screen, what)


## What a board shows from its saved choice: its app's window if that app is open now, or its photo.
func _from_saved(key: String) -> Dictionary:
	var saved := _saved(key)
	if not saved.has("app"): return saved
	for row: Dictionary in source.windows():
		if str(row.get("app", "")) == saved.app: return {"window": row.id}
	return {}


func _restore() -> void:
	for id: String in board.screens:
		var screen: Dictionary = board.screens[id]
		if screen.kind != "board": continue
		var key: String = screen.piece
		if not _windows.has(key):
			var saved := _from_saved(key)
			if saved.has("window"): _windows[key] = saved.window
		board.show_on(id, {"window": _windows[key]} if _windows.has(key) else _from_saved(key))


## A saved app that opened again goes back on its board.
func _reclaim() -> void:
	for id: String in board.screens:
		var screen: Dictionary = board.screens[id]
		if screen.kind != "board": continue
		if _windows.has(screen.piece) and not source.window(str(_windows[screen.piece])).is_empty(): continue
		var saved := _from_saved(screen.piece)
		if saved.has("window"):
			_windows[screen.piece] = saved.window
			board.show_on(id, saved)


## The board's page, as base Nooken's "Share on the TV" and a frame's photo: open apps,
## then the island's photos, then clear.
func _board_page(params: Dictionary) -> void:
	var key := str(params.get("id", ""))
	var screen := screen_of(key)
	var frame: VBoxContainer = _app.ui.window(screen_name(key), U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT),
		"Showing: " + what_label(screen))
	frame.name = "AtriumBoard"
	var list := U.col(U.stretch(U.scroll(frame), true), U.SM)
	U.stretch(list)
	var current: Dictionary = board.shows.get(screen, {})
	U.txt(list, L10n.text("Open apps"), U.LEAD)
	U.wrap(U.txt(list, L10n.text("Or drag from an app or a photo straight onto the screen. Anyone in the office can see it. An app stops when it closes."), U.SMALL, U.SOFT))
	var apps: Array = source.windows()
	if apps.is_empty(): U.wrap(U.txt(list, L10n.text("No open app on this desk. Open one from a Computer and it shows up here."), U.SMALL, U.SOFT)).name = "BoardNoApps"
	for i in apps.size():
		var row: Dictionary = apps[i]
		var pick := U.button(list, row.name, _pick.bind(key, {"window": row.id}), U.MINT, U.DARK, "check" if current.get("window") == row.id else "")
		pick.name = "BoardWindow_%d" % i
	U.txt(list, L10n.text("Photos"), U.LEAD)
	var pictures: Array = source.photos()
	if pictures.is_empty(): U.wrap(U.txt(list, L10n.text("No photos yet. Drop an image into Pockets and it shows up here."), U.SMALL, U.SOFT)).name = "BoardNoPhotos"
	for row: Dictionary in pictures:
		var pick := U.button(list, row.name, _pick.bind(key, {"photo": row.id}), U.FACE, U.INK, "check" if current.get("photo") == row.id else "")
		pick.name = "BoardPhoto_" + str(row.id).validate_node_name()
		pick.clip_text = true
	var buttons := Layout.flow(frame)
	if not current.is_empty(): U.button(buttons, L10n.text("Clear the board"), _pick.bind(key, {}), U.FOG, U.INK, "close").name = "BoardClear"
	U.stretch(U.button(buttons, L10n.text("Done"), _app.back, U.ACTIVE, U.ACTIVE_INK, "check", U.LARGE))


func _pick(key: String, what: Dictionary) -> void:
	# A window moves here: any other board or screen showing it lets it go.
	var row: Dictionary = source.window(str(what.get("window", "")))
	if row and _app.has_method("screen_drop"):
		_app.screen_drop(Vector2.INF, {"lift": true, "window": int(row.slot)}, true)
	show_on(key, what)
	_app.toast(screen_name(key) + ": " + what_label(screen_of(key)), "pin")
	_app.redraw()


func _on_area(_previous: String, _current: String) -> void:
	_rescan = true
	scan.call_deferred()


func _on_scenery(_node: Node) -> void:
	if _rescan: return
	_rescan = true
	scan.call_deferred()


## True for a placed board piece.
static func is_board_piece(kind: String) -> bool:
	return kind.begins_with("shared.") and kind.ends_with(PIECE)


## Placed boards in this area: {object id: Node3D}.
func board_pieces() -> Dictionary:
	var found := {}
	for id: String in _app.stage.nodes:
		var kind := str(_app.db.objects.get(id, {}).get("kind", ""))
		if not is_board_piece(kind): continue
		var node: Node = _app.stage.nodes[id]
		if is_instance_valid(node) and node.is_inside_tree(): found[id] = node
	return found


## Find the board, desk screens and office desks here.
func scan() -> void:
	var pieces := board_pieces()
	var piece_ids := pieces.keys()
	piece_ids.sort()
	var rebind: bool = _rescan or (not board.screens.is_empty() and not board.bound()) or piece_ids != _pieces
	_rescan = false
	if not _app or not _app.stage.player: return
	if rebind:
		board.unbind()
		board.bind(_app.stage.room_shell, _app.stage.player.global_position)
		board.bind_pieces(pieces)
		_pieces = piece_ids
		_restore()
	_reclaim()
	board.place_readouts(_office_pieces(), _app.stage)
	var was: bool = penguins.visible
	penguins.visible = board.screens.has("board")
	if penguins.visible: penguins.arrange(board.gather_point(), board.work_spots())
	if penguins.visible or was: _on_agents()
	if _gather_until and board.screens.has("board"):
		_gather_until = 0
		_finish_gather()
	elif _gather_until and Time.get_ticks_msec() > _gather_until:
		_gather_until = 0


func _office_pieces() -> Array:
	var pieces := []
	for id: String in _app.stage.boxes:
		var entry: Dictionary = _app.stage.boxes[id]
		var kind := str(entry.get("kind", ""))
		if not kind.begins_with("shared.atrium-office.") or not _app.stage.nodes.has(id): continue
		var node: Node3D = _app.stage.nodes[id]
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		pieces.append({"id": id, "kind": kind, "transform": node.global_transform, "box": entry.box})
	return pieces


func _on_agents() -> void:
	if is_instance_valid(penguins): penguins.sync(source.agents() if penguins.visible else [])


func _walk_step(from: Vector3, step: Vector3) -> Vector3:
	var native = _app.db.native
	if native and native.has_method("walk"):
		var to: Vector2 = native.walk(_app.db.area, Vector2(from.x, from.z), Vector2(step.x, step.z), .25)
		return Vector3(to.x, from.y, to.y)
	return from + step


## Bring everyone to the office board: the player first, then every other character
## beside them. From elsewhere, travel to the Atrium first.
func gather() -> String:
	if _app.stage.driving.active: return L10n.text("Get out of the vehicle, then try again.")
	if _app.stage.flight.active: return L10n.text("Wait until you land, then try again.")
	if board.screens.has("board"): return _finish_gather()
	if _atrium_available() and _app.locations.current() != ATRIUM:
		_gather_until = Time.get_ticks_msec() + GATHER_WAIT_MS
		_app.locations.choose(ATRIUM, "")
		return ""
	return _call_everyone()


func _atrium_available() -> bool:
	for entry: Dictionary in _app.db.location_areas.values():
		if entry.get("location") == ATRIUM: return true
	return false


func _finish_gather() -> String:
	var point: Dictionary = board.gather_point()
	if point.is_empty(): return _call_everyone()
	_app.stage.arrive(_app.db.area, point.at, point.yaw, false)
	return _call_everyone()


func _call_everyone() -> String:
	var people: Array[Dictionary] = _manager.characters()
	var playing: String = _app.stage.player.kind
	for person: Dictionary in people:
		if person.key == playing: playing = person.base
	var problem := ""
	var called := 0
	for person: Dictionary in people:
		if person.key != person.base or person.key == playing: continue
		var answer: String = _manager.call_character(person.key)
		if answer: problem = answer
		else: called += 1
	if called: _app.toast(L10n.text("Everyone is back at the office."), "group")
	elif not problem: _app.toast(L10n.text("You’re at the office."), "group")
	return problem if not called else ""
