extends RefCounted

## Binary tiling tree. Geometry is disposable, the split ratios and leaf
## identities survive adding/removing other windows and changing monitors.
var root := {}
var handles: Array[Dictionary] = []
var rects := {}
var _gap := 6.0


func contains(id: int) -> bool:
	return not _leaf(root,id).is_empty()


func _leaf(node: Dictionary, id: int) -> Dictionary:
	if not node:
		return {}
	if node.has("id"):
		return node if node.id == id else {}
	var left := _leaf(node.a,id)
	return left if left else _leaf(node.b,id)


func add(id: int, target := -1) -> void:
	if contains(id):
		return
	if not root:
		root = {"id":id}
		return
	var cell := _leaf(root,target)
	if not cell:
		cell = root
		while cell.has("a"):
			cell = cell.b
	# Keep splitting the focused tile until doing so would make a client
	# unusable. Continue in a larger pane when that happens.
	if rects.has(cell.id):
		var box: Rect2 = rects[cell.id]
		var axis := 0 if box.size.x>=box.size.y*1.22 else 1
		if box.size[axis] < (555.0 if axis==0 else 334.0):
			for other: int in rects:
				if rects[other].get_area()>box.get_area() and contains(other):
					box = rects[other]
					cell = _leaf(root,other)
	var first := int(cell.id)
	cell.clear()
	cell.merge({"a":{"id":first},"b":{"id":id},"weight":0.5,"axis":-1})


func _drop(node: Dictionary, id: int) -> Dictionary:
	if not node:
		return {}
	if node.has("id"):
		return {} if node.id == id else node
	node.a = _drop(node.a,id)
	node.b = _drop(node.b,id)
	if not node.a:
		return node.b
	if not node.b:
		return node.a
	return node


func remove(id: int) -> void:
	root = _drop(root,id)


func swap(one: int, two: int) -> void:
	var a := _leaf(root,one)
	var b := _leaf(root,two)
	if a and b:
		a.id = two
		b.id = one


func arrange(area: Rect2, margin := 6.0) -> Dictionary:
	_gap = margin
	rects.clear()
	handles.clear()
	if root:
		_split(root,area)
		# With nine apps and a small display a narrow branch could otherwise
		# become shorter than a title plus the compositor's 64-pixel minimum.
		for b: Rect2 in rects.values():
			if b.size.x < 170.0 or b.size.y < 113.0:
				_grid(area)
				break
	return rects.duplicate()


func _grid(area: Rect2) -> void:
	handles.clear()
	var ids := rects.keys()
	var cols := clampi(ceili(sqrt(ids.size()*area.size.aspect()/1.55)),1,ids.size())
	cols = mini(cols,maxi(1,floori(area.size.x/145.0)))
	var rows := ceili(float(ids.size())/cols)
	for i in ids.size():
		var col := i%cols
		var row := floori(float(i)/cols)
		var n := mini(cols,ids.size()-row*cols)
		var unit := (area.size+Vector2.ONE*_gap)/Vector2(n,rows)
		var start := (area.position+unit*Vector2(col,row)).round()
		var end := (area.position+unit*Vector2(col+1,row+1)).round()
		rects[ids[i]] = Rect2(start,end-start-Vector2.ONE*_gap)


func _split(node: Dictionary, area: Rect2) -> void:
	if node.has("id"):
		rects[node.id] = area
		return
	var axis := int(node.axis)
	if axis < 0:
		axis = 0 if area.size.x >= area.size.y * 1.22 else 1
	var available := maxf(2.0,area.size[axis]-_gap)
	var first := clampf(roundf(float(node.weight)*available),1.0,available-1.0)
	var left := area
	var right := area
	var gap := area
	left.size[axis] = first
	right.position[axis] += first + _gap
	right.size[axis] = available - first
	gap.position[axis] += first
	gap.size[axis] = _gap
	handles.append({"hit":gap,"axis":axis,"origin":area.position[axis],"length":available,"node":node})
	_split(node.a,left)
	_split(node.b,right)


func shift(handle: Dictionary, at: Vector2) -> void:
	if not handle:
		return
	var axis := int(handle.axis)
	var limit := minf(0.43, (246.0 if axis == 0 else 132.0)/handle.length)
	var offset := at[axis] - float(handle.origin) - _gap*0.5
	handle.node.weight = clampf(offset / float(handle.length), limit, 1.0-limit)


func rotate(id: int) -> void:
	for i in range(handles.size()-1,-1,-1):
		var handle := handles[i]
		if _leaf(handle.node,id):
			handle.node.axis = 1-int(handle.axis)
			handle.node.weight = 0.5
			break


static func neighbor(id: int, way: Vector2, frames: Dictionary) -> int:
	if id not in frames:
		return -1
	var focus: Rect2 = frames[id]
	var best := INF
	var winner := -1
	for other: int in frames:
		if other == id:
			continue
		var next: Rect2 = frames[other]
		var offset := next.get_center() - focus.get_center()
		var along := way.dot(offset)
		if along < 0.5:
			continue
		var across := absf(way.orthogonal().dot(offset))
		var score := along + across*1.8
		if score < best:
			best = score
			winner = other
	return winner
