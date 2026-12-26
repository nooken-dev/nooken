extends "res://qa/ui_test.gd"
## The Atrium office uses only Nooken's own data and code paths: a board shows an
## open app or a photo (as a meeting TV shares a window and a Gallery frame holds a
## photo), desk screens show what Nooken's Computer screen shows, penguins follow
## Nooken's crew, and nothing in these plugins can reach the network.

const Source := preload("res://plugins/bundled/atrium_gideon/source.gd")
const Board := preload("res://plugins/bundled/atrium_gideon/board.gd")
const Plugin := preload("res://plugins/bundled/atrium_gideon/atrium_gideon.gd")
const Runner := preload("res://world/worker_walk.gd")
const FOLDERS := ["res://plugins/bundled/atrium_gideon/", "res://plugins/bundled/atrium_ui/"]
const SCAN_WAIT := 2.4

var plugin
var window_picture: ImageTexture
var agents := []



func _init() -> void:
	plugins_on = GIDEON_BAY_PLUGINS

func exercise():
	root.size = Vector2i(1280, 800)
	await boot()
	game.force_input = true
	game.close_all()
	# Optional: run with the Gideon Bay package installed, as a player would have it.
	var bay := OS.get_environment("GIDEON_BAY_ZIP")
	if bay:
		var problem: String = game.plugins.install_package(bay)
		problem = problem if problem else game.plugins.set_enabled("gideon.bay", true)
		check(problem.is_empty(), "Gideon Bay is installed and on " + problem)
	_no_network()
	_reading()
	plugin = game.plugins._active.get(Plugin.ID, {}).get("node")
	check(plugin != null and game.plugins.list_plugins().any(func(p): return p.id == Plugin.ID and p.enabled and p.active),
		"The Atrium board is a bundled plugin, on by default")
	if not plugin:
		await done()
		return
	var actions := {}
	for provided in game.plugins.call_hook(&"hud_actions"):
		if provided is Dictionary: actions.merge(provided)
	check(actions.has(Plugin.GATHER) and actions.has(Plugin.BOARD_ACTION), "Gather the office and Office board are HUD actions")
	# Headless QA has no compositor or agent service: stand in for one open app and three agents.
	var image := Image.create(1600, 900, false, Image.FORMAT_RGBA8)
	image.fill(Color("#3c78d8"))
	window_picture = ImageTexture.create_from_image(image)
	plugin.source.window_source = func() -> Array: return [{"id": "qa-window", "name": "Browser · Screen 1", "texture": window_picture, "slot": 0}]
	agents = [{"id": "a1", "name": "Hermes", "title": "Approve the media plan", "where": "Island", "state": "Needs you"},
		{"id": "a2", "name": "Claude Code", "title": "Editing", "where": "Puffin", "state": "Working"},
		{"id": "a3", "name": "Pip", "title": "Waiting for a task", "where": "Island", "state": "Ready"}]
	plugin.source.agent_source = func() -> Array: return agents
	await _missing_parts()
	print("STEP The office board, desk screens and penguins in a stand-in Atrium")
	await _fake_place()
	await _board_pieces()
	await done()


## No env file, token, address or network client anywhere in the Atrium plugins.
func _no_network() -> void:
	check(not FileAccess.file_exists("res://plugins/bundled/atrium_gideon/feed.gd"), "The Gideon reader is not in the game")
	var words := ["HTTPRequest", "HTTPClient", "StreamPeer", "PacketPeer", "WebSocket", "TCPServer", "UDPServer", "ENetConnection",
		"http://", "https://", "GIDEON_TOKEN", "GIDEON_URL", "Bearer", ".env", "OS.execute", "create_process"]
	var files := 0
	for folder: String in FOLDERS:
		for name: String in DirAccess.get_files_at(folder):
			if not name.ends_with(".gd"): continue
			files += 1
			var text := FileAccess.get_file_as_string(folder + name)
			var found := words.filter(func(word): return text.contains(word))
			check(found.is_empty(), name + " has no network code " + str(found))
	check(files >= 8, "Every Atrium plugin script was checked (%d)" % files)


## The island's own crew, most urgent first, and pictures cropped to fill.
func _reading() -> void:
	var worker := func(identity: String, source: String, live: String, project := "", title := "") -> Runner:
		var runner := Runner.new()
		runner.name = "Courier"
		runner.identity = identity
		runner.source = source
		runner.live = live
		runner.project = project
		runner.chat_title = title
		return runner
	var gone: Runner = worker.call("app:gone", "Codex", "think")
	gone.dismissed = true
	var rows: Array = Source.rows([worker.call("app:t3:2", "Claude Code", ""), worker.call("app:t3:1", "T3 Code · #1", "edit", "p2", "Write the welcome email"),
		gone, worker.call("app:hermes:1", "Hermes", "question", "p1")], {"p2": {"name": "Harbor Post"}})
	check(rows.map(func(r): return r.state) == ["Needs you", "Working", "Ready"] and rows[0].name == "Hermes"
		and rows[1].name == "T3 Code · #1" and rows[1].title == "Write the welcome email" and rows[1].where == "Harbor Post"
		and rows[2].name == "Claude Code" and rows[2].where == "Island",
		"Agents follow the island's crew: asking first, then working, then ready; dismissed ones leave " + str(rows))
	var state := func(live: String) -> String: return Source.rows([worker.call("app:t3:1", "T3 Code · #1", live)], {})[0].state
	for live: String in ["start", "think", "command", "edit", "read", "web", "reply", "tool"]:
		check(state.call(live) == "Working", "An agent is working while its activity is " + live)
	for live: String in ["", "ready", "done", "failed", "stopping"]:
		check(state.call(live) == "Ready", "An agent is ready when its activity is '%s'" % live)
	check(state.call("question") == "Needs you", "An agent that asks needs you")
	var wide := Board.cover(Vector2(1600, 900), Vector2(1800, 860))
	check(is_equal_approx(wide.size.x, 1.) and wide.size.y < 1. and is_equal_approx(wide.position.y, (1. - wide.size.y) * .5),
		"A 16:9 app fills the wide board, cropped top and bottom like a frame")
	var tall := Board.cover(Vector2(800, 1200), Vector2(1800, 860))
	check(tall.size.x == 1. and tall.size.y < .4, "A tall photo is cropped to the middle")
	check(Board.cover(Vector2(1800, 860), Vector2(1800, 860)) == Rect2(0, 0, 1, 1), "A picture the board's shape is shown whole")


## A place without screens binds nothing and nothing fails.
func _missing_parts() -> void:
	var plain := Node3D.new()
	plain.name = "PlainScenery"
	var mesh := MeshInstance3D.new()
	mesh.name = "Wall"
	mesh.mesh = BoxMesh.new()
	plain.add_child(mesh)
	game.stage.room_shell.add_child(plain)
	await create_timer(.2).timeout
	check(plugin.board.screens.is_empty() and not plugin.penguins.visible, "A place without screens is skipped quietly")
	plain.queue_free()
	await process_frame


func _photo() -> String:
	for i in 100:
		for item: Dictionary in db.objects.values():
			if item.get("kind") == "photo" and item.get("asset") and plugin.source.photo(item.id): return item.id
		await create_timer(.1).timeout
	return ""


func _press(name: String) -> bool:
	var button := game.ui.overlay.find_child(name, true, false) as Button
	check(button != null, "The board page offers " + name)
	if not button: return false
	await click(button)
	await process_frame
	return true


## A stand-in for the Atrium place: the board, two desk screens and an office desk piece.
func _fake_place() -> void:
	var player: Vector3 = game.stage.player.global_position
	# Put the stand-in office where the camera looks, so the screenshots and video show it.
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	forward = forward.normalized() if forward.length() > .01 else Vector3(sin(game.db.heading), 0., cos(game.db.heading))
	var scenery := Node3D.new()
	scenery.name = "FakeAtrium"
	var wall := Node3D.new()
	wall.name = "Screen_board"
	wall.position = player + forward * 11. + Vector3.UP * 3.2
	wall.rotation.y = atan2(forward.x, forward.z) + PI
	var face := MeshInstance3D.new()
	face.name = "Face"
	var quad := QuadMesh.new()
	quad.size = Vector2(8.03, 3.84)
	face.mesh = quad
	wall.add_child(face)
	scenery.add_child(wall)
	var side := forward.cross(Vector3.UP)
	var desks: Array[MeshInstance3D] = []
	for i in 2:
		var desk := MeshInstance3D.new()
		desk.name = "Screen_desk%d" % (i + 1) + ("__2" if i else "")
		var small := QuadMesh.new()
		small.size = Vector2(1.94, .58)
		desk.mesh = small
		desk.position = player + forward * 4. + side * (i * 4. - 2.) + Vector3.UP * 1.4
		desk.rotation.y = atan2(forward.x, forward.z) + PI
		scenery.add_child(desk)
		desks.append(desk)
	game.stage.room_shell.add_child(scenery)
	await create_timer(.4).timeout
	var board = plugin.board
	check(board.screens.has("board") and board.screens.has("desk1") and board.screens.has("desk2"),
		"Screen_board and Screen_desk<n> (with a __ suffix) are found " + str(board.screens.keys()))
	var material: Variant = face.material_override
	check(material is StandardMaterial3D and material.albedo_texture is ViewportTexture and board.showing() == "",
		"With nothing shared the board shows the Atrium mark")
	check(Board.upright_uv(face) and material.uv1_scale.y > 0., "A quad's top-down UVs keep pictures as they are")
	check(board.board_normal().dot(player - wall.position) > 0., "The board faces the room")
	await capture("atrium-board-idle")
	print("STEP Desk screens show what Nooken's Computer screen shows")
	# Desk screens show what Nooken's Computer screen shows for this work corner.
	var screens = game.modules.screens
	var desk_material: StandardMaterial3D = desks[0].material_override
	check(desk_material and desk_material.albedo_texture == plugin.source.desk_picture() and desk_material.albedo_texture != null,
		"A desk screen shows the Computer screen's picture for this corner")
	# Stand in for a work window mirrored to a Computer here.
	var mirrored := ImageTexture.create_from_image(Image.create(640, 360, false, Image.FORMAT_RGBA8))
	game.tick.disconnect(screens._tick)
	screens.live = db.active
	screens.linked = "qa_computer"
	screens.local_image = mirrored
	await create_timer(.5).timeout
	check(desk_material.albedo_texture == mirrored, "A work window mirrored to a Computer reaches the Atrium desk screens too")
	screens.stop_mirror()
	game.tick.connect(screens._tick)
	await create_timer(.5).timeout
	check(desk_material.albedo_texture == screens.T3_SUNSET, "When the mirror stops, the desk screens return to the wallpaper")
	print("STEP Office board: show an open app on the big board")
	# The Office board control opens the board's page.
	game.plugins.call_hook(&"hud_action", [Plugin.BOARD_ACTION])
	await process_frame
	check(game.mode == Plugin.PAGE, "Office board opens the board's page")
	var labels := " ".join(game.ui.overlay.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(not labels.contains("Gideon") and not labels.to_lower().contains("offline"), "The page never says Gideon or offline")
	await capture("atrium-board-page")
	if await _press("BoardWindow_0"):
		check(material.albedo_texture == window_picture and board.showing() == "window", "Choosing an open app puts it on the board")
		check(material.uv1_scale.y < 1. and is_equal_approx(material.uv1_scale.x, 1.), "The app fills the board, cropped like a frame")
	game.close_all()
	await capture("atrium-board-window")
	# The app closes: the board goes back to the mark, as a meeting TV stops sharing.
	var open := [true]
	plugin.source.window_source = func() -> Array:
		return [{"id": "qa-window", "name": "Browser · Screen 1", "texture": window_picture, "slot": 0}] if open[0] else []
	open[0] = false
	await create_timer(.5).timeout
	check(board.showing() == "" and material.albedo_texture is ViewportTexture, "When the app closes the board shows the mark again")
	open[0] = true
	await create_timer(.5).timeout
	check(board.showing() == "window", "A still-open app comes back on the board")
	print("STEP Office board: frame a photo from the island")
	var photo := await _photo()
	check(photo != "", "The island has a photo for the board")
	if photo:
		game.plugins.call_hook(&"hud_action", [Plugin.BOARD_ACTION])
		await process_frame
		if await _press("BoardPhoto_" + photo.validate_node_name()):
			check(material.albedo_texture == plugin.source.photo(photo) and board.showing() == "photo"
				and db.settings.atrium_board.get("photo") == photo, "Choosing a photo frames it on the board and keeps it")
		game.close_all()
		await capture("atrium-board-photo")
	print("STEP Penguins follow Nooken's agents")
	# Penguins: one needs you, one is working, one is ready.
	plugin.scan()
	check(plugin.penguins.visible and plugin.penguins.crew.size() == 3, "Three penguins for three agents " + str(plugin.penguins.crew.size()))
	var working := ""
	var waiting := ""
	for id: String in plugin.penguins.crew:
		var state: String = plugin.penguins.state_of(id)
		if state == "Working": working = id
		if state == "Needs you": waiting = id
	var start: Vector3 = plugin.penguins.crew[working].root.position
	await create_timer(1.5).timeout
	var c: Dictionary = plugin.penguins.crew[working]
	var spot: Vector3 = plugin.penguins.goal(c)
	check(board.work_spots().has(spot), "A working agent heads for a desk")
	check(Vector2(c.root.position.x - spot.x, c.root.position.z - spot.z).length() < Vector2(start.x - spot.x, start.z - spot.z).length()
		or start.distance_to(spot) < .3, "The working penguin walks towards its desk")
	var w: Dictionary = plugin.penguins.crew[waiting]
	check(w.label.visible and w.label.text.contains("Hermes") and w.label.text.contains("Needs you"), "A penguin that needs you says so")
	agents = agents.slice(0, 2)
	plugin.scan()
	check(plugin.penguins.crew.size() == 2, "An agent that leaves Nooken leaves the office")
	await capture("atrium-board-penguins")
	# Gather the office: the player arrives in front of the board.
	var problem: String = plugin.gather()
	await create_timer(.3).timeout
	var point: Dictionary = board.gather_point()
	check(problem == "" and game.db.player.distance_to(point.at) < 1.5, "Gather the office brings the player to the board")
	# A desk piece from the Atrium office pack gets a desk screen above it.
	var piece := {"id": "qa_desk", "kind": "shared.atrium-office.desk", "box": AABB(Vector3(-.8, 0., -.4), Vector3(1.6, 1.2, .8)),
		"transform": Transform3D(Basis(), player + side * 3.)}
	board.place_readouts([piece], game.stage)
	var panel: Node = board._floating.get_node_or_null("piece_qa_desk")
	check(board.screens.has("piece_qa_desk") and panel and panel.global_position.y > 1.2
		and board.screens.piece_qa_desk.material.albedo_texture == plugin.source.desk_picture(), "An office desk gets a desk screen above it")
	board.place_readouts([], game.stage)
	check(not board.screens.has("piece_qa_desk"), "The desk screen goes when the desk does")
	# The logo plays once a minute on an empty board.
	plugin.show_on("", {})
	await create_timer(.3).timeout
	var passes: int = board.logo_passes
	board._logo_start = -1.
	board.clock = board._next_logo
	await create_timer(.3).timeout
	check(board.logo_frame >= 0 and board.logo_passes == passes + 1, "The mark plays once a minute")
	check(not db.settings.atrium_board.has("photo"), "Clearing the board forgets its photo")
	await _drops(wall, material)
	game.stage.room_shell.remove_child(scenery)
	await create_timer(SCAN_WAIT).timeout
	check(board.screens.is_empty() and not plugin.penguins.visible, "Leaving the office unbinds the screens and the penguins")
	check(face.material_override == null, "The scenery gets its own material back")
	scenery.free()


## Drag onto the board, as base Nooken drags a pocket photo onto the island (carry_test) and an
## app's window out onto the island (app_drop_test): both go through island.screen_drop.
func _drops(wall: Node3D, material: StandardMaterial3D) -> void:
	var board = plugin.board
	var center: Vector2 = game.stage.camera.unproject_position(wall.global_position)
	# Scenery in front of the board takes the pointer, as a tree takes a carried photo: use an open patch of board.
	var size: Vector2 = (wall.get_node("Face").mesh as QuadMesh).size
	for v in [0., -.3, .3, -.15, .15]:
		for u in [0., -.3, .3, -.15, .15]:
			var at: Vector2 = game.stage.camera.unproject_position(wall.global_transform * Vector3(u * size.x, v * size.y, 0.))
			if not game.stage.pick(at):
				center = at
				break
		if not game.stage.pick(center): break
	check(Rect2(Vector2.ZERO, root.size).has_point(center) and board.screen_at(game.stage.camera, center) == "board"
		and not game.stage.pick(center), "An open patch of the board is under the pointer")
	check(board.screen_at(game.stage.camera, Vector2(4, 4)) == "" and game.screen_drop(Vector2(4, 4), {"window": 0}, false).is_empty(),
		"Away from the board nothing takes a drop")
	print("STEP Drag an app onto the board")
	var hover: Dictionary = game.screen_drop(center, {"window": 0}, false)
	check(hover.get("title") == "Show on Office board" and board.showing() == "", "Over the board, a dragged app offers Show on Office board")
	check(game.screen_drop(center, {"window": 7}, true).has("error") and board.showing() == "", "A window that is not an open app is refused")
	var shown: Dictionary = game.screen_drop(center, {"window": 0}, true)
	check(shown.has("title") and board.showing() == "window" and material.albedo_texture == window_picture, "Dropping an app on the board shows it")
	await create_timer(.4).timeout
	await capture("atrium-board-drop-app")
	print("STEP Drag a photo from the pockets onto the board")
	var photo := await _photo()
	if not photo: return
	if db.parent(photo) != "bag":
		check(not db.change(db.pocket_resize(10)) and not db.transfer(photo, "bag"), "Put a photo in the pockets")
	var carry = game.carry
	var before: Dictionary = db.objects[photo].duplicate(true)
	game.open("bag")
	await create_timer(.5).timeout
	var tile: Control = game.modules.pockets.item_buttons.get(photo)
	check(tile != null, "The photo has a pocket tile")
	if not tile: return
	var start: Vector2 = tile.get_global_rect().get_center()
	await _mouse(start, false, true)
	await _button(start, true)
	for t in [.22, .69, 1.]:
		await _mouse(start.lerp(center, t), true)
	await create_timer(.2).timeout
	check(carry.dragging and carry.preview.get("kind") == "screen" and carry.preview.get("title") == "Show on Office board"
		and not carry.preview.has("error"), "Carrying a photo over the board offers Show on Office board " + str(carry.preview))
	await capture("atrium-board-drop-hover")
	await _button(center, false)
	await create_timer(.5).timeout
	check(board.showing() == "photo" and material.albedo_texture == plugin.source.photo(photo)
		and db.settings.atrium_board.get("photo") == photo, "Releasing the photo shows it on the board and keeps it")
	check(db.objects[photo] == before and db.parent(photo) == "bag", "The photo stays in its pocket; the board only shows it")
	game.close_all()
	await create_timer(.3).timeout
	await capture("atrium-board-drop-photo")
	plugin.show_on("", {})


var _tip := Vector2.ZERO

func _mouse(at: Vector2, down: bool, jump := false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	ev.position = at
	ev.global_position = at
	ev.relative = Vector2.ZERO if jump else at - _tip
	_tip = at
	root.push_input(ev, true)
	await process_frame


func _button(at: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	ev.pressed = down
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)
	await process_frame


## A board placed from the Atrium office pack shows its own picture and opens its page from E
## in the world and from Builder's Details.
func _board_pieces() -> void:
	var folder: String = db.shared_objects.directory.path_join("qa-office")
	DirAccess.make_dir_recursive_absolute(folder)
	var glb := FileAccess.open(folder.path_join("gideon-board.glb"), FileAccess.WRITE)
	glb.store_buffer(FileAccess.get_file_as_bytes("res://qa/fixtures/gideon-board.bin"))
	glb.close()
	var icon := FileAccess.open(folder.path_join("gideon-board.png"), FileAccess.WRITE)
	icon.store_buffer(FileAccess.get_file_as_bytes("res://qa/fixtures/gideon-board-icon.bin"))
	icon.close()
	var manifest := FileAccess.open(folder.path_join("collection.json"), FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"api": 1, "id": "qa-office", "name": "QA office",
		"objects": [{"id": "gideon-board", "name": "Office board", "asset": "gideon-board.glb", "icon": "gideon-board.png"}]}))
	manifest.close()
	game.refresh_shared_objects()
	var kind := "shared.qa-office.gideon-board"
	check(db.catalog.has(kind) and db.build_kind_enabled(kind, db.area), "The board piece is in Builder " + str(db.shared_objects.status("qa-office")))
	if not db.catalog.has(kind): return
	var player: Vector2 = db.player
	var ahead := Vector2(sin(db.heading), cos(db.heading))
	var ids := ["qa_gboard", "qa_gboard2"]
	var placed := 0
	for ring in [4., 6., 8., 10., 12.]:
		for step in 12:
			if placed == 2: break
			var at: Vector2 = player + ahead.rotated(step * TAU / 12.) * ring
			var yaw := atan2(player.x - at.x, player.y - at.y)
			if db.change({"put": [db.create(kind, ids[placed], at, yaw, 0, db.area)]}).is_empty(): placed += 1
	check(placed == 2, "A board can be placed from Builder (%d placed)" % placed)
	await create_timer(SCAN_WAIT).timeout
	print("STEP Two boards placed from Builder")
	game.stage.arrive(db.area, player + ahead * 2.5, db.heading, false)
	await create_timer(.6).timeout
	await capture("atrium-board-mark")
	var board = plugin.board
	var first: Dictionary = board.screens.get("board", {})
	var second: Dictionary = board.screens.get("board@qa_gboard2", {})
	check(first.get("piece", "") == "qa_gboard" and second.get("piece", "") == "qa_gboard2",
		"Each placed board gets its own screen " + str(board.screens.keys()))
	check(plugin.penguins.visible, "A placed board brings the penguins")
	if not first.has("face"): return
	var action: Dictionary = game.plugins.object_action("qa_gboard")
	check(str(action.get("world_label", "")).begins_with("Office board") and action.get("page") == Plugin.PAGE, "E at a placed board offers the board")
	game.close_all()
	print("STEP E at a placed board opens its page")
	game.use("qa_gboard")
	await process_frame
	check(game.mode == Plugin.PAGE and game.args.get("id") == "qa_gboard", "E opens the board's page")
	if await _press("BoardWindow_0"):
		check(board.showing("board") == "window" and board.showing("board@qa_gboard2") == "", "The app goes on that board only")
	game.close_all()
	var photo := await _photo()
	game.open("item", {"id": "qa_gboard2"})
	await process_frame
	var details: Button = null
	for button: Button in game.ui.overlay.find_children("*", "Button", true, false):
		if button.text.strip_edges() == "Office board": details = button
	check(details != null, "Builder's Details for a placed board offers Office board")
	if details and photo:
		details.pressed.emit()
		for i in 60:
			if game.mode == Plugin.PAGE: break
			await create_timer(.1).timeout
		await process_frame
		if await _press("BoardPhoto_" + photo.validate_node_name()):
			check(board.showing("board@qa_gboard2") == "photo" and db.settings.atrium_board_pieces.get("qa_gboard2", {}).get("photo") == photo,
				"The page from Details frames a photo on that board and keeps it")
	game.close_all()
	game.stage.arrive(db.area, player + ahead * 2.5, db.heading, false)
	await create_timer(.6).timeout
	await capture("atrium-board-placed")
	db.change({"remove": ["qa_gboard2"]})
	await create_timer(SCAN_WAIT).timeout
	check(not board.screens.has("board@qa_gboard2") and board.screens.has("board"), "Removing a board drops its screen")
	db.change({"remove": ["qa_gboard"]})
	await create_timer(SCAN_WAIT).timeout
	check(board.screens.is_empty(), "With no board left, nothing is painted")



## On a display the engine can hang in its own teardown after the result is printed; end the
## process then (the runners read 137 after "QA checks" as a clean finish). Headless quits normally.
func done():
	if DisplayServer.get_name() == "headless":
		await super()
		return
	print("QA checks ", checks, " issues ", failures)
	game.quittable = true
	await game.shutdown()
	OS.kill(OS.get_process_id())
