extends "res://qa/ui_test.gd"
## Windows in the world without the headset, and boards that move them instead of copying:
## drop a window into the world, drag it onto the office board and off again, drag a VR-mode
## screen onto the board, then restart on the same profile. Every step counts the window's
## places in the world (its own frame, a board, a display): always exactly one.
##
## Headless QA has no compositor: two open apps are stand-in feeds in compositor slots,
## as atrium_office_test does, and the Atrium is a stand-in wall board, as atrium_board_test does.

const Apps := preload("res://desktop/linux_apps.gd")
const Plugin := preload("res://plugins/bundled/atrium_gideon/atrium_gideon.gd")
const SCAN_WAIT := 2.4
const KINDS := ["editor", "firefox"]

var plugin
var dir := ""
var pictures: Array[ImageTexture] = []
var slots: Array[int] = []
var wall: Node3D


func exercise():
	root.size = Vector2i(1280, 800)
	# The Gideon Bay plugins start off on a fresh profile.
	plugins_on = GIDEON_BAY_PLUGINS
	dir = profile_root().path_join("window-drop-" + str(Time.get_ticks_usec()))
	await boot(dir)
	game.force_input = true
	game.close_all()
	plugin = game.plugins._active.get(Plugin.ID, {}).get("node")
	check(plugin != null and game.monitors.workspace != null, "The Atrium board plugin and the desktop are on")
	if not plugin or not game.monitors.workspace:
		await done()
		return
	for colour in [Color("#3c78d8"), Color("#d8783c")]:
		var image := Image.create(1600, 900, false, Image.FORMAT_RGBA8)
		# A stand-in app: a title bar and a few lines of text.
		image.fill(colour)
		image.fill_rect(Rect2i(0, 0, 1600, 90), Color("#f4f1e8"))
		image.fill_rect(Rect2i(80, 180, 900, 70), Color("#f4f1e8"))
		for y in range(320, 820, 90): image.fill_rect(Rect2i(80, y, 1100 + (y % 270), 40), colour.lightened(.45))
		pictures.append(ImageTexture.create_from_image(image))
	_open_apps()
	await _place_board()
	await _drop_in()
	await _onto_board()
	await _off_board()
	await _visor_screen()
	await _restart()
	await done()


## Two stand-in open apps, each in its own compositor slot, as the desktop binds them.
func _open_apps() -> void:
	var desk = game.monitors
	# Places are only kept for installed apps, and this machine may have neither stand-in.
	Apps.update(Apps._installed.values(), Apps._shortcut_icons, KINDS, Apps.default_browser)
	slots.clear()
	for i in KINDS.size():
		var id: int = desk.add_screen()
		game.feeds.clients[id] = {"kind": KINDS[i], "state": "live", "token": "qa-drop-%d" % i, "instance": 0,
			"computer": desk.workspace.computer, "title": "QA app %d" % (i + 1), "width": 1600, "height": 900}
		game.feeds.images[id] = pictures[i]
		desk.workspace.pages.bind(id, desk.workspace.computer)
		desk.workspace.places.bind(id)
		desk.screens[id].present(game.feeds.info(id), pictures[i])
		slots.append(id)
	var space = desk.workspace
	plugin.source.window_source = func() -> Array:
		var rows := []
		for i in slots.size():
			var info: Dictionary = game.feeds.info(slots[i])
			if info.is_empty(): continue
			rows.append({"id": "qa-row-%d" % i, "name": "QA app %d · Screen %d" % [i + 1, slots[i] + 1],
				"texture": pictures[i], "slot": slots[i], "app": str(space.sessions.profile_id(info))})
		return rows
	var why := "computer=%s page=%d/%d belongs=%s" % [space.computer, space.pages.number(slots[0]), space.pages.current(),
		space.belongs(game.feeds.info(slots[0]), space.computer)]
	check(desk.assigned(slots[0]) and desk.assigned(slots[1]), "Two open apps are on this desk " + why)
	check(not desk.screens[slots[0]].visible and not desk.wearing_visor(), "Without the headset an open app has no screen in the world")


## A stand-in Atrium wall board where the camera looks.
func _place_board() -> void:
	var player: Vector3 = game.stage.player.global_position
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	forward = forward.normalized() if forward.length() > .01 else Vector3.FORWARD
	var scenery := Node3D.new()
	scenery.name = "FakeAtrium"
	wall = Node3D.new()
	wall.name = "Screen_board"
	wall.position = player + forward * 10. + Vector3.UP * 2.3
	wall.rotation.y = atan2(forward.x, forward.z) + PI
	var face := MeshInstance3D.new()
	face.name = "Face"
	var quad := QuadMesh.new()
	quad.size = Vector2(8.03, 3.84)
	face.mesh = quad
	wall.add_child(face)
	scenery.add_child(wall)
	game.stage.room_shell.add_child(scenery)
	# A lower view, so the board and the ground in front of it are both in the picture.
	game.stage.pitch = 18.
	game.stage.snap_view()
	await create_timer(SCAN_WAIT).timeout
	check(plugin.board.screens.has("board"), "The stand-in office board is bound")


## Where a window is in the world: its own frame, a board, a placed display. Counted, not assumed.
func places(i: int) -> Array:
	var found := []
	var slot := slots[i]
	var screen = game.monitors.screens.get(slot)
	if screen and screen.visible: found.append("frame")
	var board = plugin.board
	for id: String in board.screens:
		if board.shows.get(id, {}).get("window") == "qa-row-%d" % i and board.screens[id].picture: found.append("board:" + id)
	var office = game.plugins._active.get("puffin.atrium_office", {}).get("node")
	if office:
		for id: String in office.screens:
			if int(office.screens[id].slot) == slot: found.append("display:" + id)
	return found


## Pictures only where something draws: a headless run has no frames to read.
func shot(tag: String) -> void:
	if DisplayServer.get_name() != "headless": await capture(tag)


## A patch of ground near the player with nothing between the camera and a screen standing
## there, at least 4 m from `avoid`.
func open_foot(avoid: Vector3) -> Vector3:
	var player: Vector3 = game.stage.player.global_position
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	forward = forward.normalized()
	var side := forward.cross(Vector3.UP)
	for along in [5., 4., 6., 3.]:
		for across in [-3., 3., -1.5, 1.5, 0., -4.5, 4.5]:
			var foot: Vector3 = player + forward * along + side * across
			if avoid.is_finite() and Vector2(foot.x - avoid.x, foot.z - avoid.z).length() < 4.: continue
			var points := [foot + Vector3.UP * .6, foot + Vector3.UP * 1.3, foot + Vector3.UP * 2.]
			if points.all(func(p): return not game.stage.pick(game.stage.camera.unproject_position(p))): return foot
	print("NOTE no open patch of ground found; using the spot ahead")
	return player + forward * 5.


func _settle() -> void:
	# WINDOW_DROP_PACE adds seconds per step, so a recording can be watched.
	await create_timer(.7 + float(OS.get_environment("WINDOW_DROP_PACE"))).timeout


func _board_spot() -> Vector2:
	var size: Vector2 = (wall.get_node("Face").mesh as QuadMesh).size
	var spot: Vector2 = game.stage.camera.unproject_position(wall.global_position)
	for v in [0., -.2, .2]:
		for u in [0., -.3, .3]:
			var at: Vector2 = game.stage.camera.unproject_position(wall.global_transform * Vector3(u * size.x, v * size.y, 0.))
			if not game.stage.pick(at) and plugin.board.screen_at(game.stage.camera, at) == "board": return at
	return spot


## A pointer drag through the island's own input, as a player's mouse.
func drag(from: Vector2, to: Vector2, shift := false) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = from
	motion.global_position = from
	root.push_input(motion, true)
	await process_frame
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = from
	down.global_position = from
	root.push_input(down, true)
	await process_frame
	for i in range(1, 13):
		var step := InputEventMouseMotion.new()
		step.position = from.lerp(to, i / 12.)
		step.global_position = step.position
		step.button_mask = MOUSE_BUTTON_MASK_LEFT
		step.shift_pressed = shift
		root.push_input(step, true)
		await process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = to
	up.global_position = to
	up.shift_pressed = shift
	root.push_input(up, true)
	await process_frame


func _drop_in() -> void:
	print("STEP Drop an app window into the world, no headset")
	var desk = game.monitors
	var player: Vector3 = game.stage.player.global_position
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	forward = forward.normalized()
	var side := forward.cross(Vector3.UP)
	var ground: Vector2 = game.stage.camera.unproject_position(open_foot(Vector3.INF))
	check(desk.drop_in_world(slots[0], ground), "The window drops into the world")
	await _settle()
	var screen = desk.screens[slots[0]]
	check(not desk.wearing_visor() and screen.dropped and screen.visible, "It stands in the world without the headset")
	check(places(0) == ["frame"], "Exactly one live screen for it " + str(places(0)))
	var flat := Vector2(screen.global_position.x - player.x, screen.global_position.z - player.z)
	check(flat.length() > 2. and flat.length() < 9., "It stands where it was dropped (%.1f m away)" % flat.length())
	var place: Dictionary = db.settings.get("window_places", {}).get(desk.workspace.sessions.profile_id(game.feeds.info(slots[0])), {})
	check(place.get("dropped") == true and place.has("pose"), "Its place is saved, dropped in the world")
	check(not desk.screens[slots[1]].visible, "The other app stays on the desk")
	await shot("window-drop-standing")


func _onto_board() -> void:
	print("STEP Drag the standing window onto the office board: it moves, no copy")
	var desk = game.monitors
	var screen = desk.screens[slots[0]]
	var pose: Transform3D = screen.global_transform
	var from: Vector2 = game.stage.camera.unproject_position(screen.global_position)
	var camera: Camera3D = game.stage.camera
	var direct: Dictionary = screen.ray(camera.project_ray_origin(from), camera.project_ray_normal(from), false, true)
	check(desk.ray_at(from).get("id", -1) == slots[0], "The pointer is on the standing window (direct %s, prop %s, visible %s, in_world %s)"
		% [direct.get("distance", -1), game.stage.pick(from), screen.visible, desk.in_world()])
	var target := _board_spot()
	check(game.screen_drop(target, {"window": slots[0]}, false).get("title") == "Show on Office board", "Over the board it offers Show on Office board")
	await drag(from, target)
	await _settle()
	check(plugin.board.showing("board") == "window", "The board shows the window")
	check(places(0) == ["board:board"], "Exactly one window: on the board, no frame left in the world " + str(places(0)))
	check(screen.hosted == "Office board" and not screen.visible, "Its own frame is gone while the board shows it")
	check(screen.global_transform.is_equal_approx(pose), "It remembers where it stood")
	await shot("window-drop-on-board")


func _off_board() -> void:
	print("STEP Drag it off the board: a standing screen again")
	var desk = game.monitors
	var screen = desk.screens[slots[0]]
	var from := _board_spot()
	var player: Vector3 = game.stage.player.global_position
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	var side := forward.normalized().cross(Vector3.UP)
	var to: Vector2 = game.stage.camera.unproject_position(open_foot(screen.global_position) + Vector3.UP * 1.2)
	check(game.screen_drop(from, {"lift": true}, false).get("window") == slots[0], "The board offers its window to drag off")
	await drag(from, to)
	await _settle()
	check(plugin.board.showing("board") == "", "The board is empty again")
	check(places(0) == ["frame"], "Exactly one window: a standing screen " + str(places(0)))
	check(screen.dropped and screen.hosted == "", "It stands in the world, dropped")
	var place: Dictionary = db.settings.get("window_places", {}).get(desk.workspace.sessions.profile_id(game.feeds.info(slots[0])), {})
	var pose: Array = place.get("pose", [])
	check(pose.size() == 12 and Vector3(pose[0], pose[1], pose[2]).distance_to(screen.global_position) < .01, "Its new spot is saved")
	await shot("window-drop-off-board")


func _visor_screen() -> void:
	print("STEP A VR-mode screen dropped on the board moves, no copy")
	var desk = game.monitors
	if not desk.spatial_available():
		check(false, "The VR headset is available for this step")
		return
	var orbit: float = game.stage.orbit
	var pitch: float = game.stage.pitch
	desk.set_spatial_view(true)
	await _settle()
	var screen = desk.screens[slots[1]]
	if not screen.visible:
		desk.show_in_world(slots[1])
		await _settle()
	# Putting the headset on frames its screens; look at the board again, the VR screen beside it.
	game.stage.orbit = orbit
	game.stage.pitch = pitch
	game.stage.snap_view()
	var player: Vector3 = game.stage.player.global_position
	var forward: Vector3 = -game.stage.camera.global_transform.basis.z
	forward.y = 0.
	forward = forward.normalized()
	var spot: Vector3 = open_foot(desk.screens[slots[0]].global_position) + Vector3.UP * 1.6
	screen.global_transform = Transform3D(Basis.looking_at(forward).scaled(screen.global_transform.basis.get_scale()), spot)
	await _settle()
	check(desk.wearing_visor() and screen.visible and not screen.dropped, "With the headset, the second app is a VR screen")
	check(places(1) == ["frame"], "One VR screen " + str(places(1)))
	var from: Vector2 = game.stage.camera.unproject_position(screen.global_position)
	var hit: Dictionary = desk.ray_at(from)
	check(hit.get("id", -1) == slots[1], "The pointer is on the VR screen " + str(hit.get("id", -1)))
	var target := _board_spot()
	var offer: Dictionary = game.screen_drop(target, {"window": slots[1]}, false)
	await drag(from, target)
	await _settle()
	check(places(1) == ["board:board"], "The VR screen moved onto the board, no copy %s (offer %s, busy %s, mode %s, hosted '%s', at %s)"
		% [places(1), offer, desk.spatial.busy(), desk.mode, screen.hosted, game.stage.camera.unproject_position(screen.global_position)])
	check(places(0) == ["frame"], "The first window still stands on its own " + str(places(0)))
	await shot("window-drop-vr-on-board")
	desk.set_spatial_view(false)
	await _settle()
	check(places(1) == ["board:board"] and places(0) == ["frame"], "Taking the headset off changes neither")


func _restart() -> void:
	print("STEP Restart on the same profile")
	var desk = game.monitors
	var standing: Vector3 = desk.screens[slots[0]].global_position
	await game.shutdown()
	game.queue_free()
	# The fixture also retains the database, which owns the native save lock.
	db = null
	await process_frame
	await process_frame
	await boot(dir)
	game.force_input = true
	game.close_all()
	plugin = game.plugins._active.get(Plugin.ID, {}).get("node")
	_open_apps()
	await _place_board()
	await _settle()
	desk = game.monitors
	var screen = desk.screens[slots[0]]
	check(screen.dropped and screen.visible and screen.global_position.distance_to(standing) < .05,
		"After a restart the dropped window stands where it was, no headset")
	check(places(0) == ["frame"], "Still one screen for it " + str(places(0)))
	check(plugin.board.showing("board") == "window" and places(1) == ["board:board"], "The board still shows its app " + str(places(1)))
	check(not desk.screens[slots[1]].visible, "That app has no second frame in the world")
	await shot("window-drop-after-restart")
	for id in slots:
		game.feeds.clients.erase(id)
		game.feeds.images.erase(id)
