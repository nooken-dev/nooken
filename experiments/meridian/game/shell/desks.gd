extends Node

## Occupants, layout and z order are independent of client processes. A
## detached tab is a new surface even if the browser shares its process.
signal changed
signal feed(id: int)
signal message(text: String)
signal frozen(value: bool)

const Session := preload("res://host/session.gd")
const Splits := preload("res://shell/splits.gd")
const Sites := preload("res://field/sites.gd")
const NAMES := Sites.SPACE_NAMES
const UNSET := -1

var host := Session.new()
var active_space := 0
var assigned := {}
var stack: Array[int] = []
var tiled := [true,true,true]
var plans: Array[Splits] = [Splits.new(),Splits.new(),Splits.new()]
var enlarged := [-1,-1,-1]
var last := [-1,-1,-1]
var display := [-1,-1,-1]
var free := {}
var rects := {}
var spatial := {}
var world := true
var focus_mode := false
var covered := false
var overview := false
var area := Rect2(0,34,1600,906)
var title := 25.0
var gap := 6.0
var changes := {}
var requested := {}
var previous := {}
var _last_tex := {}
var _ready_for_display := false
var _next_layout := 0


func _ready() -> void:
	host.opened.connect(_opened)
	host.updated.connect(_updated)
	host.closed.connect(_closed)
	host.issue.connect(func(text: String): message.emit(text))
	host.frame.connect(_frame)
	host.indexed.connect(func(): changed.emit())
	add_child(host)
	_ready_for_display = true
	set_process(false)


func _frame(id: int) -> void:
	var tex := host.texture(id)
	# Partial damage writes keep a stable RID. Rebuilding text and hit
	# regions for every browser video frame would waste a CPU core.
	if _last_tex.get(id) != tex:
		_last_tex[id] = tex
		feed.emit(id)
		changed.emit()


func _opened(id: int) -> void:
	var info := host.info(id)
	var owner := int(info.opener)
	var where := NAMES.find(info.workspace)
	where = int(assigned.get(owner,active_space if where<0 else where))
	assigned[id] = where
	stack.append(id)
	if info.modal:
		host.focus(id)
	if not info.modal:
		plans[where].add(id,int(last[where]))
		if host.active == id:
			enlarged[where] = UNSET
			display[where] = id
			last[where] = id
	if host.active == id:
		active_space = where
		world = false
	free[id] = default_frame(id)
	previous[id] = info.duplicate()
	refresh()


func _updated(id: int) -> void:
	if id not in assigned:
		return
	var current := host.info(id)
	var old: Dictionary = previous.get(id,{})
	var where := int(assigned[id])
	if old.get("minimized",false) != current.minimized:
		if current.minimized:
			spatial.erase(id)
			plans[where].remove(id)
			if enlarged[where] == id:
				enlarged[where] = UNSET
			if _last_for(where,id) >= 0 and last[where] == id:
				last[where] = _last_for(where,id)
		elif not current.modal and not spatial.has(id):
			plans[where].add(id,int(last[where]))
	if current.get("modal",false) and not old.get("modal",false):
		plans[where].remove(id)
		stack.erase(id)
		stack.append(id)
		if host.focus(id):
			active_space = where
			world = false
	elif not current.get("modal",false) and old.get("modal",false) and not current.minimized and id not in spatial:
		plans[where].add(id,int(last[where]))
	if old.get("state","") != current.state or old.get("resizable",false) != current.resizable:
		requested.erase(id)
	previous[id] = current.duplicate()
	refresh()


func _closed(id: int) -> void:
	if id not in assigned:
		return
	var where := int(assigned[id])
	var owner := int(previous.get(id,{}).get("parent",-1))
	plans[where].remove(id)
	stack.erase(id)
	for book in [assigned,free,previous,requested,changes,_last_tex,spatial]:
		book.erase(id)
	if enlarged[where] == id:
		enlarged[where] = UNSET
	if last[where] == id:
		last[where] = _last_for(where)
	if display[where] == id:
		display[where] = last[where]
	if not world and active_space == where and host.active < 0:
		var next := owner if owner in assigned else _last_for(where)
		if next >= 0:
			host.focus(next)
		elif not focus_mode:
			world = true
	feed.emit(id)
	refresh()


func _last_for(where: int, skip := -1) -> int:
	for k in range(stack.size()-1,-1,-1):
		var id := stack[k]
		if id != skip and assigned[id] == where and id not in spatial and not host.info(id).get("minimized",true):
			return id
	return -1


func ids(where: int, include_dialogs := false) -> Array[int]:
	var result: Array[int] = []
	for id: int in assigned:
		if assigned[id] == where and (include_dialogs or not host.info(id).get("modal",false)):
			result.append(id)
	return result


func blocked() -> int:
	for k in range(stack.size()-1,-1,-1):
		var id := stack[k]
		var data := host.info(id)
		if data.get("modal",false) and not data.get("minimized",true) and assigned[id] == active_space and not world:
			return id
	return UNSET


func activate(id: int, flat := true) -> bool:
	if id not in assigned:
		return false
	var modal := blocked()
	if modal >= 0 and id != modal:
		return false
	if not host.focus(id):
		return false
	if flat and id in spatial:
		spatial.erase(id)
		plans[assigned[id]].add(id,int(last[assigned[id]]))
	var where := int(assigned[id])
	active_space = where
	if id not in spatial:
		world = false
	if not host.info(id).modal:
		if enlarged[where] != id:
			enlarged[where] = UNSET
		last[where] = id
		display[where] = id
	stack.erase(id)
	stack.append(id)
	refresh()
	return true


func select_space(where: int) -> void:
	if where < 0 or where >= NAMES.size() or blocked() >= 0:
		return
	host.blur()
	active_space = where
	var id := _last_for(where)
	if id >= 0:
		activate(id)
	else:
		world = not focus_mode
		refresh()


func move_to(id: int, where: int) -> void:
	if id not in assigned or assigned[id] == where or blocked() >= 0 or where < 0 or where >= NAMES.size():
		return
	# Move the surface. The process profile it launched in is immutable.
	var before := int(assigned[id])
	plans[before].remove(id)
	if enlarged[before] == id:
		enlarged[before] = UNSET
	if last[before] == id:
		last[before] = _last_for(before,id)
	if display[before] == id:
		display[before] = last[before]
	assigned[id] = where
	plans[where].add(id,int(last[where]))
	activate(id)


func toggle_world() -> void:
	if blocked() >= 0:
		return
	if focus_mode:
		power(false)
	world = not world
	if world:
		host.blur()
	elif _last_for(active_space) >= 0:
		activate(_last_for(active_space))
		return
	else:
		world = true
	refresh()


func power(on: bool) -> void:
	if focus_mode == on:
		return
	focus_mode = on
	if on:
		world = false
		if host.active in spatial:
			activate(host.active)
		elif host.active < 0 and _last_for(active_space) >= 0:
			activate(_last_for(active_space))
	elif _last_for(active_space) < 0:
		world = true
	frozen.emit(on)
	refresh()


func hide(id: int) -> void:
	if id not in assigned or blocked() >= 0:
		return
	var focused := host.active == id
	if not host.minimize(id,true):
		return
	spatial.erase(id)
	var next := _last_for(active_space,id)
	if next >= 0 and focused:
		activate(next)
	else:
		if next < 0 and not focus_mode:
			world = true
		refresh()


func maximize(id: int) -> void:
	if id not in assigned or blocked() >= 0:
		return
	if not activate(id):
		return
	enlarged[active_space] = UNSET if enlarged[active_space] == id else id
	refresh()


func layout(value: bool, preserve := false) -> void:
	if tiled[active_space] and not value and preserve:
		for id: int in rects:
			free[id] = rects[id]
	tiled[active_space] = value
	enlarged[active_space] = UNSET
	refresh()


func step(direction: Vector2, moving: bool) -> void:
	if blocked() >= 0 or rects.is_empty():
		return
	var id := host.active
	if id not in rects:
		activate(_last_for(active_space))
		return
	if not tiled[active_space] and moving:
		var pos: Rect2 = rects[id]
		pos.position += direction * 54.0
		free[id] = bound(pos)
		refresh()
		return
	var other := Splits.neighbor(id,direction,rects)
	if other < 0:
		return
	if moving:
		plans[active_space].swap(id,other)
		refresh()
	else:
		activate(other)


func set_spatial(id: int, view: Node3D) -> void:
	if blocked() >= 0 or id not in assigned:
		return
	if focus_mode:
		power(false)
	var where := int(assigned[id])
	plans[where].remove(id)
	spatial[id] = view
	enlarged[where] = UNSET
	world = true
	host.blur()
	refresh()


func set_area(value: Rect2, bar: float, gutter: float) -> void:
	if value == area and title == bar and gap == gutter:
		return
	area = value
	title = bar
	gap = gutter
	for id: int in free:
		free[id] = bound(free[id])
	refresh()


func default_frame(id: int) -> Rect2:
	var index := stack.find(id) % 5
	var size := (area.size * Vector2(0.65,0.76)).clamp(Vector2(450,340),Vector2(1480,1050))
	var kind := str(host.info(id).get("kind",""))
	if kind == "calculator":
		size = Vector2(396,472)
	elif kind in ["terminal","editor","codex","opencode"]:
		size = size.min(Vector2(936,675))
	var p := area.get_center()-size*0.5 + Vector2(32,32)*(index-1)
	return bound(Rect2(p.round(),size.round()))


func bound(box: Rect2) -> Rect2:
	var limit := area.grow(-gap)
	box.size = box.size.round().max(Vector2(260,166)).min(limit.size)
	box.position = box.position.round().clamp(limit.position,limit.end-box.size)
	return box


func _fixed(id: int, anchor: Rect2) -> Rect2:
	var size := Vector2(host.info(id).size)
	if size.x < 64.0 or size.y < 64.0:
		return anchor
	size *= minf(1.0,minf(anchor.size.x/size.x,(anchor.size.y-title)/size.y))
	size = size.round() + Vector2(0,title)
	return Rect2((anchor.get_center()-size*0.5).round(),size)


func refresh(immediate := false) -> void:
	if not _ready_for_display:
		return
	var where := active_space
	var plan := plans[where]
	var fill := int(enlarged[where])
	var big := area.grow(-gap)
	var hidden := 0
	rects.clear()
	plan.handles.clear()
	if not world:
		if fill in assigned:
			rects[fill] = area
		elif tiled[where]:
			if plan.root.has("id") and not focus_mode:
				var first := int(plan.root.id)
				var medium := (big.size*Vector2(0.732,0.823)).round().max(Vector2(920,638)).min(big.size)
				if host.info(first).get("kind","") == "calculator":
					medium = medium.min(Vector2(424,494))
				big = Rect2((big.get_center()-medium*0.5).round(),medium)
			rects = plan.arrange(big,gap)
		for id in stack:
			var info := host.info(id)
			if not info or assigned[id] != where or info.minimized or id in spatial:
				continue
			if info.modal:
				var box: Rect2 = rects.get(info.parent,area)
				var modal := _fixed(id, Rect2(box.get_center()-area.size*0.46,area.size*0.92))
				modal.position = modal.position.clamp(area.position,area.end-modal.size).round()
				rects[id] = modal
			elif fill < 0 and not tiled[where]:
				rects[id] = bound(free[id])
			if id in rects and not info.resizable and info.state == "live" and not info.modal:
				rects[id] = _fixed(id,rects[id])
	# Never shade the whole valley for a few pixels between opaque tiles.
	# Only non-overlapping tiles count towards this test.
	var painted := 0.0
	for id: int in rects:
		if not host.info(id).get("modal",true):
			painted += rects[id].get_area()
	covered = not world and (fill in rects or (tiled[where] and painted>=0.915*area.get_area()))
	for id in stack:
		var info := host.info(id)
		if not info:
			continue
		if id in rects and not info.modal:
			var pixels := Vector2i(rects[id].size) - Vector2i(0,int(title))
			_demand(id,pixels,info)
		elif id in spatial and not focus_mode and not covered and assigned[id]==where and not info.minimized:
			_demand(id,spatial[id].pixels,info)
		elif not overview and (focus_mode or covered or not display.has(id) or info.minimized):
			hidden |= 1 << id
			changes.erase(id)
	host.covered_mask = hidden
	if immediate:
		_send_sizes()
	changed.emit()


func _demand(id: int, pixels: Vector2i, info: Dictionary) -> void:
	if not info.resizable or pixels == info.size:
		changes.erase(id)
		return
	if requested.get(id) == pixels:
		changes.erase(id)
		return
	changes[id] = pixels
	if not is_processing():
		_next_layout = Time.get_ticks_msec()+28
		set_process(true)


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() >= _next_layout:
		_send_sizes()


func _send_sizes() -> void:
	set_process(false)
	for id: int in changes:
		if id in assigned and host.resize(id,changes[id]):
			requested[id] = changes[id]
	changes.clear()
