## Nooken's physical objects. Models are grounded at y=0 and face local +Z.
## Each moving assembly gets its own mesh. Static detail shares one material
## and draw call per assembly, including the keys, lettering and hardware.
extends RefCounted

const GLAZE := preload("res://features/objects/glaze.gdshader")
const Paint := preload("res://assets/shaders/paint_material.gd")
const STROKES := preload("res://world/scenery/strokes.res")
const POSTCARD := preload("res://features/objects/postcard.gdshader")
const STYLES := ["Harbour", "Apricot", "Ink", "Wisteria", "Tide", "Sunflower"]

# The column order is also used by the model baker in scripts/objects/clay.py.
# Fixed colour, oak, honey, bark, shell, main, shade, accent, pop, porcelain,
# ink, fabric, weave, brass, trim, alphas, modifiers, action, three legend inks.
const DYES := [
	"ffffff b97440 e7a667 7b4536 fff1d7 45bbae 226b70 f78153 ffd661 fff6e0 342d40 50b9a0 f9dfae ffbd56 ef8251 fff2d3 55baad fd8051 634437 382c40 382c40",
	"ffffff bb6747 f1a778 873f3b fff3e5 f38a73 a84d56 6ec6b8 f4c45c ffe9d5 523344 e98c78 ffe4bb ffc467 7cb0a6 ffd2ba fb9980 6cccc7 6f4646 492d3b 492d3b",
	"ffffff 6b4950 a06752 452e3d e7d8c8 4b4d69 31344e e7ad58 65d2c3 f6ead1 29273e 50567d 88cabe f4bd66 63c9bd 515573 35374e 216763 f8dfc4 fff0d8 fff0d8",
	"ffffff c88464 f4c299 854d56 fff3ef b294d0 77528d 6cbfc2 f7c779 fff3e6 493354 be9dcc ffddc8 ffd679 f09ca9 ecd9ff c1a1e0 83d5c9 684878 493750 493750",
	"ffffff a46e54 deb383 704849 f3ebd5 65a4cf 3a5980 f9786a ffd477 f4f6e8 2d3450 65a5ca fff0ce c48e59 ed7458 bce4fc 5d9fd6 f48267 344167 282740 282740",
	"ffffff c5843f f2bd70 794937 fef0cf eeb743 c27535 679a6a f18a5d fff4d8 413138 efb54e f9e6b9 ffd370 519674 ffe188 f9bf4e 8bc087 704433 3e3737 3e3737",
]

# Position, physical aperture, default postcard treatment. The real application
# may replace Screen.material_override with any live surface or media.
const SCREENS := {
	"tv": [Vector3(-.151, .797, .333), Vector2(1.384, .7785), 1],
	"computer": [Vector3(-.127, .574, .080), Vector2(.675, .421875), 0],
	"frame": [Vector3(0, .459, .123), Vector2(.689, .540), 6],
	"wall_frame": [Vector3(0, .520, .040), Vector2(1.13, .850), 5],
	"photo": [Vector3(0, .316, .038), Vector2(.405, .357), 4],
	"hub": [Vector3(-.124, .222, .249), Vector2(.392, .2205), 3],
}

static var _models: Dictionary = {}
static var _single_meshes: Dictionary[PackedScene, Mesh] = {}
static var _materials: Dictionary = {}
static var _palettes: Dictionary = {}
static var _screens: Dictionary = {}
static var _glass: StandardMaterial3D
static var _window_emission := 0.

static func model_path(kind: String) -> String:
	return "res://features/objects/meshes/%s.glb" % kind

## Single-piece props and MultiMesh hardware use the same finish as the
## furniture. Only the temporary import scene is freed. Instances share its mesh.
static func shared_mesh(scene: PackedScene) -> Mesh:
	if not _single_meshes.has(scene):
		var root := scene.instantiate() as Node3D
		set_style(root, 0)
		var part := root.get_node("Craft") as MeshInstance3D
		part.mesh.surface_set_material(0, part.material_override)
		_single_meshes[scene] = part.mesh
		root.free()
	return _single_meshes[scene]

static func make(kind: String, style: int = 0) -> Node3D:
	if not _models.has(kind):
		var path := model_path(kind)
		if not ResourceLoader.exists(path, "PackedScene"):
			push_error("Unknown object '%s'" % kind)
			return Node3D.new()
		_models[kind] = load(path)
	var instance := (_models[kind] as PackedScene).instantiate() as Node3D
	if kind == "keyboard":
		instance.set_meta(&"_keyboard_style", 0)
	set_style(instance, style)
	if kind == "door":
		# MSAA can extrapolate baked shading past the edge of a thin bevel.
		# The door's wood and hardware retain at least 20% of their dye.
		for part in instance.get_children():
			if part is MeshInstance3D:
				part.set_instance_shader_parameter(&"underpaint_floor", .20)
	if SCREENS.has(kind):
		var screen := MeshInstance3D.new()
		if not _screens.has(kind):
			var aperture := QuadMesh.new()
			aperture.size = SCREENS[kind][1]
			var art := ShaderMaterial.new()
			art.shader = POSTCARD
			art.set_shader_parameter("aspect", aperture.size.x / aperture.size.y)
			art.set_shader_parameter("scene", SCREENS[kind][2])
			if kind == "photo":
				art.set_shader_parameter("island", preload("res://assets/art/nooken-coast.png"))
			art.set_shader_parameter("paper", kind in ["frame", "wall_frame", "photo"])
			aperture.material = art
			_screens[kind] = aperture
		screen.mesh = _screens[kind]
		screen.name = "Screen"
		screen.position = SCREENS[kind][0]
		screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.add_child(screen)
	return instance

## Keep the same glaze on host furniture and location-specific palettes.
static func glaze(colors: PackedColorArray) -> ShaderMaterial:
	var paint := Paint.new(GLAZE)
	paint.set_shader_parameter("dyes", colors)
	paint.set_shader_parameter("strokes", STROKES)
	return paint

## Built windows share a thin transparent pane. Compensate for alpha blending
## so the pane reaches the same HDR brightness as the cottage's baked glass.
static func set_window_emission(amount: float) -> void:
	_window_emission = amount
	if not _glass: return
	var tint := Color(.51, .85, .96, .105)
	var strength := 8. / tint.a
	if RenderingServer.get_current_rendering_method() == "mobile":
		# Mobile clamps each channel before blending. Raise the luminous
		# pane's opacity instead of clipping it to a flat white rectangle.
		tint.a = lerpf(tint.a, .73, amount)
		strength = 4.
	_glass.albedo_color = tint
	_glass.emission_energy_multiplier = strength * amount

## Restyle in place, leaving a playing video or running application intact.
static func set_style(instance: Node3D, style: int) -> void:
	style = posmod(style, DYES.size())
	if instance.has_meta(&"_keyboard_style"):
		instance.set_meta(&"_keyboard_style", style)
	if not _materials.has(style):
		_materials[style] = glaze(_palette(style))
	for child in instance.get_children():
		# Only colour authored geometry. Live media, contact shadows and
		# generated print models may all be attached after instantiation.
		if child is MeshInstance3D and child.owner == instance:
			if child.name == &"Indicator" and child.material_override != null \
					and not _materials.values().has(child.material_override):
				continue
			if child.name == &"Glass":
				if _glass == null:
					_glass = StandardMaterial3D.new()
					_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					_glass.roughness = .16
					_glass.metallic_specular = .44
					_glass.emission_enabled = true
					_glass.emission = Color("ffbf68")
					set_window_emission(_window_emission)
				child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				child.material_override = _glass
			else:
				child.material_override = _materials[style]

static func _palette(style: int) -> PackedColorArray:
	style = posmod(style, DYES.size())
	if not _palettes.has(style):
		var palette := PackedColorArray()
		for hex in DYES[style].split(" "):
			palette.push_back(Color(hex).srgb_to_linear())
		_palettes[style] = palette
	return _palettes[style]

## Swatches are sRGB for Control.color, in letter/modifier/accent order.
static func keycap_color(group: int, style: int) -> Color:
	return _palette(style)[15 + clampi(group, 0, 2)].linear_to_srgb()

## Change an individual keyboard without mutating the shared case material.
## Each cap carries its matching ink. Repeated edits reuse the local material.
static func keycaps(instance: Node3D, letter_style: int, modifier_style: int, accent_style: int) -> void:
	if not instance.has_meta(&"_keyboard_style"):
		return
	var style := int(instance.get_meta(&"_keyboard_style"))
	var shell := instance.get_node("Craft") as MeshInstance3D
	var shared := _materials[style] as ShaderMaterial
	if style == letter_style and style == modifier_style and style == accent_style:
		shell.material_override = shared
		return
	var choices := Vector3i(letter_style, modifier_style, accent_style)
	var palette := _palette(style).duplicate()
	for i in 3:
		var source := _palette(choices[i])
		palette[15 + i] = source[15 + i]
		palette[18 + i] = source[18 + i]
	var mixed := shell.material_override as ShaderMaterial
	if mixed == shared or mixed == null or Paint.original(mixed.shader) != GLAZE:
		mixed = glaze(palette)
		shell.material_override = mixed
	else:
		mixed.set_shader_parameter("dyes", palette)

# Each side has three narrow leaves, each on its own depth track. They stack
# entirely within the jambs at x=±.827. No swing through an adjacent room.
static func set_open(instance: Node3D, amount: float) -> void:
	var u := clampf(amount, 0., 1.)
	for i in 3:
		var offset := lerpf((float(i) + .5) * (.698 / 3.), .827, u)
		var left := instance.get_node_or_null("Left%d" % i) as Node3D
		var right := instance.get_node_or_null("Right%d" % i) as Node3D
		if left and right:
			left.position.x = -offset
			right.position.x = offset

# The fifteen non-empty edge masks reduce to five rotated silhouettes.
# No exposed edge uses the middle sheet. Swapping a single shared mesh keeps
# the roof's material override intact for construction previews and cutaways.
const _ROOF_SHAPES := {
	0: "roof_centre", 1: "roof_eave", 3: "roof_corner",
	5: "roof_ridge", 7: "roof_end", 15: "roof",
}
static var _roofs: Dictionary = {}

## Exposed LOCAL edges use +Z=1, +X=2, -Z=4, -X=8. A lone tile defaults to 15.
static func set_roof_edges(instance: Node3D, mask: int) -> void:
	var shell := instance.get_node_or_null("Craft") as MeshInstance3D
	if not shell:
		return
	mask &= 15
	var turns := 0
	while not _ROOF_SHAPES.has(mask):
		mask = (mask >> 1) | ((mask & 1) << 3)
		turns += 1
	if not _roofs.has(mask):
		var path := "res://features/objects/meshes/%s.glb" % _ROOF_SHAPES[mask]
		var packed := load(path) as PackedScene
		var sample := packed.instantiate()
		_roofs[mask] = (sample.get_node("Craft") as MeshInstance3D).mesh
		sample.free()
	if shell.mesh != _roofs[mask]:
		shell.mesh = _roofs[mask]
	shell.rotation.y = turns * (PI * .5)
