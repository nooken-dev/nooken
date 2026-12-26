extends "res://qa/ui_test.gd"
## Every piece a place offers can be built there, saved, and loaded again on the
## next start, when the island loads before any plugin place is back. A piece the
## save can no longer hold is set aside on its own and everything else loads.
##
## Always runs a small buildable place with its own Builder pack. Set ATRIUM_PLACE_ZIP
## and ATRIUM_PACK_ZIP to the Atrium place plugin and its Builder collections to run
## the same checks there. PLACE_LOAD_PACE (seconds) slows placing down for a recording.

const U := preload("res://ui/paint.gd")
const Streams := preload("res://world/streams/streams.gd")
const QA_PLACE := "example.place-load"
const ATRIUM := "gideon.atrium-island"
# A player's own spot in the Atrium, where the rolling whiteboard went.
const ATRIUM_SPOT := Vector2(36.5, 63.)

var pace := 0.
var placed: Dictionary = {}
var profile := ""



func _init() -> void:
	plugins_on = GIDEON_BAY_PLUGINS

func step(words: String) -> void:
	print("STEP ", words)


func exercise():
	pace = float(OS.get_environment("PLACE_LOAD_PACE")) if OS.get_environment("PLACE_LOAD_PACE").is_valid_float() else 0.
	profile = profile_root().path_join("place-load-%d" % Time.get_ticks_usec())
	step("Start a fresh island and add the places")
	await boot(profile)
	var places := {}
	var yard := _qa_place()
	if yard: places[yard] = Vector2.ZERO
	var atrium := _atrium()
	if atrium: places[atrium] = ATRIUM_SPOT
	check(not places.is_empty(), "At least one buildable place is installed")
	for area: String in places:
		await _fill(area, places[area])
	step("Restart the game: the island loads before the places come back")
	await _restart()
	_check_reloaded("after a restart")
	for area: String in places:
		check(db.location_areas.has(area), "The place is back after the restart: " + db.title(area))
	await _set_aside()
	done()


## A buildable place from a plugin package, with its own Builder pack.
func _qa_place() -> String:
	var folder := profile.path_join("qa-packages")
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("place.zip")
	var zip := ZIPPacker.new()
	var icon := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	icon.fill(Color.WHITE)
	var manifest := {"id": QA_PLACE, "name": "Place load QA", "version": "1.0.0", "api": 2, "min_game_version": "1.6.0", "icon": "icon.png",
		"places": [{"id": "yard", "name": "Load yard", "asset": "ground.glb", "size": [60, 60], "buildable": true}]}
	var files := {"plugin.json": JSON.stringify(manifest).to_utf8_buffer(), "icon.png": icon.save_png_to_buffer(), "ground.glb": _glb(.3)}
	if zip.open(path) != OK: return ""
	for name: String in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()
	var problem: String = game.plugins.install_package(path)
	problem = problem if problem else game.plugins.set_enabled(QA_PLACE, true)
	check(problem.is_empty(), "Install a buildable test place " + problem)
	var pack: String = db.shared_objects.directory.path_join("qa-load-pack")
	DirAccess.make_dir_recursive_absolute(pack)
	var objects := []
	for id in ["crate", "bench", "sign"]:
		var glb := FileAccess.open(pack.path_join(id + ".glb"), FileAccess.WRITE)
		glb.store_buffer(_glb(.4))
		glb.close()
		objects.append({"id": id, "name": "QA " + id, "asset": id + ".glb"})
	var file := FileAccess.open(pack.path_join("collection.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"api": 1, "id": "qa-load-pack", "name": "Load yard pack", "place": QA_PLACE + ":yard", "objects": objects}))
	file.close()
	game.refresh_shared_objects()
	return _area(QA_PLACE + ":yard") if problem.is_empty() else ""


## The real Atrium place and its Builder collections, when the QA run supplies them.
func _atrium() -> String:
	var place_zip := OS.get_environment("ATRIUM_PLACE_ZIP")
	var pack_zip := OS.get_environment("ATRIUM_PACK_ZIP")
	if place_zip.is_empty() or pack_zip.is_empty():
		print("NOTE The Atrium zips are not set; only the test place is checked")
		return ""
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
	return _area(ATRIUM + ":island") if problem.is_empty() else ""


func _area(key: String) -> String:
	return "@" + key.replace(".", "_").replace(":", "_").replace("-", "_")


## Every kind the Builder offers in this place, the place's own pack first.
func _offered(area: String) -> Array:
	var own: Array = []
	var rest: Array = []
	for kind: String in U.Art.IDS + db.shared_objects.entries.keys():
		if kind in Streams.KINDS or not db.catalog.has(kind) or not db.build_kind_enabled(kind, area): continue
		var spec: Dictionary = db.catalog[kind]
		# Floor paint is a tile, not a piece; rooms and outdoor pieces are not offered in a place.
		if spec.get("paint", false) or spec.get("room", false): continue
		if kind in own or kind in rest: continue
		(own if spec.has("place") else rest).append(kind)
	return own + rest


func _fill(area: String, centre: Vector2) -> void:
	var name: String = db.title(area)
	var kinds := _offered(area)
	check(kinds.size() > 0, "%s offers Builder pieces (%d)" % [name, kinds.size()])
	step("Travel to %s and build every piece it offers (%d)" % [name, kinds.size()])
	game.stage.arrive(area, centre + Vector2(0., -6.), 0.)
	game.close_all()
	game.stage.zoom = game.stage.walking_zoom(true) * 2.4
	game.stage.snap_view()
	await create_timer(.6 if pace else .05).timeout
	var spots := _spots(centre, area)
	var refused := []
	var ground := []
	var used := 0
	var built := 0
	for kind: String in kinds:
		var problem := "No free spot"
		for attempt in 2:
			# Try nearby spots: a neighbour in the way is a spatial refusal, anything else is not.
			# A helicopter needs a clearing that can be much farther out than the next small piece.
			for next in range(used, spots.size()):
				problem = _place(kind, area, spots[next])
				if problem.is_empty():
					if next < used + 40: used = next + 1
					break
				if not problem.contains("little more space") and next >= used + 40: break
			if not problem.contains("on a table or shelf") or _table_only.has(kind): break
			_table_only[kind] = true
		if problem.contains("source pin needs a file"):
			# A source pin marks a spot in a work corner's file. It is never built on open ground.
			ground.append(kind)
		elif problem.contains("needs soil") or problem.contains("Choose lawn"):
			# A ground rule, decided when placing and never at load. The piece is not saved.
			ground.append(kind)
		elif problem: refused.append("%s (%s)" % [kind, problem])
		else:
			built += 1
			if pace:
				if built % 12 == 0: step("Building in %s: %d of %d pieces" % [name, built, kinds.size()])
				await create_timer(pace).timeout
	if ground: print("NOTE %s cannot take these here (no soil, or no work corner): %s" % [name, ", ".join(ground)])
	check(refused.is_empty(), "%s takes every piece it offers (%d built). Refused: %s" % [name, built, ", ".join(refused)])
	var whiteboard := placed.values().filter(func(o: Dictionary): return o.kind == "office_whiteboard" and o.area == area)
	check(not db.build_kind_enabled("office_whiteboard", area) or whiteboard.size() == 1, "The rolling whiteboard is built in " + name)
	if pace:
		await create_timer(1.).timeout
		await capture("built-" + area.substr(1))


## Free spots on a grid, nearest the centre first, inside the place.
func _spots(centre: Vector2, area: String) -> Array:
	var half: Vector2 = db.location_areas[area].size - Vector2(3., 3.)
	var spots := []
	for x in range(-16, 17):
		for z in range(-16, 17):
			var at := centre + Vector2(x, z) * 3.2
			if absf(at.x) < half.x and absf(at.y) < half.y: spots.append(at)
	spots.sort_custom(func(a: Vector2, b: Vector2): return a.distance_to(centre) < b.distance_to(centre))
	return spots


func _place(kind: String, area: String, at: Vector2) -> String:
	var spec: Dictionary = db.catalog[kind]
	var item: Dictionary = db.create(kind, "", at, 0., 0, area)
	var patch := {"put": [item]}
	if problem_hint(kind) == "table":
		# A tabletop piece sits on a table of its own.
		var table: Dictionary = db.create("table", "", at, 0., 0, area)
		item.on = table.id
		item.x = 0.
		item.z = 0.
		item.y = float(db.catalog.table.size[2])
		patch.put = [table, item]
	elif spec.get("wall", false):
		# A wall piece hangs on a short wall of its own.
		var wall: Dictionary = db.create("wall", "", at, 0., 0, area)
		item.on = wall.id
		item.x = 0.
		item.z = .18
		item.y = 1.
		patch.put = [wall, item]
	var problem: String = db.change(patch)
	if problem.is_empty():
		for piece: Dictionary in patch.put: placed[piece.id] = piece.duplicate()
	return problem


## Pieces that only go on a table. The Builder sets them on one for you.
var _table_only := {}
func problem_hint(kind: String) -> String:
	return "table" if _table_only.has(kind) else ""


func _restart() -> void:
	await game.shutdown()
	await _close()
	await boot(profile)


## Let go of the old island, so its save lock is released before the next start.
func _close() -> void:
	game.queue_free()
	game = null
	db = null
	await process_frame
	await process_frame


func _check_reloaded(when: String) -> void:
	var missing := []
	for id: String in placed:
		var item: Dictionary = db.objects.get(id, {})
		if item.is_empty() or item.kind != placed[id].kind or item.area != placed[id].area: missing.append(placed[id].kind)
	check(missing.is_empty() and placed.size() > 0, "All %d built pieces load %s. Missing: %s" % [placed.size(), when, ", ".join(missing)])
	check(not DirAccess.dir_exists_absolute(db.root.path_join("quarantine")) or when.contains("set aside"),
		"Nothing is set aside " + when)


## A save holding a piece it no longer allows still loads, without that piece.
func _set_aside() -> void:
	step("Add a piece the save no longer allows: a rolling whiteboard on the beach")
	var path: String = db.root.path_join("island.json")
	await game.shutdown()
	var bad := {"id": "qa_bad_board", "kind": "office_whiteboard", "name": "", "area": "bay", "x": 3.5, "y": 0, "z": -4.5,
		"yaw": 0, "style": 4, "holder": "", "slot": 0, "on": "", "group": "", "open": false}
	# Edit the text, so the rest of the save keeps its exact numbers. Like a real save,
	# the backup holds the same piece, so falling back to it would not help.
	var text := FileAccess.get_file_as_string(path)
	check(text.contains('"objects":{'), "The save lists its objects")
	text = text.replace('"objects":{', '"objects":{"qa_bad_board":%s,' % JSON.stringify(bad))
	for target in [path, db.root.path_join("island.last.json")]:
		var file := FileAccess.open(target, FileAccess.WRITE)
		file.store_string(text)
		file.close()
	await _close()
	step("Start the game with that save")
	await boot(profile)
	check(game.initialized, "The island still loads")
	check(not db.objects.has(bad.id), "The whiteboard on the beach is set aside")
	check(db.warning.contains("Rolling whiteboard") and db.warning.contains("set aside") and db.warning.contains("quarantine/"),
		"The player is told what was set aside and where: " + db.warning)
	var kept: String = db.warning.get_slice(" kept in ", 1).get_slice(" in your save folder", 0)
	var record = JSON.parse_string(FileAccess.get_file_as_string(db.root.path_join(kept)))
	check(record is Dictionary and record.objects.get(bad.id, {}).get("kind") == "office_whiteboard"
		and str(record.reasons.get(bad.id, "")).contains("cannot be placed"), "Its saved JSON is kept in the save folder: " + kept)
	check(FileAccess.file_exists(db.root.path_join(kept.replace(".json", ".original.json"))), "The whole save it came from is kept beside it")
	_check_reloaded("with one piece set aside")
	if pace:
		step("The notice: everything else loaded")
		await capture("set-aside-notice")
		await create_timer(3.).timeout


func _glb(size: float) -> PackedByteArray:
	var triangles := PackedFloat32Array([-size, 0., 0., size, 0., 0., 0., size * 2., 0.]).to_byte_array()
	var description := {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
		"nodes": [{"mesh": 0}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
		"buffers": [{"byteLength": triangles.size()}],
		"bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": triangles.size(), "target": 34962}],
		"accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3",
			"min": [-size, 0., 0.], "max": [size, size * 2., 0.]}]}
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
	return glb
