extends "res://qa/ui_test.gd"
## The real Atrium place with its Builder pack: drag an app and a photo onto the office
## board, the Lounge projector and the Studio display, the way base Nooken drags a pocket
## photo onto the island (carry_test) and an app's window out of a computer (app_drop_test).
##
## Set ATRIUM_PLACE_ZIP and ATRIUM_PACK_ZIP to the Atrium place plugin and its Builder
## collections. Headless QA has no compositor, so one open app is a stand-in picture.

const Plugin := preload("res://plugins/bundled/atrium_gideon/atrium_gideon.gd")
const Board := preload("res://plugins/bundled/atrium_gideon/board.gd")
const ATRIUM := "gideon.atrium-island"
const SCAN_WAIT := 2.4
## A stand-in compositor slot for the office plugin's screens, which read Nooken's window feeds.
const WINDOW := 41

var plugin
var window_picture: ImageTexture
var _tip := Vector2.ZERO



func _init() -> void:
	plugins_on = GIDEON_BAY_PLUGINS

func exercise():
	root.size = Vector2i(1600, 1000)
	await boot()
	game.force_input = true
	game.close_all()
	plugin = game.plugins._active.get(Plugin.ID, {}).get("node")
	check(plugin != null, "The Atrium board plugin is on")
	if not plugin or not _install():
		await done()
		return
	var image := Image.create(1600, 900, false, Image.FORMAT_RGBA8)
	image.fill(Color("#3c78d8"))
	for y in range(0, 900, 90): image.fill_rect(Rect2i(0, y, 1600, 30), Color("#f4f1e8"))
	# Asymmetric corners, to prove the board reads the right way round from the front.
	image.fill_rect(Rect2i(0, 0, 400, 450), Color(1, 0, 0))
	image.fill_rect(Rect2i(1200, 0, 400, 450), Color(0, 1, 0))
	window_picture = ImageTexture.create_from_image(image)
	plugin.source.window_source = func() -> Array: return [{"id": "qa-window", "name": "Browser · Screen 1", "texture": window_picture, "slot": 0}]
	print("STEP Go to the Atrium office")
	check(plugin.gather() == "", "Gather the office travels to the Atrium")
	for i in 120:
		if plugin.board.screens.has("board") and db.area.contains("atrium"): break
		await create_timer(.25).timeout
	await create_timer(SCAN_WAIT).timeout
	plugin.gather()
	await create_timer(1.).timeout
	var board = plugin.board
	check(board.screens.has("board"), "The Atrium's own back-wall board is a screen " + str(board.screens.keys()))
	if not board.screens.has("board"):
		await capture("atrium-place-missing")
		await done()
		return
	_face_board()
	await create_timer(.8).timeout
	await capture("atrium-place-board")
	var center := _centre("board")
	check(board.screen_at(game.stage.camera, center) == "board", "The board is under its own centre on screen " + str(center))
	print("STEP Drag an app onto the office board")
	check(game.screen_drop(center, {"window": 0}, false).get("title") == "Show on Office board", "Over the board, a dragged app offers Show on Office board")
	game.screen_drop(center, {"window": 0}, true)
	check(board.showing("board") == "window", "Dropping an app shows it on the office board")
	var face: MeshInstance3D = board.screens.board.face
	var upright: bool = Board.upright_uv(face)
	check((board.screens.board.material.uv1_scale.y > 0.) == upright,
		"Pictures are turned the right way up for the board's own UVs (top-down UVs: %s)" % upright)
	await create_timer(1.).timeout
	await _reads_right_way_round("board")
	await capture("atrium-place-board-app")
	print("STEP Drag a photo from the pockets onto the office board")
	if await _drag_photo(center, "Show on Office board"):
		check(board.showing("board") == "photo", "Dropping a photo shows it on the office board")
	await create_timer(1.).timeout
	await capture("atrium-place-board-photo")
	print("STEP Place a Lounge projector and a Studio display from Builder")
	# These two belong to the Atrium office plugin; it answers the same drop hook.
	var office = game.plugins._active.get("puffin.atrium_office", {}).get("node")
	check(office != null, "The Atrium office plugin is on")
	var placed := _place_displays()
	await create_timer(1.).timeout
	if office and placed.size() == 2:
		game.feeds.clients[WINDOW] = {"title": "Browser", "state": "live", "suspended": true}
		game.feeds.images[WINDOW] = window_picture
		_face_piece(placed[0])
		await create_timer(.8).timeout
		await capture("atrium-place-displays")
		print("STEP Drag an app onto the Lounge projector")
		var spot := _piece_spot(placed[0])
		check(game.screen_drop(spot, {"window": WINDOW}, false).get("title") == "Show on Lounge projector", "Over the projector, a dragged app offers it")
		game.screen_drop(spot, {"window": WINDOW}, true)
		await create_timer(.4).timeout
		check(office.screen_display(placed[0]).get("slot") == WINDOW, "Dropping an app shows it on the projector")
		await create_timer(1.).timeout
		await capture("atrium-place-projector-app")
		print("STEP Drag a photo onto the Studio display")
		_face_piece(placed[1])
		await create_timer(.8).timeout
		if await _drag_photo(_piece_spot(placed[1]), "Show on Studio display"):
			check(office.screen_display(placed[1]).get("show", {}).has("photo"), "Dropping a photo shows it on the Studio display")
		await create_timer(1.).timeout
		await capture("atrium-place-display-photo")
		game.feeds.clients.erase(WINDOW)
		game.feeds.images.erase(WINDOW)
	await done()


## Install the Atrium place plugin and unpack its Builder collections, as place_load_test does.
func _install() -> bool:
	var place_zip := OS.get_environment("ATRIUM_PLACE_ZIP")
	var pack_zip := OS.get_environment("ATRIUM_PACK_ZIP")
	check(not place_zip.is_empty() and not pack_zip.is_empty(), "ATRIUM_PLACE_ZIP and ATRIUM_PACK_ZIP are set")
	if place_zip.is_empty() or pack_zip.is_empty(): return false
	var problem: String = game.plugins.install_package(place_zip)
	problem = problem if problem else game.plugins.set_enabled(ATRIUM, true)
	check(problem.is_empty(), "Install the Atrium place " + problem)
	var reader := ZIPReader.new()
	check(reader.open(pack_zip) == OK, "Open the Atrium Builder collections")
	for name: String in reader.get_files():
		var target: String = db.shared_objects.directory.path_join(name)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(target)
			continue
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var out := FileAccess.open(target, FileAccess.WRITE)
		out.store_buffer(reader.read_file(name))
		out.close()
	reader.close()
	game.refresh_shared_objects()
	return problem.is_empty()


## Stand back from the board and look straight at it.
func _face_board() -> void:
	_face(plugin.board.screens.board.face, 6.5)


func _face(face: MeshInstance3D, distance: float) -> void:
	var box := face.get_aabb()
	var middle: Vector3 = face.global_transform * box.get_center()
	var normal: Vector3 = face.global_transform.basis.z.normalized()
	if plugin.board.screens.get("board", {}).get("face") == face: normal = plugin.board.board_normal()
	elif normal.dot(game.stage.player.global_position - middle) < 0.: normal = -normal
	normal.y = 0.
	normal = normal.normalized()
	_stand(middle, normal, distance)


## Stand `distance` out from `middle` along `normal` and turn the camera to put `middle` nearest
## the centre of the screen. Returns how far off centre it is (INF when behind the camera).
func _stand(middle: Vector3, normal: Vector3, distance: float, id := "") -> float:
	var at := middle + normal * distance
	game.stage.arrive(db.area, Vector2(at.x, at.z), atan2(-normal.x, -normal.z), false)
	game.stage.pitch = 14.
	var best := INF
	var keep: float = game.stage.orbit
	for turn in 16:
		game.stage.orbit = turn * TAU / 16.
		game.stage.snap_view()
		var camera: Camera3D = game.stage.camera
		# Only views from the front: a camera behind the board sees its back through the wall.
		if camera.is_position_behind(middle) or (camera.global_position - middle).dot(normal) <= 0.: continue
		var spot := camera.unproject_position(middle)
		var off := spot.distance_to(root.get_visible_rect().size * .5) + (5000. if id and game.stage.pick(spot) != id else 0.)
		if off < best:
			best = off
			keep = game.stage.orbit
	game.stage.orbit = keep
	game.stage.snap_view()
	return best

## Sample the rendered frame near the face's top-left and top-right corners: the stand-in
## app is red at its top left and green at its top right, so a flipped or mirrored face shows.
func _reads_right_way_round(id: String) -> void:
	var face: MeshInstance3D = plugin.board.screens[id].face
	var box := face.get_aabb()
	var rect := Rect2()
	for i in 8:
		var at: Vector2 = game.stage.camera.unproject_position(face.global_transform * box.get_endpoint(i))
		rect = Rect2(at, Vector2.ZERO) if not i else rect.expand(at)
	# A near board runs off the screen: sample the part that shows.
	rect = rect.intersection(root.get_visible_rect())
	# The shown app's texture can take a few frames to arrive: give it up to 3 s.
	var left := Color.BLACK
	var right := Color.BLACK
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var scale := Vector2(frame.get_size()) / root.get_visible_rect().size
		left = frame.get_pixelv(Vector2i((rect.position + rect.size * Vector2(.1, .3)) * scale))
		right = frame.get_pixelv(Vector2i((rect.position + rect.size * Vector2(.9, .3)) * scale))
		if left.r - left.g > .25 and right.g - right.r > .25: break
	check(left.r - left.g > .25 and right.g - right.r > .25,
		"The %s reads the right way round from the front (top left %s, top right %s)" % [id, left.to_html(false), right.to_html(false)])


## Stand back from a placed piece, facing it.
func _face_piece(id: String) -> void:
	var item: Dictionary = db.objects[id]
	var yaw := float(item.get("yaw", 0.))
	var front := Vector3(sin(yaw), 0., cos(yaw))
	var middle: Vector3 = game.stage.boxes[id].center
	var best := INF
	var keep := front
	# The model's front is one of its four sides: stand where the pointer meets it best.
	for turn in 4:
		var side := front.rotated(Vector3.UP, turn * PI / 2.)
		var off := _stand(middle, side, 4.5, id)
		if off < best:
			best = off
			keep = side
	_stand(middle, keep, 4.5, id)


## Where on screen a placed piece takes a drop.
func _piece_spot(id: String) -> Vector2:
	return game.stage.camera.unproject_position(game.stage.boxes[id].center)


func _centre(id: String) -> Vector2:
	var face: MeshInstance3D = plugin.board.screens[id].face
	return game.stage.camera.unproject_position(face.global_transform * face.get_aabb().get_center())


## Place one Lounge projector and one Studio display beside where the player stands.
func _place_displays() -> Array:
	var placed := []
	var player: Vector2 = db.player
	var ahead := Vector2(sin(db.heading), cos(db.heading))
	for pair in [["shared.atrium-office.projector", "qa_projector"], ["shared.atrium-office.monitor", "qa_monitor"]]:
		check(db.catalog.has(pair[0]), "The Atrium pack offers " + pair[0])
		if not db.catalog.has(pair[0]): continue
		var done_here := false
		for ring in [3., 4., 5., 6., 7.]:
			for step in [2, -2, 3, -3, 1, -1, 4, -4, 5, -5, 6]:
				if done_here: break
				var at: Vector2 = player + ahead.rotated(step * .35) * ring
				var yaw := atan2(player.x - at.x, player.y - at.y)
				done_here = db.change({"put": [db.create(pair[0], pair[1], at, yaw, 0, db.area)]}).is_empty()
		check(done_here, "Place " + pair[0])
		if done_here: placed.append(pair[1])
	return placed


## Drag a photo's pocket tile to a point, as carry_test does, and release it there.
func _drag_photo(target: Vector2, title: String) -> bool:
	var photo := ""
	for item: Dictionary in db.objects.values():
		if item.get("kind") == "photo" and item.get("asset") and plugin.source.photo(item.id):
			photo = item.id
			break
	check(photo != "", "The island has a photo")
	if not photo: return false
	if db.parent(photo) != "bag":
		check(not db.change(db.pocket_resize(10)) and not db.transfer(photo, "bag"), "Put the photo in the pockets")
	game.open("bag")
	await create_timer(.6).timeout
	var tile: Control = game.modules.pockets.item_buttons.get(photo)
	check(tile != null, "The photo has a pocket tile")
	if not tile: return false
	var start: Vector2 = tile.get_global_rect().get_center()
	await _mouse(start, false, true)
	await _button(start, true)
	for t in [.15, .35, .55, .75, .9, 1.]:
		await _mouse(start.lerp(target, t), true)
		await create_timer(.08).timeout
	await create_timer(.3).timeout
	var carry = game.carry
	check(carry.dragging and carry.preview.get("kind") == "screen" and carry.preview.get("title") == title,
		"Carrying the photo over it offers " + title + " " + str(carry.preview))
	await capture("atrium-place-drag-" + title.get_slice(" ", 2).to_lower())
	await _button(target, false)
	await create_timer(.5).timeout
	game.close_all()
	check(db.parent(photo) == "bag", "The photo stays in its pocket")
	return true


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
