extends Node
## Paints the Atrium's office board and desk screens. The board is `Screen_board`
## in the place scenery (its child `Face` takes the picture) or a placed board
## piece; desk screens are `Screen_desk<n>` parts and float above Builder office
## desks. Missing parts are skipped. The frame, colours, type and animated mark
## follow the original Atrium wall: 1800 × 860.
##
## What they show is base Nooken's: a board shows an open app or a photo, as a
## meeting TV shares a window and a Gallery frame holds a photo; a desk screen
## shows what Nooken's Computer screen shows (see source.gd).

const FONT := preload("res://plugins/bundled/atrium_gideon/art/HankenGrotesk-Variable.ttf")
const STILL := preload("res://plugins/bundled/atrium_gideon/art/logo_still.png")
const LOOP := preload("res://plugins/bundled/atrium_gideon/art/logo_loop.webp")
## Builder office pieces that get a desk screen above them.
const DESK_PIECES: PackedStringArray = ["desk", "wall", "hiring", "filing", "shelf", "market"]
const BOARD := Vector2i(1800, 860)
const DESK := Vector2i(690, 198)
const TITLE := "Atrium"
const CREAM := Color("#fff9e9")
const MINT := Color("#a6e8d5")
const TEAL := Color("#123c3e")
## The logo loop: 16 frames a row, 128 px each, played at 20 frames a second once a minute.
const LOOP_FRAMES := 205
const LOOP_COLUMNS := 16
const LOOP_CELL := 128
const LOOP_RATE := 20.
const LOOP_EVERY := 60.
const REFRESH := .25

## Where pictures come from (source.gd).
var source: Node
## What each board shows: screen id → {"window": id} or {"photo": id}. Empty shows the mark.
var shows := {}
## name → {"face": MeshInstance3D, "viewport": SubViewport, "canvas": Control, "old": Material, "material",
## "kind": "board"/"desk", "piece": the object id of a placed board piece, or "", "picture": Texture2D}
var screens := {}
var clock := 0.
var logo_frame := -1
var logo_passes := 0
var _next_logo := 1.55
var _logo_start := -1.
var _wait := 0.
var _fonts := {}
var _floating := Node3D.new()


class Painter extends Control:
	var paint := Callable()
	func _draw() -> void:
		if paint.is_valid(): paint.call(self)

func _ready() -> void:
	_floating.name = "AtriumReadouts"
	_floating.top_level = true


## Find screens under `root` (the place scenery). Returns how many screens are bound.
func bind(root: Node, facing_hint := Vector3.INF) -> int:
	for node: Node in root.find_children("Screen_*", "", true, false):
		var id := part_id(node.name)
		if not (id == "board" or id.begins_with("desk")) or screens.has(id): continue
		var face := face_of(node)
		if not face: continue
		_attach(id, face, "board" if id == "board" else "desk")
	if facing_hint.is_finite(): set_meta("facing_hint", facing_hint)
	return screens.size()


## Bind placed Gideon board pieces: {object id: Node3D}. The first board in a place
## without its own wall board becomes "board"; the others are "board@<id>".
func bind_pieces(pieces: Dictionary) -> void:
	for object_id: String in pieces:
		var node: Node = pieces[object_id]
		if not is_instance_valid(node): continue
		for part: Node in node.find_children("Screen_*", "", true, false):
			if part_id(part.name) != "board": continue
			var face := face_of(part)
			if not face: continue
			var id := "board" if not screens.has("board") else "board@" + object_id
			if screens.has(id): continue
			_attach(id, face, "board", object_id)
			break


## The object ids of the placed board pieces that are bound now.
func bound_pieces() -> Array:
	var ids := []
	for screen: Dictionary in screens.values():
		if screen.get("piece", ""): ids.append(screen.piece)
	ids.sort()
	return ids


## A part's id: the name after `Screen_`, up to any `__<n>` duplicate suffix.
static func part_id(node_name: String) -> String:
	return node_name.trim_prefix("Screen_").get_slice("__", 0)


## The mesh that takes the texture: the part itself, its `Face` child, or its first mesh.
static func face_of(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D: return node
	var face := node.get_node_or_null("Face")
	if face is MeshInstance3D: return face
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	return meshes[0] if meshes else null


func _attach(id: String, face: MeshInstance3D, kind: String, piece := "") -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var size := BOARD if kind == "board" else DESK
	var viewport := SubViewport.new()
	viewport.name = "Screen_" + id
	viewport.size = size
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var canvas := Painter.new()
	canvas.size = Vector2(size)
	canvas.paint = _paint_board if kind == "board" else _paint_desk
	viewport.add_child(canvas)
	add_child(viewport)
	material.albedo_texture = viewport.get_texture()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED if kind == "board" else BaseMaterial3D.CULL_BACK
	var old := face.material_override
	face.material_override = material
	face.visible = true
	screens[id] = {"face": face, "viewport": viewport, "canvas": canvas, "old": old, "kind": kind, "piece": piece,
		"material": material, "picture": null, "upright": upright_uv(face)}
	_fit(material, Rect2(0, 0, 1, 1), screens[id].upright)
	canvas.queue_redraw()
	_show(id)


## Give back every face its own material and drop the painted textures.
func unbind() -> void:
	for id: String in screens:
		var screen: Dictionary = screens[id]
		if is_instance_valid(screen.face): screen.face.material_override = screen.old
		if is_instance_valid(screen.viewport): screen.viewport.queue_free()
	screens.clear()
	for child in _floating.get_children(): child.queue_free()


## True while every bound face is still in the world.
func bound() -> bool:
	for screen: Dictionary in screens.values():
		if not is_instance_valid(screen.face) or not screen.face.is_inside_tree(): return false
	return not screens.is_empty()


## Float a desk screen above each Builder office desk.
## `pieces` is [{"id", "kind", "transform": Transform3D, "box": AABB}].
func place_readouts(pieces: Array, parent: Node) -> void:
	if _floating.get_parent() != parent:
		if _floating.get_parent(): _floating.get_parent().remove_child(_floating)
		parent.add_child(_floating)
	var wanted := {}
	for piece: Dictionary in pieces:
		if not str(piece.kind).get_slice(".", 2) in DESK_PIECES or not str(piece.kind).begins_with("shared.atrium-office."): continue
		var id := "piece_" + str(piece.id).validate_node_name()
		wanted[id] = true
		var box: AABB = piece.box
		var xf: Transform3D = piece.transform
		var width := clampf(box.size.x * xf.basis.get_scale().x * .9, .9, 1.94)
		var at := xf * Vector3(box.get_center().x, box.end.y, box.get_center().z) + Vector3.UP * (width * DESK.y / DESK.x * .5 + .18)
		var panel: MeshInstance3D = _floating.get_node_or_null(id)
		if not panel:
			panel = MeshInstance3D.new()
			panel.name = id
			var quad := QuadMesh.new()
			panel.mesh = quad
			_floating.add_child(panel)
			_attach(id, panel, "desk")
			# Readable from behind too, as the original's two-sided readouts.
			var back := MeshInstance3D.new()
			back.name = "Back"
			back.mesh = quad
			back.material_override = screens[id].material
			back.rotation.y = PI
			panel.add_child(back)
		(panel.mesh as QuadMesh).size = Vector2(width, width * DESK.y / DESK.x)
		var forward := (xf.basis * Vector3.BACK)
		forward.y = 0.
		panel.global_transform = Transform3D(Basis.looking_at(-forward.normalized() if forward.length() > .01 else Vector3.FORWARD), at)
	for child in _floating.get_children():
		if not wanted.has(str(child.name)):
			if screens.has(str(child.name)):
				screens[str(child.name)].viewport.queue_free()
				screens.erase(str(child.name))
			child.queue_free()


## Where everyone gathers: a few metres out from the middle of the board, on the floor,
## and the yaw that faces the board. Empty when no board is bound.
func gather_point() -> Dictionary:
	if not screens.has("board") or not is_instance_valid(screens.board.face): return {}
	var face: MeshInstance3D = screens.board.face
	var box := face.get_aabb()
	var center := face.global_transform * box.get_center()
	var normal := board_normal()
	var at := center + normal * 3.2
	return {"at": Vector2(at.x, at.z), "yaw": atan2(-normal.x, -normal.z), "center": center, "normal": normal}


## The board's face direction, out into the room. A flat face's thinnest axis is its
## normal; the side towards the facing hint (where the player stood) is the front.
func board_normal() -> Vector3:
	if not screens.has("board"): return Vector3.BACK
	var face: MeshInstance3D = screens.board.face
	if screens.board.get("piece", ""):
		# A placed board's face looks down its own +Z.
		var front: Vector3 = face.global_transform.basis.z
		front.y = 0.
		return front.normalized() if front.length() > .001 else Vector3.BACK
	var box := face.get_aabb()
	var axis := Vector3.BACK
	if box.size.x <= box.size.y and box.size.x <= box.size.z: axis = Vector3.RIGHT
	elif box.size.y <= box.size.x and box.size.y <= box.size.z: axis = Vector3.UP
	var normal := (face.global_transform.basis * axis)
	normal.y = 0.
	normal = normal.normalized() if normal.length() > .001 else Vector3.BACK
	var hint: Vector3 = get_meta("facing_hint", Vector3.INF)
	var center := face.global_transform * box.get_center()
	if hint.is_finite() and (hint - center).dot(normal) < 0.: normal = -normal
	return normal


## Work spots in front of each desk readout, for penguins that are working.
func work_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for id: String in screens:
		if screens[id].kind != "desk" or not is_instance_valid(screens[id].face): continue
		var face: MeshInstance3D = screens[id].face
		var forward: Vector3 = face.global_transform.basis.z
		forward.y = 0.
		var at: Vector3 = face.global_position + forward.normalized() * 1.1
		spots.append(Vector3(at.x, 0., at.z))
	return spots



# --- What the screens show --------------------------------------------------------

## Show an open app (`{"window": id}`), a photo (`{"photo": id}`) or the mark (`{}`) on one board.
func show_on(id: String, what: Dictionary) -> void:
	if what.is_empty(): shows.erase(id)
	else: shows[id] = what.duplicate()
	_show(id)


## What a board shows now: "window", "photo" or "" for the mark.
func showing(id := "board") -> String:
	var screen: Dictionary = screens.get(id, {})
	if screen.is_empty() or not screen.picture: return ""
	return "window" if shows.get(id, {}).has("window") else "photo"


## The picture a screen should carry, or null for its painted face.
func picture_for(id: String) -> Texture2D:
	if not source or not screens.has(id): return null
	if screens[id].kind == "desk": return source.desk_picture()
	var what: Dictionary = shows.get(id, {})
	if what.has("window"): return source.window(str(what.window)).get("texture")
	if what.has("photo"): return source.photo(str(what.photo))
	return null


## Put the right picture on one screen: an app, photo or desk picture straight on the face,
## cropped to fill it as a frame does, else the painted Atrium face.
func _show(id: String) -> void:
	var screen: Dictionary = screens.get(id, {})
	if screen.is_empty() or not is_instance_valid(screen.material): return
	var picture := picture_for(id)
	var material: StandardMaterial3D = screen.material
	var size := face_size(id)
	var upright: bool = screen.get("upright", true)
	if picture:
		material.albedo_texture = picture
		_fit(material, cover(picture.get_size(), size), upright)
	elif screen.viewport and (screen.picture or material.albedo_texture != screen.viewport.get_texture()):
		material.albedo_texture = screen.viewport.get_texture()
		_fit(material, Rect2(0, 0, 1, 1), upright)
		screen.canvas.queue_redraw()
		screen.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	screen.picture = picture


## Map a crop of the picture onto the face, turned the right way up for the face's UVs.
static func _fit(material: StandardMaterial3D, crop: Rect2, upright: bool) -> void:
	if upright:
		material.uv1_scale = Vector3(crop.size.x, crop.size.y, 1.)
		material.uv1_offset = Vector3(crop.position.x, crop.position.y, 0.)
	else:
		material.uv1_scale = Vector3(crop.size.x, -crop.size.y, 1.)
		material.uv1_offset = Vector3(crop.position.x, crop.end.y, 0.)


## Whether a face's UVs run top-down (v = 0 at its top edge), as Godot's quads do. Place
## exporters may write them bottom-up; then pictures are turned over to stay upright.
static func upright_uv(face: MeshInstance3D) -> bool:
	if not face.mesh or face.mesh.get_surface_count() == 0: return true
	var arrays := face.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
	if not uvs is PackedVector2Array or uvs.size() != points.size() or points.is_empty(): return true
	# The face's height runs along its second-longest side.
	var box := face.mesh.get_aabb()
	var sides := [[box.size.x, 0], [box.size.y, 1], [box.size.z, 2]]
	sides.sort_custom(func(a, b): return a[0] > b[0])
	var up: int = sides[1][1]
	var top := 0
	var bottom := 0
	for i in points.size():
		if points[i][up] > points[top][up]: top = i
		if points[i][up] < points[bottom][up]: bottom = i
	return uvs[top].y <= uvs[bottom].y


## A face's shape: the board's and desks' painted sizes, else its own mesh.
func face_size(id: String) -> Vector2:
	var screen: Dictionary = screens.get(id, {})
	if screen.get("kind") == "board": return Vector2(BOARD)
	if screen.get("kind") == "desk": return Vector2(DESK)
	if screen.is_empty() or not is_instance_valid(screen.face): return Vector2.ONE
	var box: AABB = screen.face.get_aabb()
	var flat := [box.size.x, box.size.y, box.size.z]
	flat.sort()
	return Vector2(flat[2], flat[1])


## The board under a screen point, or "": a ray from the camera into each face's box.
func screen_at(camera: Camera3D, point: Vector2) -> String:
	if not camera: return ""
	var from := camera.project_ray_origin(point)
	var toward := camera.project_ray_normal(point)
	var best := ""
	var nearest := INF
	for id: String in screens:
		var screen: Dictionary = screens[id]
		if screen.kind == "desk" or not is_instance_valid(screen.face) or not screen.face.is_visible_in_tree(): continue
		var inverse: Transform3D = screen.face.global_transform.affine_inverse()
		var local_from := inverse * from
		var local_dir := (inverse.basis * toward).normalized()
		var hit: Variant = screen.face.get_aabb().grow(.03).intersects_ray(local_from, local_dir)
		if hit == null: continue
		var distance := from.distance_to(screen.face.global_transform * (hit as Vector3))
		if distance < nearest:
			nearest = distance
			best = id
	return best


## The middle of a board's face in the world, or Vector3.INF.
func face_center(id: String) -> Vector3:
	var screen: Dictionary = screens.get(id, {})
	if screen.is_empty() or not is_instance_valid(screen.face): return Vector3.INF
	return screen.face.global_transform * screen.face.get_aabb().get_center()


## The part of a picture that fills a face, in UV: the middle, cropped like a frame.
static func cover(picture: Vector2, face: Vector2) -> Rect2:
	if picture.x <= 0. or picture.y <= 0.: return Rect2(0, 0, 1, 1)
	var wide := (picture.x / picture.y) / (face.x / face.y)
	var scale := Vector2(1. / wide, 1.) if wide > 1. else Vector2(1., wide)
	return Rect2((Vector2.ONE - scale) * .5, scale)


func repaint() -> void:
	for id: String in screens:
		_show(id)
		var screen: Dictionary = screens[id]
		if screen.canvas and is_instance_valid(screen.canvas):
			screen.canvas.queue_redraw()
			screen.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	clock += delta
	_wait -= delta
	if _wait <= 0.:
		_wait = REFRESH
		# Apps open and close, stills arrive, agents start: follow them as Nooken's own screens do.
		for id: String in screens:
			if picture_for(id) != screens[id].picture: _show(id)
	var boards := screens.keys().filter(func(id): return screens[id].kind == "board" and not screens[id].picture)
	if boards.is_empty(): return
	if _logo_start < 0. and clock >= _next_logo:
		_logo_start = clock
		_next_logo = clock + LOOP_EVERY
		logo_passes += 1
	if _logo_start < 0.: return
	var frame := int((clock - _logo_start) * LOOP_RATE)
	if frame >= LOOP_FRAMES:
		frame = -1
		_logo_start = -1.
	if frame != logo_frame:
		logo_frame = frame
		for id: String in boards:
			screens[id].canvas.queue_redraw()
			screens[id].viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


# --- Painting --------------------------------------------------------------------

func _font(weight: int) -> Font:
	if not _fonts.has(weight):
		var variation := FontVariation.new()
		variation.base_font = FONT
		variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_fonts[weight] = variation
	return _fonts[weight]


## Draw one line, shortened with an ellipsis to fit `limit`, aligned at x like canvas text.
func _text(c: CanvasItem, value: String, x: float, y: float, limit: float, size: int, weight: int, color: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := _font(weight)
	var line := value
	if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > limit:
		while line and font.get_string_size(line + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > limit:
			line = line.left(-1)
		line = line.strip_edges(false, true) + "…"
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var left := x if align == HORIZONTAL_ALIGNMENT_LEFT else (x - width if align == HORIZONTAL_ALIGNMENT_RIGHT else x - width * .5)
	c.draw_string(font, Vector2(left, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _logo(c: CanvasItem, center: Vector2, size: float) -> void:
	var rect := Rect2(center - Vector2(size, size) * .5, Vector2(size, size))
	if logo_frame < 0:
		c.draw_texture_rect(STILL, rect, false)
	else:
		var cell := Rect2(Vector2((logo_frame % LOOP_COLUMNS) * LOOP_CELL, (logo_frame / LOOP_COLUMNS) * LOOP_CELL),
			Vector2(LOOP_CELL, LOOP_CELL))
		c.draw_texture_rect_region(LOOP, rect, cell)



## A board with nothing on it: the animated mark and the room's name, as the original's Logo wall.
func _paint_board(c: CanvasItem) -> void:
	c.draw_rect(Rect2(0, 0, BOARD.x, BOARD.y), TEAL)
	_logo(c, Vector2(520, 431), 290.)
	_text(c, TITLE, 1059, 437 + 80, 900, 225, 700, Color("#fff5d9"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(c, L10n.text("Drag an app or a photo here, or press E"), 900, 790, 1600, 44, 600, MINT, HORIZONTAL_ALIGNMENT_CENTER)


## A desk screen with no picture yet, in the original readout's colours.
func _paint_desk(c: CanvasItem) -> void:
	c.draw_rect(Rect2(0, 0, DESK.x, DESK.y), Color("#193d42"))
	_text(c, L10n.text("Work corner"), 25, 121, 625, 60, 700, Color("#fff8e6"))
