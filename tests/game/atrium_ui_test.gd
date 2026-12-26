extends SceneTree
## The Atrium town map, Gideon floor and read-only station windows (bundled puffin.atrium_ui).
const Game := preload("res://runtime/island.gd")
const AtriumUI := preload("res://plugins/bundled/atrium_ui/atrium_ui.gd")
const Town := preload("res://plugins/bundled/atrium_ui/town.gd")
const Stations := preload("res://plugins/bundled/atrium_ui/stations.gd")


## A stand-in for Gideon's feed. The write-shaped methods only count calls: the UI must never make one.
class FakeFeed extends Node:
	signal changed
	var data := {}
	var reads := 0
	var writes := 0

	func snapshot() -> Dictionary:
		reads += 1
		return data

	func complete(_id = null) -> void: writes += 1
	func reopen(_id = null) -> void: writes += 1
	func assign(_id = null, _who = null) -> void: writes += 1
	func timer(_id = null) -> void: writes += 1


var _app: Node
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_geometry()
	_routes()
	_search()
	_station_reading()
	var folder := ProjectSettings.globalize_path("user://atrium-ui-qa-%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(folder)
	var config := folder.path_join("qa.toml")
	var file := FileAccess.open(config, FileAccess.WRITE)
	file.store_string("[game.session]\ntutorial_enabled = false\nagent_tools_enabled = false\n[plugins]\ngideon_bay_enabled = true\n")
	file.close()
	OS.set_environment("NOOKEN_GAME_CONFIG", config)
	_app = Game.new()
	_app.qa_path = folder.path_join("Island")
	root.add_child(_app)
	await _app.started
	await _in_game()
	await _app.shutdown()
	print("QA checks ", _checks, " issues ", _failures)
	quit(1 if _failures else 0)


func _geometry() -> void:
	_check(Town.to_place(Vector2(3., 120.)).is_equal_approx(Vector2(-5.6, 74.4)), "Avenue 3 at z 120 is place (-5.6, 74.4), as the town drive map")
	_check(Town.to_place(Vector2(3., 69.)).is_equal_approx(Vector2(-5.6, 33.6)), "The Bay Bridge sits where the place has it")
	_check(Town.to_raw(Town.to_place(Vector2(-61., 204.))).is_equal_approx(Vector2(-61., 204.)), "Place and original coordinates round-trip")
	var lots := Town.lots()
	_check(lots.size() == 30 and lots[0].id == "A1" and lots[29].id == "F5", "Thirty plots, A1 to F5")
	var fuel := Town.find("C1")
	_check(fuel.name == "Bay Fuel" and Vector2(fuel.x, fuel.z) == Vector2(-13., 92.), "C1 is Bay Fuel beside avenue -29")
	_check(Town.find("F1").name == "Sunset Pier" and Town.find("B4").name == "Fort Beacon", "Plot names follow the original blocks")
	_check(Town.places().size() == 33, "The map knows 30 plots and 3 landmarks")
	var spots := {"Gideon Atrium": Vector2(3., 8.), "Office car park": Vector2(24., 11.), "Lighthouse Island": Vector2(3., 30.),
		"Bay Bridge": Vector2(3., 60.), "East Bridge": Vector2(35., 40.), "Gideon Airstrip": Vector2(43., 0.),
		"Office helipad": Vector2(23., -11.), "Palm Beach": Vector2(3., 90.), "Sunset Pier": Vector2(50., 90.),
		"Fort Beacon": Vector2(-50., 200.), "North Shore": Vector2(50., 200.), "East Beach": Vector2(60., 140.),
		"West Quay": Vector2(-60., 140.), "Old Town": Vector2(3., 140.)}
	for name: String in spots:
		_check(Town.district(spots[name].x, spots[name].y) == name, "District: " + name)
	_check(Town.nearest_street(fuel) == Vector2(3., 92.), "A plot's stop is on the avenue beside it")
	_check(Town.nearest_street(Town.find("F1")) == Vector2(67., 92.), "East plots stop on the avenue to their west")
	_check(Town.nearest_street(Town.OFFICE) == Vector2(3., 8.08), "Landmarks south of the bridge are their own stop")


func _on_roads(route: PackedVector2Array) -> bool:
	for i in range(1, route.size()):
		var a := route[i - 1]
		var b := route[i]
		if a.x == b.x or a.y == b.y: continue
		# The only bend off the grid is the office drive past the car park.
		if i == 1: continue
		if a.is_equal_approx(Vector2(13.8, 11.2)) and b.is_equal_approx(Vector2(10.9, 14.1)): continue
		if b.is_equal_approx(Vector2(13.8, 11.2)) and a.is_equal_approx(Vector2(10.9, 14.1)): continue
		return false
	return true


func _routes() -> void:
	var route := Town.directions(Vector2(Town.OFFICE.x, Town.OFFICE.z), Town.find("C1"))
	_check(route[0] == Vector2(3., 8.08) and route[route.size() - 1] == Vector2(3., 92.), "Office to Bay Fuel starts here and ends at its stop")
	_check(Vector2(3., 76.) in route, "The route crosses the Bay Bridge into town")
	_check(absf(Town.length(route) - (92. - 8.08)) < .01, "Office to Bay Fuel is %.1f m straight up the bridge road" % Town.length(route))
	var park := Town.directions(Vector2(24., 11.2), Town.find("F3"))
	_check(Vector2(Town.BRIDGE_X, 76.) in park, "From the car park the route takes the East Bridge")
	var home := Town.directions(Vector2(-61., 140.), Town.OFFICE)
	_check(Vector2(3., 76.) in home and home[home.size() - 1] == Vector2(3., 8.08), "From town back to the office over the Bay Bridge")
	var starts: Array[Vector2] = [Vector2(3., 8.08), Vector2(24., 11.2), Vector2(3., 47.), Vector2(35., 40.),
		Vector2(-80., 150.), Vector2(90., 230.), Vector2(10., 190.)]
	var all_good := true
	var all_end := true
	for start in starts:
		for p in Town.places():
			var steps := Town.directions(start, p)
			if not _on_roads(steps): all_good = false
			if steps[steps.size() - 1] != Town.nearest_street(p): all_end = false
	_check(all_good, "Every route from 7 starts to all 33 stops runs along the streets")
	_check(all_end, "Every route ends at the stop beside its place")


func _search() -> void:
	var names := Town.search("fuel").map(func(p: Dictionary) -> String: return p.name)
	_check(names == ["Bay Fuel", "Outpost Oil"], "Search finds both fuel plots %s" % str(names))
	_check(Town.search("b3").size() == 1 and Town.search("b3")[0].name == "Marlin Row", "Search by plot address")
	_check(Town.search("north shore").size() >= 4, "Search by district")
	_check(Town.search("lighthouse")[0].id == "light", "Search finds landmarks")
	_check(Town.search("zzz").is_empty() and Town.search("  ").size() == 33, "No match is empty; a blank search lists every stop")


func _station_reading() -> void:
	var today := Stations.find("today")
	var listed := {"today": [{"title": "Ship the town map", "company": "Puffin", "status": "Open"}, "Call the bank"]}
	var rows := Stations.items(listed, today)
	_check(rows.size() == 2 and Stations.title(rows[1]) == "Call the bank", "A plain list of rows and strings reads as rows")
	_check(Stations.detail(rows[0]) == "Puffin" and Stations.status(rows[0]) == "Open", "Rows show their company and status")
	var nested := {"today": {"date": "2026-12-22", "picks": [{"name": "Plan"}]}}
	_check(Stations.items(nested, today).size() == 1, "A record holding a list of picks reads its picks")
	var keyed := {"agents": {"a": {"name": "Moss"}, "b": {"name": "Pip"}}}
	_check(Stations.items(keyed, Stations.find("agents")).size() == 2, "A record of records reads as rows")
	_check(not Stations.online({}) and not Stations.online({"online": false, "today": []}) and Stations.online({"skills": []}),
		"An empty or offline snapshot is offline")
	_check(Stations.updated({"updated": 1000.}, 1030.) == "Updated just now"
		and Stations.updated({"updated": 1000.}, 1000. + 7200.) == "Updated 2 h ago", "Snapshot time reads as how long ago")
	_check(Stations.fields({"title": "T", "status": "Open", "notes": "N", "steps": [1, 2]})[0][0] == "Status", "Detail lists status first")


func _plugin() -> Node:
	return _app.plugins.plugin(AtriumUI.ID)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	_app.get_viewport().push_input(event, true)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	_app.get_viewport().push_input(event, true)
	await process_frame


func _frames(n: int) -> void:
	for i in n: await process_frame


## The travel card refreshes every 0.15 s, so wait real time rather than headless frames.
func _settle() -> void:
	await create_timer(.4).timeout
	await process_frame


func _in_game() -> void:
	var ui = _plugin()
	_check(ui != null, "The Atrium tools are a bundled plugin, on by default")
	if not ui: return
	_check(_app.pages.has(AtriumUI.MAP) and _app.pages.has(AtriumUI.FLOOR) and _app.pages.has(AtriumUI.STATION),
		"It adds the town map, floor and station pages")
	# Away from the Atrium the keys stay free and the pages refuse to open.
	_check(not ui.in_atrium(), "The home island is not the Atrium")
	await _key(AtriumUI.MAP_KEY)
	_check(_app.mode == "", "N does nothing outside the Atrium")
	_app.plugins.call_hook(&"hud_action", [AtriumUI.MAP])
	_check(_app.mode == "", "The top-bar Town map control only toasts outside the Atrium")
	_app.open(AtriumUI.MAP)
	_check(_app.mode != AtriumUI.MAP, "The map page refuses to open outside the Atrium")
	await _settle()
	var card = _app.ui.play_top.find_child("AtriumTravel", true, false)
	_check(card == null or not card.visible, "No travel card outside the Atrium")

	ui.assume_atrium = true
	# The Gideon floor is off in the game until the separate Gideon plugin.
	await _key(AtriumUI.FLOOR_KEY)
	_check(_app.mode == "" and not ui._hud_actions().has(AtriumUI.FLOOR), "G and the Gideon floor are off by default")
	var office: Node = _app.plugins.plugin("puffin.atrium_gideon")
	_check(office != null and office.get("feed") == null and not office.has_method("snapshot")
		and office.find_children("*", "", false).all(func(n: Node) -> bool: return not n.has_method("snapshot")),
		"The Atrium board offers no Gideon feed to the floor")
	_check(not str(AtriumUI.MANIFEST.description).contains("Gideon"), "The plugin list never names Gideon")
	ui.gideon_floor = true
	_app.stage.arrive(_app.db.area, Town.to_place(Vector2(3., 2.)), 0.)
	await _settle()
	card = _app.ui.play_top.find_child("AtriumTravel", true, false)
	_check(not ui.outside_office() and (card == null or not card.visible), "Inside the office there is no travel card, as in the original " + str(ui.you()))
	_app.stage.arrive(_app.db.area, Town.to_place(Vector2(3., 40.)), 0.)
	await _settle()
	card = _app.ui.play_top.find_child("AtriumTravel", true, false)
	_check(card != null and card.visible, "The travel card shows once you're out in the town " + str(ui.you()))
	_check(card != null and _app.get_viewport().get_visible_rect().encloses(card.get_global_rect()),
		"The travel card sits on screen " + (str(card.get_global_rect()) if card else ""))
	_check(card != null and card.find_child("TravelMap", true, false) != null and card.find_child("TravelFloor", true, false) != null,
		"The travel card has Map and Gideon buttons")
	await _key(AtriumUI.MAP_KEY)
	_check(_app.mode == AtriumUI.MAP, "N opens the town map in the Atrium")
	var overlay: Node = _app.ui.overlay
	var places: Node = overlay.find_child("MapPlaces", true, false)
	_check(places != null and places.get_child_count() == 33, "The map lists all 33 stops")
	var search := overlay.find_child("MapSearch", true, false) as LineEdit
	search.text = "fuel"
	search.text_changed.emit(search.text)
	await process_frame
	var shown := places.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion())
	_check(shown.size() == 2 and shown[0].name == "Place_C1", "Searching fuel leaves Bay Fuel and Outpost Oil")
	_press(overlay, "Place_C1")
	var picked := overlay.find_child("Place_C1", true, false) as Button
	var picked_label := picked.find_children("*", "Label", true, false)[0] as Label if picked else null
	_check(picked_label != null and picked_label.get_theme_color(&"font_color") == picked.get_theme_color(&"font_color"),
		"The chosen place's name uses the selected row's own text colour, so it stays readable under a skin")
	var route_card: Node = overlay.find_child("MapRoute", true, false)
	var route_text := " ".join(route_card.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	_check("Bay Fuel" in route_text and "m by road" in route_text and "C1" in route_text, "Choosing Bay Fuel shows its road distance: " + route_text)
	var chart = overlay.find_child("MapChart", true, false)
	_check(chart.selected == "C1" and chart.route.size() >= 2, "The chart draws the route to Bay Fuel")
	await process_frame
	var at: Vector2 = chart.marker_point("F1")
	_check(chart.marker_at(at) == "F1", "Clicking Sunset Pier's marker picks it")
	_check(overlay.find_child("MapWalk", true, false) != null and overlay.find_child("MapGo", true, false) != null,
		"On foot the map offers Walk there and Go there")
	_press(overlay, "MapSetRoute")
	_check(ui.destination == "C1" and _app.mode == "", "Set route keeps Bay Fuel as the destination and closes the map")
	await _settle()
	var next: Array = card.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return "Bay Fuel" in l.text)
	_check(next.size() == 1 and next[0].is_visible_in_tree(), "The travel card shows the distance to Bay Fuel")
	await _key(AtriumUI.MAP_KEY)
	await _key(AtriumUI.MAP_KEY)
	_check(_app.mode == "", "N closes the map again")

	# Gideon offline: no feed anywhere.
	await _key(AtriumUI.FLOOR_KEY)
	_check(_app.mode == AtriumUI.FLOOR, "G opens the Gideon floor in the Atrium")
	_check(overlay.find_child("GideonOffline", true, false) != null, "Without Gideon's feed the floor says Gideon offline")
	_app.open(AtriumUI.STATION, {"station": "today"})
	_check(overlay.find_child("GideonOffline", true, false) != null, "A station window says Gideon offline too")
	_app.close_all()

	var feed := FakeFeed.new()
	root.add_child(feed)
	feed.data = {"updated": Time.get_unix_time_from_system() - 300.,
		"today": [{"title": "Ship the town map", "company": "Puffin", "status": "Open", "notes": "Read only"},
			{"title": "Call the bank", "company": "Harbor", "status": "Waiting"}],
		"needs": [{"title": "Approve the Puffin build"}], "documents": [], "skills": [{"name": "deploy"}],
		"agents": [{"name": "Moss", "state": "Working"}, {"name": "Pip", "state": "Idle"}]}
	ui.feed_override = feed
	_app.open(AtriumUI.FLOOR)
	_check(overlay.find_child("GideonOffline", true, false) == null, "With a feed the floor is online")
	for id in ["today", "needs", "documents", "skills", "agents"]:
		_check(overlay.find_child("Station_" + id, true, false) != null, "The floor lists the %s station" % id)
	var labels := " ".join(overlay.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	_check("Updated 5 min ago" in labels, "The floor says how fresh Gideon's data is")
	_press(overlay, "Station_today")
	_check(_app.mode == AtriumUI.STATION, "A station row opens its window")
	var rows: Node = overlay.find_child("StationRows", true, false)
	_check(rows != null and rows.find_child("Row_0", false, false) != null and rows.find_child("Row_1", false, false) != null,
		"Morning briefing lists today's two items")
	_check(overlay.find_child("StationReadOnly", true, false) != null, "The station window says it is read-only")
	_press(overlay, "Row_0")
	await process_frame
	var detail: Node = overlay.find_child("StationDetail", true, false)
	var detail_text := " ".join(detail.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)) if detail else ""
	_check("Ship the town map" in detail_text and "Read only" in detail_text, "A row opens its read-only detail")
	_check(detail == null or detail.find_children("*", "Button", true, false).is_empty(), "The detail has no buttons that act on Gideon")
	_press(overlay, "StationBack")
	await process_frame
	feed.data.today.append({"title": "A third thing"})
	feed.changed.emit()
	await process_frame
	_check(rows.find_child("Row_2", false, false) != null, "The station window follows the feed when it changes")
	_check(feed.writes == 0 and feed.reads > 0, "Station windows only read Gideon (%d reads, %d writes)" % [feed.reads, feed.writes])
	_app.close_all()

	# Turning the plugin off removes its pages and the travel card.
	_check(_app.plugins.set_enabled(AtriumUI.ID, false).is_empty(), "The Atrium tools can be turned off")
	await _frames(3)
	_check(not _app.pages.has(AtriumUI.MAP) and not is_instance_valid(card), "Turning them off removes the map and the travel card")
	_check(_app.plugins.set_enabled(AtriumUI.ID, true).is_empty() and _plugin() != null, "And on again")


func _press(parent: Node, name: String) -> void:
	var button := parent.find_child(name, true, false) as Button if is_instance_valid(parent) else null
	_check(button != null, "Show " + name)
	if button: button.pressed.emit()


func _check(ok: bool, note: String) -> void:
	_checks += 1
	if ok: print("PASS ", note)
	else:
		_failures += 1
		printerr("FAIL ", note)
