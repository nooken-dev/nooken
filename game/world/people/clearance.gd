extends RefCounted
## A visual fit for the animated silhouette. The walker's position, collision
## radius, navigation and saved layout stay entirely under the stage's control.

const REACH := 1.29
const CELL := 2.
const AIR := .009
# Match the inner panel's closed and open centres in Kit.set_open.
const LEAF_CLOSED := .698 / 6.
const LEAF_OPEN := .827
# Allow room for a lifted chin and swaying accessories below a shelf.
const KITT_CROWN := 1.85
const PANELS := ["wall", "window", "arch", "door", "fence", "gate", "rose_arch"]
const TALL := ["house", "shop", "board", "book_divider", "shelf", "cabinet", "tv", "display_rack"]

# The scene shares one index, even when there are several residents. The
# bounds come from room coordinates, including the support of a wall fitting.
class Slab:
	var centre: Vector2
	var half: Vector2
	var across: Vector2
	var up: Vector2
	var floor_y: float
	var top_y: float
	var wing := .0
	var aperture := .0
	var leaf: Node3D
	var closing := false
	var guard := false
	var overhead := false


class Room:
	var stage
	var cells := {}
	var dirty := true

	func _init(world) -> void:
		stage = world
		world.regenerated.connect(invalidate)
		world.db.changed.connect(invalidate)

	func invalidate(_ids = null, _tiles = null) -> void:
		dirty = true

	func register(mid: Vector2, half: Vector2, axis: Vector2, base: float, top: float) -> Slab:
		var slab := Slab.new()
		slab.centre = mid
		slab.half = half
		slab.across = axis
		slab.up = Vector2(-axis.y, axis.x)
		slab.floor_y = base
		slab.top_y = top
		var bound := axis.abs() * half.x + slab.up.abs() * half.y + Vector2.ONE * REACH
		var start := Vector2i(((mid - bound) / CELL).floor())
		var end := Vector2i(((mid + bound) / CELL).floor())
		for x in range(start.x, end.x + 1):
			for z in range(start.y, end.y + 1):
				var cell := Vector2i(x, z)
				if not cells.has(cell):
					cells[cell] = []
				cells[cell].append(slab)
		return slab

	func rebuild() -> void:
		dirty = false
		cells.clear()
		var db = stage.db
		if not db.outdoors(db.area) and not stage.surface:
			var extent: Vector2 = db.dimensions(db.area)
			for s in [-1., 1.]:
				register(Vector2((extent.x + .1) * s, .0), Vector2(extent.y + .2, .1), Vector2.DOWN, .0, 2.65)
				register(Vector2(.0, (extent.y + .1) * s), Vector2(extent.x + .2, .1), Vector2.RIGHT, .0, 2.65)
		for id in stage.boxes:
			var data: Dictionary = stage.boxes[id]
			var kind: String = data.kind
			var spec: Dictionary = db.catalog[kind]
			var guard: bool = kind not in PANELS and kind not in TALL and not spec.get("wall", false)
			if guard and (spec.get("walk", false) or spec.get("roof", false) or spec.size[2] < .34 or db.objects[id].on):
				continue
			var box: AABB = data.box
			var axis: Vector3 = data.inv.affine_inverse().basis.x if stage.surface else stage.nodes[id].basis.x
			var across := Vector2(axis.x, axis.z).normalized()
			var c: Vector3 = data.center
			var mid := Vector2(c.x, c.z)
			var half := Vector2(box.size.x, box.size.z) * .5
			var bottom := c.y - box.size.y * .5
			var top := c.y + box.size.y * .5
			if guard:
				# Observe the back of a nearby chair or table when leaning away
				# from a partition. These do not initiate a correction themselves.
				var footprint: Array = spec.get("collision", spec.size)
				half = Vector2(footprint[0], footprint[1]) * .5
				register(mid, half, across, bottom, top).guard = true
				continue
			if kind in ["house", "shop"]:
				half.y += .025
			if kind not in ["arch", "rose_arch", "door", "gate"]:
				var solid := register(mid, half, across, bottom, top)
				if spec.get("wall", false):
					# The native walk sweep ignores fittings at this height.
					# Lower sconces are solid. Allow space for an animated
					# head even as the brim dips momentarily below a shelf.
					solid.overhead = db.objects[id].y >= 1.68
					if not solid.overhead:
						solid.floor_y = minf(bottom, 1.15)
				continue
			# The inner sliding slats set the aperture throughout the tween.
			# Keep both posts separate so passing between them stays possible.
			if kind == "rose_arch":
				half = Vector2(1.064, .246)
			for s in [-1., 1.]:
				var slab := register(mid, half, across, bottom, top)
				slab.wing = s
				slab.aperture = .635 if kind == "rose_arch" else .698
				slab.leaf = stage.nodes[id].get_node_or_null("Left0")
				slab.closing = slab.leaf != null and not db.objects[id].open


# Store only the points on the outer surface of the larger rigid parts.
# For small features an oriented box is already within a few millimetres.
class Part:
	const _HULL := &"_nooken_clearance_hull"

	var node: MeshInstance3D
	var group := 0
	var bounds: AABB
	var points := PackedVector3Array()
	var frame: Transform3D
	var low: float
	var high: float

	static var _native_support := ClassDB.class_exists(&"IslandBridge") \
		and ClassDB.class_has_method(&"IslandBridge", &"clearance_support")

	func _init(part: MeshInstance3D, fitted := true) -> void:
		node = part
		bounds = node.mesh.get_aabb()
		if part.mesh.has_meta(&"clearance_points"):
			points = part.mesh.get_meta(&"clearance_points")
		elif fitted and bounds.size[bounds.size.max_axis_index()] > .26:
			points = _hull(node.mesh)

	static func _hull(mesh: Mesh) -> PackedVector3Array:
		# Duplicating a mesh copies its metadata, but not its change listener.
		var id := mesh.get_instance_id()
		var cached: Dictionary = mesh.get_meta(_HULL, {})
		if cached.get("mesh_id") == id:
			return cached.points
		var hull := {"mesh_id": id, "points": mesh.create_convex_shape(true, false).points}
		mesh.set_meta(_HULL, hull)
		mesh.changed.connect(func(): hull.clear(), CONNECT_ONE_SHOT)
		return hull.points

	func update(inv: Transform3D) -> void:
		frame = inv * node.global_transform
		var bound := frame * bounds
		low = bound.position.y
		high = bound.end.y

	func span(direction: Vector3, best: float) -> float:
		var axis := frame.basis.transposed() * direction
		var centre := direction.dot(frame.origin)
		var edge := centre + bounds.get_support(axis).dot(axis)
		if edge <= best:
			return best
		if points.is_empty():
			return edge
		var far := best - centre
		if _native_support:
			return centre + ClassDB.class_call_static(&"IslandBridge", &"clearance_support", points, axis, far)
		for vertex: Vector3 in points:
			far = maxf(far, vertex.dot(axis))
		return centre + far


var room: Room
var _parts: Array[Part] = []
var _rig_parts := 0
var _attachments: Dictionary[StringName, Array] = {}
var _held: Array[Part] = []
var _visible: Array[Part] = []
var _socket_item: Node
var _shadow: Node3D
var _planes: Array[Vector4] = []
var _reserve := PackedFloat32Array()
var _radii := PackedVector3Array()
var _size := Vector3.ONE
var _head_pose: Transform3D
var _narrow := false
var _dressed := false
var _travel := .0
var _brace := .0
var brace := .0
var room_to_stretch := true
var duck := .0
var _nearby: Array = []
var _last := Vector2.INF
var _offset := Vector2.ZERO
var _scale := 1.
var _seated := false
var _posed := false


func _init(actor, stage) -> void:
	if stage.player != actor and stage.player._walls:
		room = stage.player._walls.room
	else:
		room = Room.new(stage)
	var head: Node3D = actor._part.Head
	for part in actor._part.values():
		if part is MeshInstance3D and part.mesh:
			var shape := Part.new(part)
			if part == head or head.is_ancestor_of(part):
				shape.group = 1
			_parts.append(shape)
	_rig_parts = _parts.size()


func set_accessory(wearable: Node3D, follows_head: bool) -> void:
	set_attachment(&"resident_outfit", wearable, follows_head)


func set_attachment(id: StringName, wearable: Node3D, follows_head: bool) -> void:
	if wearable:
		var meshes := wearable.find_children("*", "MeshInstance3D", true, false)
		if wearable is MeshInstance3D: meshes.push_front(wearable)
		var parts: Array[Part] = []
		for mesh: MeshInstance3D in meshes:
			if not mesh.mesh: continue
			var shape := Part.new(mesh)
			shape.group = 1 if follows_head else 0
			parts.append(shape)
		_attachments[id] = parts
	else:
		_attachments.erase(id)
	_parts.resize(_rig_parts)
	for parts: Array in _attachments.values(): _parts.append_array(parts)


func _stoop(actor, dt: float) -> void:
	var target := .0
	if actor.kind == "player" and not _seated:
		var height: float = actor.position.y + KITT_CROWN + AIR
		for slab: Slab in _nearby:
			if not slab.overhead or slab.floor_y >= height:
				continue
			var d := _last - slab.centre
			var local := Vector2(d.dot(slab.across), d.dot(slab.up))
			var gap := local.distance_to(local.clamp(-slab.half, slab.half))
			var enter := 1. - smoothstep(.55, REACH, gap)
			target = maxf(target, enter * (height - slab.floor_y))
	duck = maxf(target, duck - dt * .61)


func begin(actor, dt: float) -> Vector3:
	# Gait samples the last visual footprint. Keep a planted foot in world
	# space as the shoulders ease in and out of a contact.
	if _posed:
		actor._rig.transform = Transform3D.IDENTITY
	if _dressed:
		actor._part.Head.transform = _head_pose
		_dressed = false
	var p := Vector2(actor.position.x, actor.position.z)
	_travel = _last.distance_to(p)
	if _travel > .6 or _seated != actor._seated:
		_offset = Vector2.ZERO
		_scale = 1.
		_size = Vector3.ONE
		_brace = .0
		brace = .0
		duck = .0
	brace = lerpf(_brace, brace, exp(-dt * 19.))
	_brace = .0
	_last = p
	_seated = actor._seated
	if room.dirty:
		room.rebuild()
	_nearby = room.cells.get(Vector2i((_last / CELL).floor()), [])
	_stoop(actor, dt)
	return Vector3(_offset.x, .0, _offset.y)


func _measure(actor) -> void:
	var frame: Transform3D = actor.get_parent_node_3d().global_transform if actor.floor_in_parent_space else room.stage.global_transform
	var inv := frame.affine_inverse()
	inv.origin -= Vector3(_last.x, .0, _last.y)
	for part in _parts:
		if part.node.is_visible_in_tree():
			part.update(inv)
			_visible.append(part)
	var socket: Node3D = actor.hand_socket
	if not socket.visible or socket.get_child_count() == 0:
		return
	var child := socket.get_child(0)
	if not is_instance_valid(_socket_item) or _socket_item != child:
		_held.clear()
		_socket_item = child
		if child is MeshInstance3D and child.mesh:
			_held.append(Part.new(child, false))
		for part in child.find_children("*", "MeshInstance3D", true, false):
			if part.mesh and part.name != "Shade":
				_held.append(Part.new(part, false))
	for part in _held:
		if is_instance_valid(part.node) and part.node.is_visible_in_tree():
			part.update(inv)
			_visible.append(part)


func _check(actor, slab: Slab) -> void:
	var d := _last - slab.centre
	var local := Vector2(d.dot(slab.across), d.dot(slab.up))
	var near := local.clamp(-slab.half, slab.half)
	if slab.wing:
		var opening := slab.aperture
		if is_instance_valid(slab.leaf):
			var x := absf(slab.leaf.position.x)
			opening = clampf(x - LEAF_CLOSED, .0, opening)
			if slab.closing and slab.wing > .0 and opening > .0001:
				# Ease back before the cubic closing tween reaches full speed.
				# The moving edges are still checked in their real positions.
				var travel := clampf((LEAF_OPEN - x) / (LEAF_OPEN - LEAF_CLOSED), .0, 1.)
				var lead := smoothstep(.0, .74, pow(travel, 1. / 3.))
				_contact(actor, slab, local - near, lead)
		near.x = slab.wing * maxf(opening, near.x * slab.wing)
	_contact(actor, slab, local - near)


func _contact(actor, slab: Slab, diff: Vector2, amount := 1.) -> void:
	var distance := diff.length()
	if distance > REACH or distance < .0001:
		return
	var n := (slab.across * diff.x + slab.up * diff.y) / distance
	var direction := Vector3(-n.x, .0, -n.y)
	if _visible.is_empty():
		_measure(actor)
	var widths := Vector3.ZERO
	for part in _visible:
		if part.low < slab.top_y + AIR and part.high > slab.floor_y - AIR:
			if slab.overhead and part.span(Vector3.UP, .0) <= slab.floor_y - AIR:
				continue
			widths[part.group] = part.span(direction, widths[part.group])
	if slab.guard:
		widths = widths.min(Vector3.ONE * (distance - AIR))
	var radius := widths[widths.max_axis_index()]
	if radius > .0 and distance < radius + .58:
		_radii.append(widths)
		var forward := Vector2(actor.basis.z.x, actor.basis.z.z)
		var facing := smoothstep(.24, .84, -forward.dot(n))
		if not slab.guard:
			_brace = maxf(_brace, facing * (1. - smoothstep(.50, .78, distance)) * amount)
		var size: float = actor._model.scale.y
		var face_y: float = actor.position.y + size * 1.22
		var core := .56 if slab.floor_y < face_y and slab.top_y > face_y else .374
		_reserve.append(.0 if slab.guard else core * size)
		var gap := distance - AIR
		if amount < 1.:
			gap += (1. - amount) * maxf(.0, maxf(radius, core * size) - gap)
		_planes.append(Vector4(n.x, n.y, radius, gap))


# Closest valid point to goal subject to n.dot(offset) >= reach - clearance.
# Each new limiting wall leaves only an interval on its contact line. Solving
# that interval also covers slanted walls and acute inside corners.
func _fit(goal: Vector2, scale: float) -> Vector2:
	var p := goal
	for i in _planes.size():
		var face := _planes[i]
		var n := Vector2(face.x, face.y)
		var limit := face.z * scale - face.w
		if n.dot(p) >= limit - .00001:
			continue
		var base := n * limit
		var side := Vector2(-n.y, n.x)
		var low := -INF
		var high := INF
		for j in i:
			var prior := _planes[j]
			var axis := Vector2(prior.x, prior.y)
			var den := axis.dot(side)
			var width := prior.z * scale
			var gap := width - prior.w - axis.dot(base)
			if den > .0001:
				low = maxf(low, gap / den)
			elif den < -.0001:
				high = minf(high, gap / den)
			elif gap > .00001:
				return Vector2.INF
		if low > high:
			return Vector2.INF
		p = base + side * clampf(goal.dot(side), low, high)
		if p.length_squared() > .36:
			return Vector2.INF
	return p


# As the two sides of a narrow gap approach, waive the extra space
# around the animated head. Reserve only the width the pose truly needs.
func _pinch() -> float:
	var pressure := .0
	var amount := .0
	for i in _planes.size():
		var face := _planes[i]
		for j in i:
			var other := _planes[j]
			var angle := -Vector2(face.x, face.y).dot(Vector2(other.x, other.y))
			if angle < .18:
				continue
			var opposing := smoothstep(.18, .88, angle)
			var gap := face.w + other.w
			var width := maxf(_reserve[i], face.z) + maxf(_reserve[j], other.z)
			pressure = maxf(pressure, opposing * (1. - smoothstep(-.1, .15, gap - width)))
			amount = maxf(amount, opposing * (1. - gap / (face.z + other.z)))
	for i in _planes.size():
		var radius := _planes[i].z
		_planes[i].z = lerpf(maxf(_reserve[i], radius), radius, pressure)
	_narrow = pressure > .8
	return amount


func _tailor(actor, dt: float) -> void:
	var target := Vector3.ONE
	for i in _planes.size():
		var face := _planes[i]
		var free := face.w + Vector2(face.x, face.y).dot(_offset)
		target = target.min(Vector3.ONE * free / _radii[i].max(Vector3.ONE * .001))
	_size = target.clamp(Vector3.ONE * _scale, Vector3.ONE).min(_size + Vector3.ONE * dt * 1.28)
	var head: Node3D = actor._part.Head
	var torso: Transform3D = actor._part.Body.transform
	_head_pose = head.transform
	var neck := torso * _head_pose
	var torso_fit := Transform3D(Basis.from_scale(Vector3(_size.x, 1., _size.x)), Vector3.ZERO)
	var height := lerpf(1., _size.y, .54)
	var face_fit := Transform3D(Basis.from_scale(Vector3(_size.y, height, _size.y)),
		Vector3.UP * neck.origin.y * (1. - height))
	var fitted := face_fit * neck
	head.transform = (torso_fit * torso).affine_inverse() * fitted
	_dressed = true


func finish(actor, dt: float) -> void:
	_visible.clear()
	_planes.clear()
	_reserve.clear()
	_radii.clear()
	for slab: Slab in _nearby:
		if not slab.guard:
			_check(actor, slab)
	# Decide before adding non-solid guard planes. A stretch beside a
	# partition would otherwise make the fit move both planted shoes.
	room_to_stretch = true
	for plane in _planes:
		if plane.w < .56 * actor._model.scale.y:
			room_to_stretch = false
			break
	var near_wall := not _planes.is_empty()
	if not _posed and not near_wall:
		return
	if not _seated:
		for slab: Slab in _nearby:
			if slab.guard:
				_check(actor, slab)
	# Hold a planted stance. A waving arm or breathing cycle must never
	# push the entire actor back and forth over the same few centimetres.
	# Release in proportion to actual steps, avoiding a skid when a slow
	# first movement follows a hold against the wall.
	var release := minf(dt * 1.51, _travel * .58) if near_wall else dt * 1.51
	var goal := _offset.move_toward(Vector2.ZERO, release)
	var room_left := 1. - _pinch()
	var recovery := release * .78 if _narrow else dt * 1.15
	_scale = minf(room_left, move_toward(_scale, 1., recovery))
	var p := _fit(goal, _scale)
	if not p.is_finite():
		# Two facing surfaces may leave less space than a wide brim. Only
		# then compact the horizontal silhouette, leaving verticals intact.
		var high := _scale
		var low := .0
		p = Vector2.ZERO
		for i in 10:
			var mid := (low + high) * .5
			var trial := _fit(goal, mid)
			if trial.is_finite():
				p = trial
				low = mid
			else:
				high = mid
		_scale = low
	_offset = p
	if p.length_squared() < .00000001 and _scale > .9999:
		_offset = Vector2.ZERO
		_scale = 1.
		if not _posed:
			return
		_posed = false
	else:
		_posed = true
	if _scale < .9999:
		_tailor(actor, dt)
	else:
		_size = Vector3.ONE
	var offset: Vector3 = actor.basis.transposed() * Vector3(_offset.x, .0, _offset.y)
	var transform := Transform3D(Basis.from_scale(Vector3(_size.x, 1., _size.x)), offset)
	actor._rig.transform = actor._model.transform.affine_inverse() * transform * actor._model.transform
	# Hidden sockets can retain the previous pose across multiple steps.
	# Apply the wall offset only to a freshly posed attachment.
	if actor.phone_socket.visible:
		actor.phone_socket.transform = transform * actor.phone_socket.transform
	if actor.hand_socket.visible:
		actor.hand_socket.transform = transform * actor.hand_socket.transform
	if not is_instance_valid(_shadow):
		_shadow = actor.get_node_or_null("Shade")
	if _shadow:
		_shadow.position = Vector3(offset.x, _shadow.position.y, offset.z)
