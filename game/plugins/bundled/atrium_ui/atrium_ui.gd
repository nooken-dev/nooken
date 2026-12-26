extends Node
## The Atrium's own tools, as in the Gideon Atrium app: the Gideon Bay town map with search,
## "you are here" and road routes (walk or go there), and a Gideon floor directory with
## read-only station windows. Only in the Atrium place. Gideon data is only ever read.

const ID := "puffin.atrium_ui"
const MANIFEST := {"id": ID, "name": "Atrium town map and stations", "version": "1.0.0", "min_game_version": "1.6.0",
	"description": "In the Atrium: N opens the town map, with search and routes.",
	"permissions": []}
const BADGE := "travel"
const Town := preload("town.gd")
const Chart := preload("chart.gd")
const Stations := preload("stations.gd")
const U := preload("res://ui/paint.gd")
const MAP := "atrium_map"
const FLOOR := "atrium_floor"
const STATION := "atrium_station"
const MAP_KEY := KEY_N
const FLOOR_KEY := KEY_G
## The floor (G) and its stations wait for the separate Gideon plugin: base Nooken has no such view, so
## they stay off in the game. The Atrium's board, desk screens and penguins use Nooken's own data.
var gideon_floor := false
## Below this window width the map stacks the chart over the list and the travel card drops its chart.
const NARROW := 900.
## The office's front wall in the original's metres; the travel card stays hidden indoors.
const OFFICE_EDGE := 11.
const SHORTCUTS := [["N", "Town map, search and routes"], ["G", "Gideon floor and stations"],
	["W A S D", "Walk, or drive a vehicle"], ["Shift", "Run"], ["E", "Use, or get in and out of a vehicle"],
	["Z", "Switch character"], ["P", "Go to the piano and sit · A–K play, T the tune, Esc stands up"],
	["K", "Draw or sheathe the practice sword"], ["B", "Build"], ["Home", "Return home"], ["Esc", "Close"]]

var _app
var _manager
## The stop the route leads to, if one is set.
var destination := ""
## Tests can stand in for the Atrium place and for Gideon's feed.
var assume_atrium := false
var feed_override: Object
var _feed: Object
var _feed_scan := 0.
var _legs: Array[Vector2] = []
var _leg_starting := false
var _card: PanelContainer
var _mini: Control
var _card_where: Label
var _card_next: Label
var _tick := 0.
var _map := {}
var _station := {}


func activate(app, manager) -> void:
	_app = app
	_manager = manager
	manager.register_page(ID, MAP, _draw_map)
	manager.register_page(ID, FLOOR, _draw_floor)
	manager.register_page(ID, STATION, _draw_station)
	manager.add_hook(ID, &"take_keys", _keys)
	manager.add_hook(ID, &"panel_shortcut", _panel_keys)
	manager.add_hook(ID, &"hud_actions", _hud_actions)
	manager.add_hook(ID, &"hud_action", _hud_action)
	var path = app.stage.footpath
	path.route_ended.connect(_leg_ended)
	path.blocked.connect(_leg_blocked)


func deactivate() -> void:
	_legs.clear()
	_watch_feed(null)
	if _app and is_instance_valid(_app.stage.footpath):
		var path = _app.stage.footpath
		if path.route_ended.is_connected(_leg_ended): path.route_ended.disconnect(_leg_ended)
		if path.blocked.is_connected(_leg_blocked): path.blocked.disconnect(_leg_blocked)
	if is_instance_valid(_card): _card.queue_free()


# --- Where the player is -------------------------------------------------------------------

func in_atrium() -> bool:
	if assume_atrium: return true
	if not _app or not _app.db: return false
	return _app.db.location_of(_app.db.area) == Town.PLACE


## The player (or their vehicle) in the original's metres.
func you() -> Vector2:
	var d = _app.stage.driving
	var at: Vector2 = d.position if d.active else _app.db.player
	return Town.to_raw(at)


func facing() -> float:
	var d = _app.stage.driving
	return d.heading if d.active else float(_app.db.heading)


## As in the original, the travel card shows once you leave the office (z past 11 m) or drive.
func outside_office() -> bool:
	return you().y > OFFICE_EDGE


func route_to(id: String) -> PackedVector2Array:
	var stop := Town.find(id)
	return Town.directions(you(), stop) if stop else PackedVector2Array()


## Metres in Nooken (the town is scaled by 0.8), for what the player sees.
func metres(route: PackedVector2Array) -> int:
	return ceili(Town.length(route) * Town.SCALE)


func at_stop(id: String) -> bool:
	var stop := Town.find(id)
	return not stop.is_empty() and Town.nearest_street(stop).distance_to(you()) < 4.


## Narrow below 900 px or on a portrait screen. Nooken keeps a wide canvas on a phone-width window and
## scales it down, so a portrait screen counts as narrow even when the canvas is wide.
func narrow_screen() -> bool:
	var size: Vector2 = _app.get_viewport().get_visible_rect().size
	return size.x < NARROW or size.x < size.y


## Desktop windows keep their size; on a narrow screen they fill it, as the original's phone layout does.
func _window_size(w: int, h: int) -> Vector2i:
	return Vector2i(100000, 100000) if narrow_screen() else Vector2i(w, h)


# --- Keys and controls ---------------------------------------------------------------------

func _keys(event: InputEventKey) -> bool:
	if event.echo or event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed: return false
	if event.keycode != MAP_KEY and (event.keycode != FLOOR_KEY or not gideon_floor): return false
	# Seated at the piano G is a note, and on a toilet or a swing the map waits.
	if not in_atrium() or _manager.walking_held(): return false
	_app.open(MAP if event.keycode == MAP_KEY else FLOOR)
	return true


## N and G close their own page again, as M did in the original.
func _panel_keys(event: InputEvent) -> bool:
	if not event is InputEventKey or not event.pressed or event.echo: return false
	var focused: Control = _app.get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit: return false
	if event.keycode == MAP_KEY and _app.mode == MAP or event.keycode == FLOOR_KEY and _app.mode in [FLOOR, STATION]:
		_app.close_all()
		return true
	return false


func _hud_actions() -> Dictionary:
	if not gideon_floor: return {MAP: ["Town map", "location", "N"]}
	return {MAP: ["Town map", "location", "N"], FLOOR: ["Gideon floor", "board", "G"]}


func _hud_action(id: String) -> bool:
	if id != MAP and (id != FLOOR or not gideon_floor): return false
	if not in_atrium():
		_app.toast(L10n.text("The town map is in the Atrium."), "location")
		return true
	_app.open(id)
	return true


# --- The travel card: a small chart that follows you, with the map and floor buttons ---------

func _process(delta: float) -> void:
	_feed_scan -= delta
	_tick -= delta
	if _tick > 0.: return
	_tick = .15
	if not _app or not _app.ui or not _app.ui.play_top: return
	var show: bool = in_atrium() and _app.mode == "" and (_app.stage.driving.active or outside_office())
	if show and not is_instance_valid(_card): _build_card()
	if not is_instance_valid(_card): return
	_card.visible = show
	if show: _refresh_card()


func _build_card() -> void:
	_card = U.sheet(_app.ui.play_top, U.PAPER, U.R_GROUP, U.SM, U.SM)
	_card.name = "AtriumTravel"
	_manager.own(ID, _card)
	var body := U.col(_card, U.SM)
	var chart := Chart.new()
	chart.mini = true
	chart.name = "TravelChart"
	chart.custom_minimum_size = Vector2(196, 132)
	var frame := U.sheet(body, U.WHITE, U.R_CARD, 0, 0)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_child(chart)
	_mini = chart
	var open_map := Button.new()
	open_map.flat = true
	open_map.name = "TravelOpenMap"
	open_map.tooltip_text = L10n.text("Town map    N")
	open_map.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open_map.pressed.connect(_app.open.bind(MAP))
	frame.add_child(open_map)
	var where := U.row(body, U.XS)
	U.inset_x(where, U.XS)
	U.glyph(where, "location", U.ICON_SM, U.PINE)
	_card_where = U.trim(U.txt(where, "", U.SMALL, U.INK, U.HEAVY))
	U.stretch(_card_where)
	_card_next = U.txt(body, "", U.CAPTION, U.SOFT, U.STRONG)
	U.inset_x(_card_next, U.XS)
	U.trim(_card_next)
	var buttons := U.row(body, U.XS)
	var map := U.button(buttons, L10n.text("Map  N"), _app.open.bind(MAP), U.FOG, U.INK, "location", U.COMPACT)
	map.name = "TravelMap"
	U.stretch(map)
	var floor := U.button(buttons, L10n.text("Gideon  G"), _app.open.bind(FLOOR), U.FOG, U.INK, "board", U.COMPACT)
	floor.name = "TravelFloor"
	U.stretch(floor)
	floor.visible = gideon_floor


func _refresh_card() -> void:
	var narrow := narrow_screen()
	_mini.get_parent().visible = not narrow
	var here := you()
	var route := route_to(destination) if destination else PackedVector2Array()
	_mini.show_state(here, facing(), destination, route)
	_card_where.text = Town.district(here.x, here.y)
	var stop := Town.find(destination)
	_card_next.visible = not stop.is_empty()
	if stop:
		_card_next.text = (L10n.text("Arrived  ·  %s") % stop.name if at_stop(destination) else L10n.text("%d m  ·  %s") % [metres(route), stop.name])
	var width: float = float(U.px(U.WIDE)) if not narrow else 0.
	var top := float(U.px(U.XL))
	var band: Control = _app.ui.play_top
	var right_edge: float = band.size.x
	for rect: Rect2 in _top_right_controls(band):
		if rect.position.y < 220. and rect.end.x > right_edge - 300.: top = maxf(top, rect.end.y + U.px(U.SM))
	U.anchor(_card, Control.PRESET_TOP_RIGHT, Vector2(width, 0.), Vector2(-U.px(U.XL), top))
	# A phone-width window shrinks the whole canvas; draw the card at a readable size from its corner, as the bars do.
	var density := maxf(.01, _app.get_viewport().get_final_transform().get_scale().y)
	_card.pivot_offset = Vector2(_card.size.x, 0.)
	_card.scale = Vector2.ONE * (clampf(.6 / density, 1., 3.) if narrow else 1.)


## What already sits in the top band, in its coordinates: the stock controls, the pieces inside
## full-screen layers (such as the bar HUD's), and the widget column (agents and the like).
func _top_right_controls(band: Control) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var to_band := band.get_global_transform().affine_inverse()
	var candidates: Array = band.get_children()
	var widgets: Variant = _app.ui.get("widgets")
	if widgets is Control: candidates.append(widgets)
	while not candidates.is_empty():
		var child = candidates.pop_front()
		if child == _card or not child is Control or not child.is_visible_in_tree(): continue
		var rect: Rect2 = to_band * child.get_global_rect()
		# A layer that covers the screen is not itself in the way; what it holds may be.
		if rect.size.y > band.size.y * .5 or rect.size.x > band.size.x * .6:
			candidates.append_array(child.get_children())
			continue
		if rect.has_area(): rects.append(rect)
	return rects


# --- Town map ------------------------------------------------------------------------------

func _draw_map(params: Dictionary) -> void:
	if not in_atrium():
		_app.back()
		return
	_map.clear()
	var chosen: String = params.get("id", destination if destination else "")
	if not Town.find(chosen): chosen = "C1"
	_map.selected = chosen
	var here := you()
	var box: VBoxContainer = _app.ui.window("Town map", _window_size(1120, 740).x, _window_size(1120, 740).y, L10n.text("Gideon Bay  ·  You’re in %s") % Town.district(here.x, here.y))
	var split := BoxContainer.new()
	split.name = "AtriumMap"
	U.separation(split, U.LG)
	box.add_child(split)
	U.stretch(split, true)
	var chart := Chart.new()
	chart.name = "MapChart"
	chart.custom_minimum_size = Vector2(240, 220)
	var frame := U.sheet(split, U.WHITE, U.R_CARD, 0, 0)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	U.stretch(frame, true)
	frame.size_flags_stretch_ratio = 1.6
	frame.add_child(chart)
	chart.chosen.connect(_pick)
	var side := U.col(split, U.MD)
	side.name = "MapSide"
	U.stretch(side, true)
	var search := U.input(side, L10n.text("Find a place or plot"))
	search.name = "MapSearch"
	search.text_changed.connect(func(_t: String): _fill_places())
	var scroll := U.scroll(side)
	U.stretch(scroll, true)
	var list := U.col(scroll, U.XXS)
	list.name = "MapPlaces"
	U.stretch(list)
	var card := U.sheet(side, U.WHITE, U.R_CARD, U.LG, U.MD)
	card.name = "MapRoute"
	var info := U.col(card, U.SM)
	var head := U.row(info, U.SM)
	var icon := U.glyph(head, "location", U.ICON_MD, U.PINE)
	var name := U.trim(U.txt(head, "", U.HEADING, U.INK, U.HEAVY))
	U.stretch(name)
	var where := U.wrap(U.txt(info, "", U.SMALL, U.SOFT, U.STRONG))
	var warning := U.wrap(U.txt(info, "", U.SMALL, U.CORAL, U.HEAVY))
	warning.name = "MapWarning"
	var actions := HFlowContainer.new()
	U.separation(actions, U.SM, &"h_separation")
	U.separation(actions, U.SM, &"v_separation")
	info.add_child(actions)
	_map.merge({"chart": chart, "search": search, "list": list, "icon": icon, "name": name, "where": where,
		"warning": warning, "actions": actions, "split": split, "frame": frame, "side": side}, true)
	var layout := func():
		if not is_instance_valid(split): return
		var narrow := narrow_screen()
		split.vertical = narrow
		side.custom_minimum_size.x = 0. if narrow else U.px(U.PICKER)
		frame.custom_minimum_size.y = maxf(220., box.size.y * .46) if narrow else 0.
	box.resized.connect(layout)
	layout.call()
	_fill_places()
	_show_choice()


func _fill_places() -> void:
	if not is_instance_valid(_map.get("list")): return
	var list: VBoxContainer = _map.list
	_clear(list)
	var found := Town.search(_map.search.text)
	for p in found:
		var row := U.button(list, "", _pick.bind(p.id), U.FACE, U.INK, "", U.TOOL)
		row.name = "Place_" + p.id
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var line := U.row(row, U.SM)
		U.fill(line)
		U.inset_x(line, U.SM)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		U.glyph(line, Town.glyph(p), U.ICON_SM, Town.colour(p))
		var words := U.trim(U.txt(line, p.name, U.BODY, U.INK, U.STRONG))
		U.stretch(words)
		U.txt(line, p.id if p.has("kind") else Town.district(p.x, p.z), U.CAPTION, U.SOFT, U.STRONG).set_meta(&"ink", U.SOFT)
		for c in line.get_children(): if c is Control: c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mark(row, p.id == _map.selected)
	if found.is_empty():
		U.wrap(U.txt(list, L10n.text("No matching places."), U.BODY, U.SOFT))


## Selected rows take the button's own selected ink, labels included, so a skin's choice colours stay readable.
static func _mark(row: Button, active: bool) -> void:
	U.set_choice(row, active, false)
	for label: Label in row.find_children("*", "Label", true, false):
		if not label.has_meta(&"ink"): label.set_meta(&"ink", U.INK)
		if active: U.bind_appearance(label, ^"theme_override_colors/font_color", row.get_theme_color.bind(&"font_color"))
		else: U.font_color(label, label.get_meta(&"ink"))


func _pick(id: String) -> void:
	if not Town.find(id) or not is_instance_valid(_map.get("list")): return
	_map.selected = id
	for row in _map.list.get_children():
		if row is Button: _mark(row, row.name == "Place_" + id)
	_show_choice()


func _show_choice() -> void:
	var id: String = _map.selected
	var stop := Town.find(id)
	var route := route_to(id)
	_map.chart.show_state(you(), facing(), id, route)
	U.glyph_icon(_map.icon, Town.glyph(stop), Town.colour(stop))
	_map["name"].text = stop.name
	var parts: PackedStringArray = [Town.district(stop.x, stop.z)]
	parts.append(L10n.text("You’re here") if at_stop(id) else L10n.text("%d m by road") % metres(route))
	if stop.has("kind"): parts.append(stop.id)
	_map.where.text = "  ·  ".join(parts)
	_map.warning.text = _map.get("warning_text", "")
	_map.warning.visible = not _map.warning.text.is_empty()
	var actions: Control = _map.actions
	_clear(actions)
	var d = _app.stage.driving
	U.button(actions, L10n.text("Set route"), _follow.bind("route"), U.FOG, U.INK, "pin", U.TOOL).name = "MapSetRoute"
	if d.active and d.airborne():
		U.wrap(U.txt(actions, L10n.text("Land to travel there. The route stays on your chart."), U.CAPTION, U.SOFT))
		return
	if not d.active:
		U.button(actions, L10n.text("Walk there"), _follow.bind("walk"), U.FOG, U.INK, "forward", U.TOOL).name = "MapWalk"
	U.button(actions, L10n.text("Drive there") if d.active else L10n.text("Go there"), _follow.bind("go"), U.PINE, U.WHITE, "right", U.TOOL).name = "MapGo"


func _warn(text: String) -> void:
	_map.warning_text = text
	_show_choice()
	_map.erase("warning_text")


## Set the route, walk it leg by leg, or arrive at its last stop at once (vehicle and all).
func _follow(how: String) -> void:
	var id: String = _map.get("selected", "")
	if not Town.find(id): return
	if how == "walk":
		# Closing the map stops any walk, so start walking once it is closed.
		_app.close_all()
		_walk_after_close.call_deferred(id)
		return
	var problem := travel(id, how)
	if problem:
		_warn(problem)
		return
	_app.close_all()


func _walk_after_close(id: String) -> void:
	var problem := travel(id, "walk")
	if problem: _app.toast(problem, "location")


func travel(id: String, how: String) -> String:
	var stop := Town.find(id)
	if not stop: return L10n.text("Choose a place first.")
	destination = id
	_legs.clear()
	if how == "route": return ""
	var route := route_to(id)
	var goal := Town.to_place(Town.nearest_street(stop))
	if how == "walk":
		if _app.stage.driving.active: return L10n.text("Get out of the vehicle to walk.")
		for i in range(1, route.size()): _legs.append(Town.to_place(route[i]))
		if _legs.is_empty(): return ""
		if not _next_leg():
			_legs.clear()
			return L10n.text("There’s no way to walk there from here. Try Go there.")
		return ""
	var yaw := facing()
	if route.size() > 1:
		var last := route[route.size() - 1] - route[route.size() - 2]
		if last.length() > .01: yaw = atan2(last.x, last.y)
	var d = _app.stage.driving
	if d.active:
		if d.airborne(): return L10n.text("Land to travel there.")
		for nudge: float in [0., 2.5, -2.5, 5., -5.]:
			var spot := goal + Vector2(sin(yaw), cos(yaw)) * nudge
			if d.clear(_app.stage, spot, yaw):
				d.position = spot
				d.heading = yaw
				d.speed = 0.
				_app.stage.orbit = yaw + PI
				_app.stage.snap_view()
				return ""
		return L10n.text("That stop is occupied. Set a route instead.")
	_app.stage.arrive(_app.db.area, goal, yaw)
	return ""


func _next_leg() -> bool:
	if _legs.is_empty(): return false
	_leg_starting = true
	var ok: bool = _app.stage.footpath.go(_legs[0], true)
	_leg_starting = false
	return ok


func _leg_ended(arrived: bool) -> void:
	if _leg_starting or _legs.is_empty(): return
	if not arrived:
		_legs.clear()
		return
	_legs.remove_at(0)
	if _legs.is_empty():
		var stop := Town.find(destination)
		if stop: _app.toast(L10n.text("You’re at %s.") % stop.name, "location")
		return
	_continue.call_deferred()


func _continue() -> void:
	if _legs.is_empty(): return
	if not _next_leg():
		_legs.clear()
		_app.toast(L10n.text("The walk stopped. The route is still on your chart."), "location")


func _leg_blocked(_message: String) -> void:
	if not _leg_starting: _legs.clear()


func walking_route() -> bool:
	return not _legs.is_empty()


## Empty a list now, so rebuilt rows keep their names.
static func _clear(list: Node) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()


# --- Gideon floor and stations (read only) -------------------------------------------------

func feed() -> Object:
	if Stations.is_feed(feed_override):
		_watch_feed(feed_override)
		return feed_override
	if Stations.is_feed(_feed): return _feed
	if _feed_scan > 0. or not _manager: return null
	_feed_scan = 2.
	for entry: Dictionary in _manager.list_plugins():
		if entry.id == ID or not entry.get("active", false): continue
		var found := _feed_in(_manager.plugin(entry.id))
		if found:
			_watch_feed(found)
			return found
	return null


static func _feed_in(node: Object) -> Object:
	if not is_instance_valid(node): return null
	if node.has_method("snapshot"): return node
	var held: Variant = node.get("feed")
	if Stations.is_feed(held): return held
	if node is Node:
		for child: Node in node.get_children():
			if child.has_method("snapshot"): return child
	return null


func _watch_feed(next: Object) -> void:
	if next == _feed: return
	if Stations.is_feed(_feed) and _feed.has_signal("changed") and _feed.changed.is_connected(_feed_changed):
		_feed.changed.disconnect(_feed_changed)
	_feed = next
	if Stations.is_feed(_feed) and _feed.has_signal("changed"):
		_feed.changed.connect(_feed_changed)


func snapshot() -> Dictionary:
	var source := feed()
	if not source: return {}
	var data: Variant = source.snapshot()
	return data if data is Dictionary else {}


func _feed_changed(_a = null) -> void:
	if not _app: return
	if _app.mode == FLOOR: _app.open(FLOOR, {}, false)
	elif _app.mode == STATION and is_instance_valid(_station.get("list")): _fill_station()


func _offline(parent: Control) -> void:
	var card := U.sheet(parent, U.WHITE, U.R_CARD, U.LG, U.LG)
	card.name = "GideonOffline"
	var row := U.row(card, U.MD)
	U.glyph(row, "power", U.ICON_LG, U.CORAL)
	var words := U.col(row, U.XXS)
	U.stretch(words)
	U.txt(words, L10n.text("Gideon offline"), U.HEADING, U.INK, U.HEAVY)
	U.wrap(U.txt(words, L10n.text("Nooken can’t reach Gideon right now. The stations fill in again when it’s back. Nothing here changes Gideon."), U.SMALL, U.SOFT, U.STRONG))


func _draw_floor(_params: Dictionary) -> void:
	if not in_atrium():
		_app.back()
		return
	var data := snapshot()
	var live := Stations.online(data)
	var note := Stations.updated(data) if live else "Gideon offline"
	var box: VBoxContainer = _app.ui.window("Gideon floor", _window_size(700, 720).x, _window_size(700, 720).y, "Read-only  ·  " + note if note else "Read-only")
	box.name = "AtriumFloor"
	var search := U.input(box, L10n.text("Find a station or a shortcut"))
	search.name = "FloorSearch"
	var scroll := U.scroll(box)
	U.stretch(scroll, true)
	var list := U.col(scroll, U.MD)
	U.stretch(list)
	var fill := func():
		_clear(list)
		var query: String = search.text.strip_edges().to_lower()
		if not live: _offline(list)
		var heading := U.txt(list, L10n.text("Stations"), U.SMALL, U.SOFT, U.HEAVY)
		var shown := 0
		for s: Dictionary in Stations.LIST:
			if query and not query in (s.name + " " + s.title + " " + s.verb).to_lower(): continue
			var count := Stations.items(data, s).size()
			_station_row(list, s, ("%s  ·  %d" % [s.verb, count]) if live else s.verb)
			shown += 1
		heading.visible = shown > 0
		if not query or query in "town map routes":
			U.txt(list, L10n.text("Town"), U.SMALL, U.SOFT, U.HEAVY)
			var map := _station_row(list, {"id": "map", "name": "Town map", "glyph": "location"}, "Search Gideon Bay and set a route", "N")
			map.pressed.connect(_app.open.bind(MAP))
		var keys := SHORTCUTS.filter(func(k: Array) -> bool: return not query or query in (k[0] + " " + k[1]).to_lower())
		if keys:
			U.txt(list, L10n.text("Controls"), U.SMALL, U.SOFT, U.HEAVY)
			var sheet := U.sheet(list, U.WHITE, U.R_CARD, U.LG, U.MD)
			var grid := U.grid(sheet, 2, U.SM)
			for k: Array in keys:
				U.key(grid, k[0])
				U.wrap(U.txt(grid, k[1], U.BODY, U.INK, U.STRONG)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t: String): fill.call())
	fill.call()


func _station_row(list: Control, s: Dictionary, line: String, key := "") -> Button:
	var open: Callable = Callable() if s.id == "map" else _app.open.bind(STATION, {"station": s.id})
	var row := U.button(list, "", open, U.FACE, U.INK, "", U.LARGE)
	row.name = "Station_" + s.id
	var body := U.row(row, U.MD)
	U.fill(body)
	U.inset_x(body, U.LG)
	U.glyph(body, s.glyph, U.ICON_MD, U.PINE)
	var words := U.col(body, 0)
	U.stretch(words)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	U.trim(U.txt(words, s.name, U.BODY, U.INK, U.HEAVY))
	U.trim(U.txt(words, line, U.SMALL, U.SOFT, U.STRONG))
	if key: U.key(body, key)
	else: U.glyph(body, "right", U.ICON_SM, U.SOFT)
	for c in body.find_children("*", "Control", true, false): c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fit_row(row, body)
	return row


## Two-line rows grow to their text, with the same breathing room as a large button.
static func _fit_row(row: Button, body: Control) -> void:
	var fit := func():
		if is_instance_valid(row) and is_instance_valid(body):
			row.custom_minimum_size.y = maxf(U.px(U.LARGE), body.get_combined_minimum_size().y + 2. * U.px(U.MD))
	body.minimum_size_changed.connect(fit)
	fit.call()


func _draw_station(params: Dictionary) -> void:
	var s := Stations.find(params.get("station", ""))
	if not in_atrium() or s.is_empty():
		_app.back()
		return
	_station = {"def": s, "row": -1}
	var data := snapshot()
	var live := Stations.online(data)
	var sub: String = s.verb + ("  ·  " + Stations.updated(data) if live and Stations.updated(data) else "")
	var box: VBoxContainer = _app.ui.window(s.name, _window_size(760, 720).x, _window_size(760, 720).y, sub)
	box.name = "AtriumStation"
	var search := U.input(box, L10n.text("Search %s") % s.title.to_lower())
	search.name = "StationSearch"
	search.text_changed.connect(func(_t: String):
		_station.row = -1
		_fill_station())
	var scroll := U.scroll(box)
	U.stretch(scroll, true)
	var list := U.col(scroll, U.SM)
	list.name = "StationRows"
	U.stretch(list)
	var foot := U.txt(box, L10n.text("Read-only view of Gideon. Open Gideon to change anything."), U.CAPTION, U.SOFT, U.STRONG)
	foot.name = "StationReadOnly"
	_station.merge({"search": search, "list": list, "scroll": scroll})
	_fill_station()


func _fill_station() -> void:
	var list: VBoxContainer = _station.list
	_clear(list)
	var s: Dictionary = _station.def
	var data := snapshot()
	if not Stations.online(data):
		_station.search.visible = false
		_offline(list)
		return
	_station.search.visible = true
	var rows := Stations.items(data, s)
	if _station.row >= 0 and _station.row < rows.size():
		_detail(list, rows[_station.row])
		return
	var query: String = _station.search.text
	var shown := 0
	for i in rows.size():
		var row: Dictionary = rows[i]
		if not Stations.matches(row, query): continue
		shown += 1
		var card := U.button(list, "", _open_row.bind(i), U.WHITE, U.INK, "", U.LARGE)
		card.name = "Row_%d" % i
		var body := U.row(card, U.MD)
		U.fill(body)
		U.inset_x(body, U.LG)
		var words := U.col(body, 0)
		U.stretch(words)
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		U.trim(U.txt(words, Stations.title(row), U.BODY, U.INK, U.HEAVY))
		var more := Stations.detail(row)
		if more: U.trim(U.txt(words, more, U.SMALL, U.SOFT, U.STRONG))
		var state := Stations.status(row)
		if state: U.badge(body, state, U.FOG, U.INK, U.CAPTION)
		U.glyph(body, "right", U.ICON_SM, U.SOFT)
		for c in card.find_children("*", "Control", true, false): c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fit_row(card, body)
	if shown == 0:
		U.wrap(U.txt(list, s.empty if query.strip_edges().is_empty() else L10n.text("Nothing matches that search."), U.BODY, U.SOFT))


func _open_row(index: int) -> void:
	_station.row = index
	_fill_station()


func _detail(list: VBoxContainer, row: Dictionary) -> void:
	var back := U.button(list, L10n.text("All %s") % _station.def.title.to_lower(), _open_row.bind(-1), U.FOG, U.INK, "back", U.TOOL)
	back.name = "StationBack"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var card := U.sheet(list, U.WHITE, U.R_CARD, U.LG, U.LG)
	card.name = "StationDetail"
	var body := U.col(card, U.MD)
	U.wrap(U.txt(body, Stations.title(row), U.HEADING, U.INK, U.HEAVY))
	var grid := U.grid(body, 2, U.SM)
	for field: Array in Stations.fields(row):
		U.txt(grid, field[0], U.SMALL, U.SOFT, U.HEAVY)
		var value := U.wrap(U.txt(grid, field[1], U.BODY, U.INK, U.STRONG))
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
