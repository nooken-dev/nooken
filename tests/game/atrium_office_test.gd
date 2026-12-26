extends "res://qa/ui_test.gd"
## The Atrium office and lounge pieces, used as a player would: place each one, walk up to it,
## see the E prompt, press E and check what happens. Each piece works like the base Nooken piece
## it stands for: desks sit you down at the computer, consoles are computers, the boards are the
## Research board, the archive is the cabinet, the screens show an app window or a photo, the sofa
## and meeting table seat you and plants keep Builder's Details. No Gideon, no network.
## Set OFFICE_PACK to an unpacked builder pack (atrium-office/, atrium-lounge/) to use the real models,
## and OFFICE_PLACE_ZIP to the Atrium place package to play inside the Atrium itself.

const Office := preload("res://plugins/bundled/atrium_office.gd")
const Driving := preload("res://world/driving.gd")
const SharedObjects := preload("res://features/objects/shared_objects.gd")
## The pack's model sizes (metres), so the stand-in boxes match the real pieces.
const SIZES := {
	"atrium-office": {"desk": Vector3(2.54, 1.54, 1.55), "research": Vector3(2.21, 1.54, 1.55),
		"hiring": Vector3(2.00, 1.54, 1.55), "shelf": Vector3(1.90, 2.18, .51), "phone": Vector3(1.38, 1.31, .74),
		"mail": Vector3(1.82, 2.01, .74), "dispatch": Vector3(2.44, 1.94, .74), "review": Vector3(1.94, 2.03, .74),
		"market": Vector3(1.94, 2.03, .74), "controls": Vector3(1.94, 2.03, .74), "filing": Vector3(2.41, 2.02, .78),
		"projector": Vector3(3.08, 2.55, .64), "monitor": Vector3(2.59, 2.30, .64), "board": Vector3(2.44, 2.23, .56),
		"wall": Vector3(2.54, 2.24, .57)},
	"atrium-lounge": {"sofa": Vector3(2.68, .95, .85), "calendar": Vector3(1.51, 1.11, 1.52),
		"canopy": Vector3(3.71, 3.35, 3.52), "plant": Vector3(.70, 1.46, .76), "pot": Vector3(.57, 1.10, .59),
		"blooms": Vector3(1.55, .73, .49), "piano": Vector3(1.94, 1.40, 1.25)},
}
const NAMES := {"desk": "Morning briefing", "research": "Research desk", "hiring": "Agent desk", "shelf": "Skills library",
	"phone": "Switchboard", "mail": "Mailroom", "dispatch": "Dispatch line", "review": "Review bench",
	"market": "Campaign console", "controls": "Control room", "filing": "Document archive", "projector": "Lounge projector",
	"monitor": "Studio display", "board": "Output gallery", "wall": "Task board", "sofa": "Meeting lounge",
	"calendar": "Meeting table", "canopy": "Atrium tree", "plant": "Planter", "pot": "Plant", "blooms": "Flower box",
	"piano": "Upright piano"}
## What each piece does, as the base Nooken piece it stands for: the page E opens.
const DESKS := ["desk", "research", "hiring"]
const CONSOLES := ["dispatch", "review", "market", "controls"]
const OPENS := {"wall": ["Research board", "board"], "board": ["Research board", "board"], "filing": ["Island archive", "archive"],
	"shelf": ["Apps", "quick_find"], "phone": ["Connections", "connections"], "mail": ["Deliveries", "bag"]}
const WINDOW := 41
const PLACE := "gideon.atrium-island"

var plugin
var stage



func _init() -> void:
	plugins_on = GIDEON_BAY_PLUGINS

func step(words: String) -> void:
	print("STEP ", words)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(test: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.)
	while Time.get_ticks_msec() < deadline:
		if test.call(): return true
		await process_frame
	return test.call()


func _hold(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)


func _glb(path: String, box: Vector3) -> void:
	var x := box.x * .5
	var z := box.z * .5
	var points := PackedFloat32Array([-x, 0., -z, x, 0., -z, x, box.y, z, -x, 0., -z, x, box.y, z, -x, box.y, z])
	var triangles := points.to_byte_array()
	var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
		"nodes": [{"mesh": 0}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
		"buffers": [{"byteLength": triangles.size()}],
		"bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": triangles.size(), "target": 34962}],
		"accessors": [{"bufferView": 0, "componentType": 5126, "count": 6, "type": "VEC3",
			"min": [-x, 0., -z], "max": [x, box.y, z]}]}
	var json := JSON.stringify(description).to_utf8_buffer()
	while json.size() % 4: json.append(32)
	var glb := PackedByteArray()
	glb.resize(20)
	glb.encode_u32(0, 0x46546c67)
	glb.encode_u32(4, 2)
	glb.encode_u32(8, 28 + json.size() + triangles.size())
	glb.encode_u32(12, json.size())
	glb.encode_u32(16, 0x4e4f534a)
	glb.append_array(json)
	var bin_header := glb.size()
	glb.resize(bin_header + 8)
	glb.encode_u32(bin_header, triangles.size())
	glb.encode_u32(bin_header + 4, 0x004e4942)
	glb.append_array(triangles)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(glb)
	file.close()


## Install both collections: the real pack when OFFICE_PACK names one, else stand-in boxes.
func _kits() -> bool:
	var pack := OS.get_environment("OFFICE_PACK")
	for collection: String in SIZES:
		var folder: String = db.shared_objects.directory.path_join(collection)
		DirAccess.make_dir_recursive_absolute(folder)
		var source := pack.path_join(collection) if pack else ""
		if source and DirAccess.dir_exists_absolute(source):
			for file: String in DirAccess.get_files_at(source):
				var data := FileAccess.get_file_as_bytes(source.path_join(file))
				if file == "collection.json" and not OS.get_environment("OFFICE_PLACE_ZIP"):
					# Placed anywhere: drop the place so Builder offers it here too.
					var manifest: Dictionary = JSON.parse_string(data.get_string_from_utf8())
					manifest.erase("place")
					data = JSON.stringify(manifest).to_utf8_buffer()
				var out := FileAccess.open(folder.path_join(file), FileAccess.WRITE)
				out.store_buffer(data)
				out.close()
			continue
		var objects := []
		for piece: String in SIZES[collection]:
			_glb(folder.path_join(piece + ".glb"), SIZES[collection][piece])
			objects.append({"id": piece, "name": NAMES[piece], "asset": piece + ".glb"})
		var file := FileAccess.open(folder.path_join("collection.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"api": 1, "id": collection, "name": collection.capitalize(), "objects": objects}))
		file.close()
	game.refresh_shared_objects()
	var ok := true
	for collection: String in SIZES:
		for piece: String in SIZES[collection]:
			ok = ok and db.catalog.has(SharedObjects.PREFIX + collection + "." + piece)
	check(ok, "Both Atrium collections load into Builder (real pack: %s)" % ("yes" if pack else "no"))
	return ok


func _collection(piece: String) -> String:
	return "atrium-lounge" if SIZES["atrium-lounge"].has(piece) else "atrium-office"


## Place one piece on clear ground near the player, facing +Z.
func _put(piece: String) -> Dictionary:
	var size: Vector3 = SIZES[_collection(piece)][piece]
	var scout := Driving.new()
	scout.size = Vector2(size.x + 1.6, size.z + 3.4)
	var origin: Vector2 = db.player
	for ring in range(3, 40):
		for index in 24:
			var at: Vector2 = origin + Vector2.DOWN.rotated(index * TAU / 24) * ring
			if not scout.clear(stage, at, 0.): continue
			var item: Dictionary = db.create(SharedObjects.PREFIX + _collection(piece) + "." + piece, "qa_" + piece, at, 0.)
			if db.change({"put": [item]}).is_empty():
				await process_frame
				await process_frame
				return db.objects[item.id]
	return {}


## Stand a few steps out in front of a piece and walk up to it with W until it is in focus.
func _walk_up(item: Dictionary, piece: String) -> bool:
	var size: Vector3 = SIZES[_collection(piece)][piece]
	stage.arrive(db.area, Vector2(item.x, item.z + size.z * .5 + 2.6), PI, false)
	# Rest the pointer on the top bar, as a player walking with the keys might, so it points at nothing in the world.
	var rest := InputEventMouseMotion.new()
	rest.position = _rest_spot()
	rest.global_position = rest.position
	root.push_input(rest, true)
	await _wait(.5)
	_hold(KEY_W, true)
	await _until(func(): return game.focus_id == item.id, 3.)
	_hold(KEY_W, false)
	await _wait(.3)
	return game.focus_id == item.id


## A spot on a visible HUD button near the top, so the pointer never picks a world object.
func _rest_spot() -> Vector2:
	for button: BaseButton in game.ui.find_children("*", "BaseButton", true, false):
		if not button.is_visible_in_tree(): continue
		var rect := button.get_global_rect()
		if rect.has_area() and rect.get_center().y < 140.: return rect.get_center()
	return Vector2(root.size.x * .5, 70.)


## Walk up, read the E prompt, press E. Returns the prompt.
func _use(item: Dictionary, piece: String, want: String) -> String:
	var near := await _walk_up(item, piece)
	check(near, NAMES[piece] + ": walking up puts it in focus (focus %s)" % game.focus_id)
	var prompt: String = game.label_for(item.id)
	check(prompt == want, NAMES[piece] + ": the E prompt says “%s” (got “%s”)" % [want, prompt])
	var shown := want if want.length() <= 38 else want.left(35) + "…"
	await _until(func(): return game.ui.info_text.text == shown, 3.)
	check(game.ui.info_text.text == game.ui.prompt_label.text and game.ui.info_text.text == shown,
		NAMES[piece] + ": the prompt shows above it (“%s”)" % game.ui.info_text.text)
	await keyboard(KEY_E)
	await wait_for_walk()
	await _wait(.4)
	return prompt


## Stills only where something is drawn; a headless run has no frames to wait for.
func shot(tag: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await capture(tag)


func _find(name: String) -> Node:
	return game.ui.overlay.find_child(name, true, false)


func exercise():
	var w := OS.get_environment("SHOT_W").to_int()
	var h := OS.get_environment("SHOT_H").to_int()
	root.size = Vector2i(w, h) if w > 0 and h > 0 else Vector2i(1600, 1000)
	# Play as a returning player: no tutorial holding the prompts and keys.
	var config := OUT.path_join("atrium-office-qa-%d.toml" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(OUT)
	var file := FileAccess.open(config, FileAccess.WRITE)
	file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n")
	file.close()
	OS.set_environment("NOOKEN_GAME_CONFIG", config)
	await boot()
	game.force_input = true
	game.close_all()
	stage = game.stage
	plugin = game.plugins._active.get(Office.ID, {}).get("node")
	check(plugin != null and game.plugins.list_plugins().any(func(p): return p.id == Office.ID and p.enabled and p.active),
		"The Atrium office pieces are a bundled plugin, on by default")
	if not plugin or not await _kits():
		await done()
		return
	_read_only()
	await _atrium()
	# Let the island settle (camera, HUD fade-in) before the first walk.
	await _wait(2.)
	for piece: String in DESKS:
		step(NAMES[piece] + ": E sits you at the desk and opens its computer")
		await _desk(piece)
	for piece: String in CONSOLES:
		step(NAMES[piece] + ": E opens it as Nooken's computer")
		await _console(piece)
	for piece: String in OPENS:
		step(NAMES[piece] + ": E opens " + OPENS[piece][0])
		await _opens(piece)
	step("Lounge projector: E puts an app window, then a photo, on it")
	await _screen("projector")
	step("Studio display: E puts an app window, then a photo, on it")
	await _screen("monitor")
	step("Meeting lounge: E sits you on the sofa, W stands you up")
	await _sofa()
	step("Meeting table: E sits you at the table")
	await _table()
	for piece: String in ["canopy", "plant", "pot", "blooms"]:
		step(NAMES[piece] + ": E shows its details, as the original's inspect")
		await _plant(piece)
	_others()
	await done()


## With OFFICE_PLACE_ZIP, install the Atrium place and play inside it.
func _atrium() -> void:
	var zip := OS.get_environment("OFFICE_PLACE_ZIP")
	if not zip: return
	if game.plugins.list_plugins().any(func(e: Dictionary): return e.id == PLACE):
		game.plugins.set_enabled(PLACE, false)
		game.plugins.remove_plugin(PLACE)
	var result: String = game.plugins.install_package(zip)
	check(result.is_empty(), "The Atrium place installs " + result)
	check(game.plugins.set_enabled(PLACE, true).is_empty(), "The Atrium place is on")
	game.locations.choose(PLACE + ":island", "")
	await _wait(4.)
	check(game.locations.current() == PLACE + ":island", "Arrived in the Atrium (%s)" % game.locations.current())
	game.close_all()


## The plugin has no network of its own and no way to write.
func _read_only() -> void:
	var text := FileAccess.get_file_as_string("res://plugins/bundled/atrium_office.gd")
	var bad := ["HTTPRequest", "HTTPClient", "METHOD_", "StreamPeerTCP", ".request(", "send("] \
		.filter(func(word): return text.contains(word))
	check(bad.is_empty(), "The office plugin has no network client " + str(bad))
	check(not text.contains("atrium_gideon") and not text.contains("Gideon feed"), "The office plugin reads nothing from Gideon")


func _desk(piece: String) -> void:
	var item := await _put(piece)
	check(not item.is_empty(), NAMES[piece] + " can be placed")
	if item.is_empty(): return
	check(db.role(item.kind) == "computer", NAMES[piece] + ": works as a computer to the rest of the game")
	await _use(item, piece, "Sit at " + NAMES[piece])
	check(game.mode == "computer" and game.args.get("id") == item.id, NAMES[piece] + ": E opens Nooken's computer (%s)" % game.mode)
	check(plugin.seated.get("id") == item.id and stage.player_action == "sit" and game.plugins.walking_held(),
		NAMES[piece] + ": E sits you in the desk chair")
	await _wait(.6)
	var seat: Transform3D = plugin.seat_for(item.id)
	check(stage.player.global_position.distance_to(seat.origin) < .1, NAMES[piece] + ": you sit in the chair, facing the desk")
	var desk_centre := Vector3(item.x, 0., item.z)
	var forward := Vector3(sin(stage.player.rotation.y), 0., cos(stage.player.rotation.y))
	check(forward.dot(desk_centre - Vector3(seat.origin.x, 0., seat.origin.z)) > 0., NAMES[piece] + ": seated facing the desk")
	check(_find("DeskApps") != null and _find("OpenMonitors") != null, NAMES[piece] + ": the computer shows its apps")
	await shot("office-" + piece)
	await keyboard(KEY_ESCAPE)
	await _wait(.3)
	check(game.mode == "" and plugin.seated.get("id") == item.id, NAMES[piece] + ": closing the computer leaves you seated")
	check(game.label_for(item.id) == "Stand up", NAMES[piece] + ": while seated the prompt is Stand up")
	await shot("office-" + piece + "-seated")
	await keyboard(KEY_E)
	await _wait(.3)
	check(plugin.seated.is_empty() and stage.player_action == "" and not game.plugins.walking_held(), NAMES[piece] + ": E stands you up")
	db.change({"remove": [item.id]})
	await process_frame


func _console(piece: String) -> void:
	var item := await _put(piece)
	check(not item.is_empty(), NAMES[piece] + " can be placed")
	if item.is_empty(): return
	await _use(item, piece, plugin.computer_label(item.id))
	check(game.mode == "computer" and game.args.get("id") == item.id, NAMES[piece] + ": E opens Nooken's computer (%s)" % game.mode)
	check(plugin.seated.is_empty(), NAMES[piece] + ": you stay standing")
	await shot("office-" + piece)
	game.close_all()
	db.change({"remove": [item.id]})
	await process_frame


func _opens(piece: String) -> void:
	var item := await _put(piece)
	check(not item.is_empty(), NAMES[piece] + " can be placed")
	if item.is_empty(): return
	var page: String = OPENS[piece][1]
	await _use(item, piece, OPENS[piece][0])
	check(game.mode == page, NAMES[piece] + ": E opens " + page + " (%s)" % game.mode)
	if page == "board": check(game.modules.board.project == db.active, NAMES[piece] + ": the board for this corner opens")
	await shot("office-" + piece)
	game.close_all()
	await _wait(.2)
	db.change({"remove": [item.id]})
	await process_frame


## A stand-in app window, as the compositor would publish it. Suspended so the feed never asks
## the native side for its frames.
func _fake_window() -> Texture2D:
	var image := Image.create(640, 360, false, Image.FORMAT_RGBA8)
	image.fill(Color("#2f6f8f"))
	image.fill_rect(Rect2i(40, 40, 560, 60), Color("#ffdd86"))
	image.fill_rect(Rect2i(40, 140, 360, 30), Color("#fff9e9"))
	image.fill_rect(Rect2i(40, 200, 420, 30), Color("#fff9e9"))
	var texture := ImageTexture.create_from_image(image)
	game.feeds.clients[WINDOW] = {"title": "QA notes window", "state": "live", "suspended": true}
	game.feeds.images[WINDOW] = texture
	return texture


func _fake_photo() -> Dictionary:
	if db.objects.has("qa_photo"): return db.objects.qa_photo
	var photo: Dictionary = db.file_item({"kind": "photo", "name": "QA lagoon", "filename": "qa-lagoon.png", "asset": "qa-lagoon", "bytes": 4096})
	photo.id = "qa_photo"
	var image := Image.create(400, 300, false, Image.FORMAT_RGBA8)
	image.fill(Color("#5fc6b4"))
	image.fill_rect(Rect2i(0, 190, 400, 110), Color("#f3d9a4"))
	image.fill_rect(Rect2i(280, 40, 70, 70), Color("#ffdd86"))
	var path: String = db.image_path(photo, false)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)
	image.resize(96, 72)
	image.save_png(db.image_path(photo, true))
	var issue: String = db.change({"put": [db.incoming(photo)]})
	check(issue.is_empty(), "A photo is in your pockets " + issue)
	return db.objects.get("qa_photo", {})


func _screen(piece: String) -> void:
	var item := await _put(piece)
	check(not item.is_empty(), NAMES[piece] + " can be placed")
	if item.is_empty(): return
	var window := _fake_window()
	var photo := _fake_photo()
	await _use(item, piece, "Screen · Off")
	check(game.mode == Office.SCREEN and game.args.get("id") == item.id, NAMES[piece] + ": E opens the screen chooser")
	var pick := _find("ScreenWindow%d" % WINDOW) as Button
	check(pick != null and _find("ScreenOff") != null, NAMES[piece] + ": the chooser lists the open app windows")
	check(photo.is_empty() or _find("ScreenPhoto_qa_photo") != null, NAMES[piece] + ": the chooser lists the island's photos")
	await shot("office-" + piece + "-chooser")
	if pick: pick.pressed.emit()
	await _wait(.3)
	var shown: Dictionary = plugin.screen_display(item.id)
	check(shown.get("slot") == WINDOW and shown.get("texture") == window, NAMES[piece] + ": the screen shows that window's live pixels")
	check(db.settings.get("atrium_office_screens", {}).get(item.id, {}).get("window") == "QA notes window", NAMES[piece] + ": the choice is kept")
	game.close_all()
	await _wait(.6)
	check(game.label_for(item.id) == "Screen · QA notes window", NAMES[piece] + ": the prompt shows the window")
	await shot("office-" + piece + "-window")
	# A new frame from the app reaches the screen.
	var next := ImageTexture.create_from_image(Image.create(800, 450, false, Image.FORMAT_RGBA8))
	game.feeds.images[WINDOW] = next
	await process_frame
	await process_frame
	check(plugin.screen_display(item.id).get("texture") == next, NAMES[piece] + ": it follows the window's new frames")
	game.feeds.images[WINDOW] = window
	await process_frame
	if not photo.is_empty():
		# Holding a photo, E puts it up, as inserting one into a picture screen.
		db.hand = photo.id
		check(game.label_for(item.id) == "Show QA lagoon", NAMES[piece] + ": holding a photo, the prompt offers to show it")
		plugin.use(item.id)
		db.hand = ""
		await _wait(.3)
		var pictured: Dictionary = plugin.screen_display(item.id)
		check(pictured.get("show", {}).get("photo") == "qa_photo" and pictured.get("texture") is ImageTexture,
			NAMES[piece] + ": the photo is on the screen")
		await shot("office-" + piece + "-photo")
	plugin.set_screen(item.id, {})
	check(not plugin.screens.has(item.id) and game.label_for(item.id) == "Screen · Off", NAMES[piece] + ": Off gives the screen its own picture back")
	await _drops(item, piece, photo)
	game.feeds.clients.erase(WINDOW)
	game.feeds.images.erase(WINDOW)
	db.change({"remove": [item.id]})
	await process_frame


## Drag onto the screen: island.screen_drop asks the plugins, as a window dragged out of a
## computer or a photo carried from the pockets does (see atrium_board_test for the real drags).
func _drops(item: Dictionary, piece: String, photo: Dictionary) -> void:
	var spot: Vector2 = stage.camera.unproject_position(stage.boxes[item.id].center)
	check(stage.pick(spot) == item.id, NAMES[piece] + ": the screen is under the pointer for a drop")
	if stage.pick(spot) != item.id: return
	check(game.screen_drop(spot, {"window": WINDOW}, false).get("title") == "Show on " + NAMES[piece],
		NAMES[piece] + ": dragging an app window over it offers Show on " + NAMES[piece])
	check(game.screen_drop(spot, {"window": WINDOW + 7}, true).has("error") and plugin.screen_show(item.id).is_empty(),
		NAMES[piece] + ": a window that is not open is refused")
	game.screen_drop(spot, {"window": WINDOW}, true)
	await _wait(.3)
	check(plugin.screen_display(item.id).get("slot") == WINDOW, NAMES[piece] + ": dropping an app window shows it")
	if not photo.is_empty():
		game.screen_drop(spot, {"item": photo.id}, true)
		await _wait(.3)
		check(plugin.screen_display(item.id).get("show", {}).get("photo") == photo.id and db.objects.has(photo.id),
			NAMES[piece] + ": dropping a photo shows it and the photo stays yours")
		await shot("office-" + piece + "-dropped")
	plugin.set_screen(item.id, {})


func _table() -> void:
	var item := await _put("calendar")
	check(not item.is_empty(), "The meeting table can be placed")
	if item.is_empty(): return
	await _use(item, "calendar", "Sit down")
	check(plugin.seated.get("id") == item.id and plugin.seated.kind == "table" and stage.player_action == "sit",
		"Meeting table: E sits you at the table")
	await _wait(.6)
	var seat: Transform3D = plugin.seated.seat
	check(stage.player.global_position.distance_to(seat.origin) < .1, "Meeting table: you sit in a chair at the table")
	var facing := Vector3(sin(stage.player.rotation.y), 0., cos(stage.player.rotation.y))
	check(facing.dot(Vector3(item.x, 0., item.z) - Vector3(seat.origin.x, 0., seat.origin.z)) > 0., "Meeting table: facing the table")
	await shot("office-calendar")
	await keyboard(KEY_E)
	await _wait(.3)
	check(plugin.seated.is_empty() and stage.player_action == "", "Meeting table: E stands you up")
	db.change({"remove": [item.id]})
	await process_frame


func _sofa() -> void:
	var item := await _put("sofa")
	check(not item.is_empty(), "The meeting lounge sofa can be placed")
	if item.is_empty(): return
	await _use(item, "sofa", "Sit down")
	check(plugin.seated.get("id") == item.id and plugin.seated.kind == "sofa" and stage.player_action == "sit",
		"Meeting lounge: E sits you on the sofa")
	await _wait(.6)
	var seat: Transform3D = plugin.seated.seat
	check(stage.player.global_position.distance_to(seat.origin) < .1, "Meeting lounge: you sit on a cushion")
	var facing := Vector3(sin(stage.player.rotation.y), 0., cos(stage.player.rotation.y))
	check(facing.dot(Vector3(sin(item.yaw), 0., cos(item.yaw))) > .9, "Meeting lounge: facing out from the sofa")
	await shot("office-sofa")
	var before: Vector2 = db.player
	await keyboard(KEY_W)
	await _wait(.3)
	check(plugin.seated.is_empty() and stage.player_action == "", "Meeting lounge: a walking key stands you up")
	check(db.player.distance_to(before) < .5, "Meeting lounge: you stand where you sat down")
	db.change({"remove": [item.id]})
	await process_frame


func _plant(piece: String) -> void:
	var item := await _put(piece)
	check(not item.is_empty(), NAMES[piece] + " can be placed")
	if item.is_empty(): return
	check(plugin._object_action(item.id).is_empty(), NAMES[piece] + ": no action of its own, as in the original")
	await _use(item, piece, NAMES[piece])
	check(game.mode == "item" and game.args.get("id") == item.id, NAMES[piece] + ": E opens its Details (move, hold, put away)")
	game.close_all()
	db.change({"remove": [item.id]})
	await process_frame


## The Gideon board and the piano belong to their own plugins.
func _others() -> void:
	check(Office.piece_of("shared.atrium-office.gideon-board") == "" and Office.piece_of("shared.atrium-lounge.piano") == "",
		"The Gideon board and piano are left to their own plugins")
	check(Office.piece_of("shared.atrium-facilities.toilet") == "" and Office.piece_of("shared.other.desk") == ""
		and Office.piece_of("desk") == "", "Only the Atrium office and lounge collections are taken")
	check(Office.piece_of("shared.atrium-office.desk") == "desk" and Office.piece_of("shared.atrium-lounge.sofa") == "sofa",
		"Office and lounge pieces are found by collection and piece id")
	check(Office.base_of("shared.atrium-office.wall") == "board" and Office.base_of("shared.atrium-office.filing") == "cabinet"
		and db.role("shared.atrium-office.controls") == "computer" and db.role("computer") == "computer" and db.role("sofa") == "sofa",
		"Each piece names the base Nooken piece it works like")
