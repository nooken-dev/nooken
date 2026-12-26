extends "res://qa/ui_test.gd"
## One plugin carries a place, its characters and its Builder collections, and takes
## over from the older plugins it replaces without moving anything the player saved.
##
## Always runs a small synthetic town. Set GIDEON_BAY_ZIP to the Gideon Bay package and
## GIDEON_BAY_SAVE to a copy of a real save that has the three old Atrium packages, to
## migrate that save too. PLACE_LOAD_PACE (seconds) slows the steps down for a recording.

const Package := preload("res://plugins/host/package.gd")
const BAY := "gideon.bay"
const OLD_PLACE := "gideon.atrium-island"
const OLD_PEOPLE := "gideon.atrium-people"
const PLACE := "gideon.atrium-island:island"
const AREA := "@gideon_atrium_island_island"

var pace := 0.



func _init() -> void:
	plugins_on = GIDEON_BAY_PLUGINS

func step(words: String) -> void:
	print("STEP ", words)


func snap(tag: String) -> void:
	if pace: await capture(tag)


func pause(seconds := 1.) -> void:
	if pace: await create_timer(seconds).timeout


func exercise():
	pace = float(OS.get_environment("PLACE_LOAD_PACE")) if OS.get_environment("PLACE_LOAD_PACE").is_valid_float() else 0.
	_manifest_rules()
	var zip := OS.get_environment("GIDEON_BAY_ZIP")
	var save := OS.get_environment("GIDEON_BAY_SAVE")
	await _synthetic_town()
	# Last, so the run ends inside Gideon Bay and shows the game quits from a place.
	if zip and save:
		await _real_migration(zip, save)
	else:
		print("NOTE GIDEON_BAY_ZIP and GIDEON_BAY_SAVE are not set; only the synthetic town is checked")
	if not game:
		# The synthetic town closes its own game.
		print("QA checks ", checks, " issues ", failures)
		quit(1 if failures else 0)
		return
	print("NOTE quitting from %s" % db.area)
	done()


func _manifest_rules() -> void:
	var base := {"id": "example.town", "api": 2, "min_game_version": "1.6.0", "name": "Town", "version": "1.0.0",
		"places": [{"id": "town", "name": "Town", "asset": "town.glb", "size": [20, 20], "buildable": true}]}
	var collection := {"id": "town-office", "name": "Town office", "place": "town",
		"objects": [{"id": "desk", "name": "Desk", "asset": "office/desk.glb", "icon": "office/desk.png"}]}
	var good := Package._manifest(base.merged({"collections": [collection]}), {}, false)
	check(not good.has("error") and good.collections[0].objects[0].asset == "office/desk.glb", "A plugin can carry a Builder collection")
	for bad: Dictionary in [collection.merged({"place": "elsewhere"}, true), collection.merged({"id": "a-very-long-collection-id"}, true),
			collection.merged({"objects": []}, true), collection.merged({"objects": [{"id": "desk", "name": "Desk", "asset": "desk.png"}]}, true),
			collection.merged({"objects": [{"id": "desk", "name": "Desk", "asset": "d.glb", "script": "x.gd"}]}, true)]:
		check(Package._manifest(base.merged({"collections": [bad]}), {}, false).has("error"), "A bad collection is refused: " + JSON.stringify(bad).left(80))
	check(not Package._manifest(base.merged({"replaces": ["example.old-town"]}), {}, false).has("error"), "A plugin can replace another by the same author")
	for bad: Variant in [["other.town"], ["example.town"], ["puffin.watch"], "example.old", ["example.a", "example.a"]]:
		check(Package._manifest(base.merged({"replaces": bad}), {}, false).has("error"), "replaces is refused: " + str(bad))
	var keeps := base.duplicate(true)
	keeps.replaces = ["example.old-town"]
	keeps.places[0].replaces = "example.old-town:yard"
	var kept := Package._manifest(keeps, {}, false)
	check(not kept.has("error") and kept.places[0].key == "example.old-town:yard", "A place can keep the key of the place it replaces")
	keeps.places[0].replaces = "example.stranger:yard"
	check(Package._manifest(keeps, {}, false).has("error"), "A place can only replace a place of a replaced plugin")


## A save with the three Atrium packages becomes a save with Gideon Bay.
func _real_migration(zip: String, fixture: String) -> void:
	var profile := profile_root().path_join("gideon-bay-%d" % Time.get_ticks_usec())
	_copy(fixture, profile)
	step("Start a copy of a real save with the three old Atrium packages")
	await boot(profile)
	var plugins = game.plugins
	check(_installed(OLD_PLACE) and _installed(OLD_PEOPLE), "The save has the old Atrium place and people")
	var placed := _in_area()
	var character: String = db.settings.get("character", "")
	var returns: Variant = db.settings.get("location_returns", {}).get(PLACE)
	var layouts: Variant = db.settings.get("place_layouts", {}).get(PLACE)
	check(placed.size() > 0 and character.begins_with(OLD_PEOPLE + ":"), "%d pieces in the Atrium, playing %s" % [placed.size(), character])
	var cast_before := JSON.stringify(db.settings.get("cast", {})).replace(OLD_PEOPLE + ":", BAY + ":")
	var where_before: String = db.area
	var spot_before := Vector2(db.player.x, db.player.y)
	print("NOTE the save starts in %s at %s" % [where_before, spot_before])
	await pause(2.)
	await snap("gb-before")

	step("Install Gideon Bay: one package for the town, the crew and the Builder pieces")
	var problem: String = plugins.install_package(zip)
	check(problem.is_empty(), "Install the Gideon Bay package " + problem)
	problem = plugins.set_enabled(BAY, true)
	check(problem.is_empty(), "Turn Gideon Bay on " + problem)
	for i in 4: await process_frame
	var ids: Array = plugins.list_plugins().map(func(entry: Dictionary): return entry.id)
	check(BAY in ids and OLD_PLACE not in ids and OLD_PEOPLE not in ids, "Gideon Bay replaces the old place and people packages")
	check(not FileAccess.file_exists(plugins.plugins_directory().path_join("plugin-%s.zip" % OLD_PLACE)), "The old packages are removed")
	var shared: String = db.shared_objects.directory
	check(not DirAccess.dir_exists_absolute(shared.path_join("atrium-office"))
		and DirAccess.get_directories_at(shared.path_join(".replaced")).size() == 4, "The four old collection folders are kept aside, not deleted")
	_check_migrated(placed, character, returns, layouts, "after installing")
	var expected := character.replace(OLD_PEOPLE + ":", BAY + ":")
	check(db.settings.get("character") == expected and game.stage.player.kind == expected, "Still playing the same character: " + expected)
	var cast: Dictionary = db.settings.get("cast", {})
	check(not cast.keys().any(func(key: String): return key.begins_with(OLD_PEOPLE)) and JSON.stringify(cast) == cast_before,
		"Characters left standing keep their spots (%d)" % cast.size())
	check(db.area == where_before and Vector2(db.player.x, db.player.y).distance_to(spot_before) < .5,
		"The player stays where they were in the town while Gideon Bay takes over (%s)" % db.area)
	step("Walk back to the island, then travel to Gideon Bay")
	game.locations.choose("island")
	for i in 400:
		if db.location_of(db.area) == "island" and not game.busy: break
		await create_timer(.05).timeout
	check(db.location_of(db.area) == "island", "Back on the island")
	await pause(1.5)
	game.locations.choose(PLACE)
	for i in 400:
		if db.location_of(db.area) == PLACE and not game.busy: break
		await create_timer(.05).timeout
	check(db.location_of(db.area) == PLACE and db.title(AREA) == "Gideon Bay"
		and Vector2(db.player.x, db.player.y).distance_to(spot_before) < 1.5,
		"Travel takes you back to the spot you left in Gideon Bay (%s)" % db.title(AREA))
	returns = db.settings.get("location_returns", {}).get(PLACE)
	var town = db.location_areas.get(db.area, {}).get("provider")
	if town and town._environment.has("ambient_color"):
		db.settings.lighting = "Day"
		game.apply_settings()
		await pause(.5)
		var sky: Color = game.stage.light.env.ambient_light_color
		check(sky.r > sky.b and is_equal_approx(game.stage.light.env.tonemap_exposure, town._environment.get("exposure", -1.)),
			"Gideon Bay is lit by the Atrium's warm sky light at its own exposure (%s, %.2f)" % [sky.to_html(false), game.stage.light.env.tonemap_exposure])
	else:
		print("NOTE this Gideon Bay package brings no light colours")
	await _roof_camera()
	var office = game.plugins._active.get("puffin.atrium_gideon", {}).get("node")
	if office:
		office.scan()
		for i in 4: await process_frame
		check(office.board.screens.has("board"), "The office board finds its screens in Gideon Bay: %s" % [office.board.screens.keys()])
		check(office.get("feed") == null, "The office board has no Gideon feed: it shows Nooken's own apps and photos")
	else:
		print("NOTE the Atrium office board plugin is off")
	game.close_all()
	await pause(2.5)
	await snap("gb-after-install")

	step("Restart the game with Gideon Bay")
	await game.shutdown()
	await _close()
	await boot(profile)
	for i in 4: await process_frame
	ids = game.plugins.list_plugins().map(func(entry: Dictionary): return entry.id)
	check(BAY in ids and OLD_PLACE not in ids and OLD_PEOPLE not in ids, "Only Gideon Bay comes back after a restart")
	_check_migrated(placed, character, returns, layouts, "after a restart")
	check(game.stage.player.kind == expected, "The chosen character is still chosen after a restart")
	check(not DirAccess.dir_exists_absolute(db.root.path_join("quarantine")), "Nothing in the save was set aside")
	await pause(2.5)
	await snap("gb-restart")
	await _acts_as(profile)


## Atrium pieces work like Nooken's own: the meeting table takes things, the projector a photo.
func _acts_as(profile: String) -> void:
	step("Put a plant on the meeting table and a photo into the projector")
	var table := _first("shared.atrium-lounge.calendar")
	var projector := _first("shared.atrium-office.projector")
	check(table and projector, "The save has the meeting table and the projector")
	if not table or not projector: return
	print("NOTE catalog role %s, saved role %s" % [db.catalog[db.objects[table].kind].get("acts_as"), db.objects[table].get("acts_as")])
	check(db.objects[table].get("acts_as") == "table" and db.objects[projector].get("acts_as") == "wall_cinema",
		"Saved Atrium pieces take on their roles: table and screen")
	var top: Array = db.tabletop_size(table)
	check(db.spec(table).get("surface", false) and absf(top[2] - .45 * db.spec(table).size[2] / 1.1056) < .02,
		"The meeting table's top is at its real height (%.2f m)" % top[2])
	var plant: Dictionary = db.create("plant", "qa_table_plant")
	plant.merge({"area": db.objects[table].area, "on": table, "x": 0., "z": 0., "y": top[2]}, true)
	var problem: String = db.change({"put": [plant]})
	check(problem.is_empty(), "A plant stands on the meeting table " + problem)
	var photo: Dictionary = db.create("photo", "qa_projector_photo")
	photo.merge({"asset": "qa-photo", "holder": projector, "slot": 0, "area": db.objects[projector].area}, true)
	problem = db.change({"put": [photo]})
	check(problem.is_empty() and db.inside(projector).size() == 1, "A photo goes into the projector " + problem)
	var second: Dictionary = db.create("photo", "qa_projector_photo2")
	second.merge({"asset": "qa-photo", "holder": projector, "slot": 1, "area": db.objects[projector].area}, true)
	check(not db.change({"put": [second]}).is_empty(), "The projector holds one photo, like the wall cinema")
	await _look_at(table, "gb-acts-as-table")
	await _look_at(projector, "gb-acts-as-projector")
	step("Restart: the plant and the photo stay")
	await game.shutdown()
	await _close()
	await boot(profile)
	for i in 4: await process_frame
	check(db.objects.get("qa_table_plant", {}).get("on") == table and db.objects.get("qa_projector_photo", {}).get("holder") == projector,
		"After a restart the plant is on the table and the photo in the projector")
	check(not DirAccess.dir_exists_absolute(db.root.path_join("quarantine")), "Nothing was set aside")
	await pause(2.)


## On a paced run, stand the player in front of a piece so the video shows it.
func _look_at(id: String, shot: String) -> void:
	if not pace: return
	var piece: Dictionary = db.objects[id]
	var front := Vector2(0., 2.6 + float(db.spec(id).size[1]) * .5).rotated(-float(piece.get("yaw", 0.)))
	var at := Vector2(piece.x, piece.z) + front
	db.player = at
	game.stage.velocity = Vector2.ZERO
	game.stage.player.position = Vector3(at.x, game.stage.altitude(at), at.y)
	game.stage.yaw = float(piece.get("yaw", 0.))
	await pause(3.)
	await snap(shot)


func _first(kind: String) -> String:
	for item: Dictionary in db.objects.values():
		if item.kind == kind and not item.holder: return item.id
	return ""


## The saved spot is under the Bay Fuel canopy: the camera stays under it, not inside it.
func _roof_camera() -> void:
	var provider = db.location_areas[AREA].provider
	var started := Time.get_ticks_msec()
	provider._ceilings_built = false
	var roofs: TriangleMesh = provider.ceilings()
	print("NOTE roofs and canopies of Gideon Bay found in %d ms" % (Time.get_ticks_msec() - started))
	for i in 20: await process_frame
	var stage = game.stage
	var arm := Vector3(0., sin(deg_to_rad(stage.current_pitch)), cos(deg_to_rad(stage.current_pitch))).rotated(Vector3.UP, stage.yaw)
	var free_eye: Vector3 = stage.look + arm * stage.distance
	check(roofs != null and not roofs.intersect_segment(stage.look, free_eye).is_empty(), "After travel the player stands under a roof, with the camera's usual spot inside it")
	check(roofs.intersect_segment(stage.look, stage.camera.position).is_empty() and stage.camera.position.distance_to(stage.look) < stage.distance - .5,
		"The camera pulls in under the roof instead of sitting in it (%.1f m of %.1f m)" % [stage.camera.position.distance_to(stage.look), stage.distance])
	await pause(2.)
	await snap("gb-under-roof")


func _check_migrated(placed: Dictionary, character: String, returns: Variant, layouts: Variant, when: String) -> void:
	var now := _in_area()
	check(now == placed, "All %d pieces in the Atrium keep their place %s" % [placed.size(), when])
	var missing := now.values().filter(func(kind: String): return not db.catalog.has(kind) or db.catalog[kind].get("shared_missing", false))
	check(missing.is_empty(), "Every Atrium piece has its model %s. Missing: %s" % [when, ", ".join(missing)])
	check(db.location_areas.get(AREA, {}).get("location") == PLACE, "The place keeps its key and area " + when)
	var returns_now: Variant = db.settings.get("location_returns", {}).get(PLACE)
	var layouts_now: Variant = db.settings.get("place_layouts", {}).get(PLACE)
	check(str(returns_now) == str(returns) and str(layouts_now) == str(layouts),
		"Travel history and the starting layout are unchanged %s: %s -> %s; %s -> %s" % [when, returns, returns_now, layouts, layouts_now])
	var section: Dictionary = db.catalog.get("shared.atrium-office.desk", {})
	check(section.get("place") == PLACE and db.shared_objects.plugin_of("atrium-office") == BAY, "The office pieces come from Gideon Bay " + when)
	var kinds := 0
	for id in ["atrium-office", "atrium-lounge", "atrium-facilities", "atrium-vehicles"]:
		kinds += db.shared_objects.collections.get(id, {}).get("kinds", []).size()
	check(kinds >= 38, "Gideon Bay brings %d Builder pieces %s" % [kinds, when])
	var crew: Array = game.plugins.characters().filter(func(c: Dictionary): return c.key.begins_with(BAY + ":"))
	check(crew.size() == 8, "The crew comes with Gideon Bay %s: %s" % [when, ", ".join(crew.map(func(c): return c.name + (" (" + c.outfit + ")" if c.outfit else "")))])


func _in_area() -> Dictionary:
	var result := {}
	for item: Dictionary in db.objects.values():
		if item.area == AREA: result[item.id] = item.kind
	return result


## A small town that replaces an older one, with its own collection.
func _synthetic_town() -> void:
	var profile := profile_root().path_join("town-%d" % Time.get_ticks_usec())
	step("A small town package replaces an older one")
	await boot(profile)
	var plugins = game.plugins
	var folder := profile.path_join("qa-packages")
	DirAccess.make_dir_recursive_absolute(folder)
	var old := {"id": "example.oldtown", "api": 2, "min_game_version": "1.6.0", "name": "Old town", "version": "1.0.0",
		"places": [{"id": "yard", "name": "Old yard", "asset": "town.glb", "size": [20, 20], "buildable": true}]}
	check(_zip(folder.path_join("old.zip"), old, {"town.glb": _glb(.4)}), "Build the old town package")
	var problem: String = plugins.install_package(folder.path_join("old.zip"))
	problem = problem if problem else plugins.set_enabled(old.id, true)
	check(problem.is_empty(), "Install the old town " + problem)
	var area := "@example_oldtown_yard"
	check(db.change({"put": [db.create("desk", "qa_old_desk", Vector2(2., 2.), 0., 0, area)]}).is_empty(), "Build in the old town")
	var shared: String = db.shared_objects.directory.path_join("qa-town")
	DirAccess.make_dir_recursive_absolute(shared)
	var glb := FileAccess.open(shared.path_join("crate.glb"), FileAccess.WRITE)
	glb.store_buffer(_glb(.3))
	glb.close()
	var manifest := FileAccess.open(shared.path_join("collection.json"), FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"api": 1, "id": "qa-town", "name": "Old pieces", "place": "example.oldtown:yard",
		"objects": [{"id": "crate", "name": "Old crate", "asset": "crate.glb"}]}))
	manifest.close()
	game.refresh_shared_objects()
	check(db.catalog.get("shared.qa-town.crate", {}).get("name") == "Old crate", "The old separate collection is loaded")

	var new := {"id": "example.newtown", "api": 2, "min_game_version": "1.6.0", "name": "New town", "version": "1.0.0", "replaces": ["example.oldtown"],
		"places": [{"id": "town", "name": "New town", "asset": "town.glb", "size": [20, 20], "buildable": true, "replaces": "example.oldtown:yard"}],
		"collections": [{"id": "qa-town", "name": "Town pieces", "place": "town",
			"objects": [{"id": "crate", "name": "Crate", "asset": "pieces/crate.glb"}, {"id": "barrel", "name": "Barrel", "asset": "pieces/barrel.glb"}]}]}
	check(_zip(folder.path_join("new.zip"), new, {"town.glb": _glb(.4), "pieces/crate.glb": _glb(.3), "pieces/barrel.glb": _glb(.35)}), "Build the new town package")
	problem = plugins.install_package(folder.path_join("new.zip"))
	problem = problem if problem else plugins.set_enabled(new.id, true)
	check(problem.is_empty(), "Install and turn on the new town " + problem)
	check(not _installed(old.id) and _installed(new.id), "The new town replaces the old one")
	check(db.location_areas.get(area, {}).get("location") == "example.oldtown:yard" and db.title(area) == "New town",
		"The new town keeps the old place's key and area")
	check(db.objects.has("qa_old_desk"), "Pieces built in the old town stay")
	check(db.catalog.get("shared.qa-town.crate", {}).get("name") == "Crate" and db.catalog.has("shared.qa-town.barrel")
		and db.build_kind_enabled("shared.qa-town.barrel", area) and not db.build_kind_enabled("shared.qa-town.barrel", "bay"),
		"The plugin's collection is in Builder, only in its place")
	check(not DirAccess.dir_exists_absolute(shared) and DirAccess.get_directories_at(db.shared_objects.directory.path_join(".replaced")).size() == 1,
		"The old collection folder is kept aside")
	check(db.shared_objects.publish("qa-town", "x").get("error", "").contains("comes with a plugin"), "An agent cannot publish into a plugin's collection")
	var barrel: Dictionary = db.create("shared.qa-town.barrel", "qa_barrel", Vector2(-3., 0.), 0., 0, area)
	check(db.change({"put": [barrel]}).is_empty(), "Build a piece from the plugin's collection")
	check(plugins.set_enabled(new.id, false).is_empty() and db.catalog.get("shared.qa-town.barrel", {}).get("shared_missing", false)
		and not db.location_areas.has(area) and db.objects.has("qa_barrel"), "Turned off, its pieces wait in the save")
	check(plugins.set_enabled(new.id, true).is_empty() and not db.catalog["shared.qa-town.barrel"].get("shared_missing", false),
		"Turned on again, its pieces come back")
	await game.shutdown()
	await _close()
	await boot(profile)
	check(db.objects.has("qa_barrel") and db.objects.has("qa_old_desk") and not _installed("example.oldtown")
		and db.catalog.has("shared.qa-town.barrel") and not db.catalog["shared.qa-town.barrel"].get("shared_missing", false),
		"After a restart the new town and its pieces are back")
	check(game.plugins.remove_plugin(new.id).is_empty() and not db.catalog.get("shared.qa-town.barrel", {}).is_empty()
		and db.catalog["shared.qa-town.barrel"].get("shared_missing", false), "Removing the plugin takes its collection away")
	await game.shutdown()
	await _close()


func _installed(id: String) -> bool:
	return game.plugins.list_plugins().any(func(entry: Dictionary): return entry.id == id)


func _close() -> void:
	game.queue_free()
	game = null
	db = null
	await process_frame
	await process_frame


func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for name: String in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(name), to.path_join(name))
	for name: String in DirAccess.get_directories_at(from):
		_copy(from.path_join(name), to.path_join(name))


func _zip(path: String, manifest: Dictionary, files: Dictionary) -> bool:
	var zip := ZIPPacker.new()
	if zip.open(path) != OK: return false
	files["plugin.json"] = JSON.stringify(manifest).to_utf8_buffer()
	for name: String in files:
		if zip.start_file(name) != OK or zip.write_file(files[name]) != OK or zip.close_file() != OK:
			zip.close()
			return false
	return zip.close() == OK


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
