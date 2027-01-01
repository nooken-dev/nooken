extends Node3D
## Permanent, unfurnished terrain. The buildable rectangle is level at Y=0.
## UV.x is distance in metres from the surf, vertex alpha locates the grass/sand seam.

signal region_changed

const Config := preload("res://config/game_config.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const Archipelago := preload("res://world/scenery/archipelago.gd")
const Region := preload("res://world/regions/region.gd")
const MEADOW := preload("res://world/scenery/meadow.gdshader")
const WATER := preload("res://world/scenery/water.gdshader")
const REFLECTIONS := preload("res://world/regions/reflection_atlas.res")
const WATER_COLORS := {
	"bay": [Vector3(.068,.516,.398),Vector3(.009,.259,.351),Vector3(.006,.082,.289)],
	"coral": [Vector3(.26,.778,.584),Vector3(.015,.589,.58),Vector3(.012,.314,.592)],
	"alpine": [Vector3(.122,.472,.41),Vector3(.024,.289,.344),Vector3(.022,.144,.278)],
	"autumn": [Vector3(.359,.533,.313),Vector3(.13,.367,.324),Vector3(.028,.224,.297)],
	"mist": [Vector3(.107,.347,.365),Vector3(.047,.214,.312),Vector3(.039,.103,.218)],
}
const SLICES := 288
const TIDE := -.83
const PIER_LEVEL := -.377
const BODY_RADIUS := .366
const POST_CLEARANCE := BODY_RADIUS+.163
const FIRST_POST_Z := 20.523
const RAIL_X := 1.34
const LAND_Y := [0.,0.,0.,-.016,-.064,-.136,-.236,-.281,-.312,-.411,-.592,TIDE,TIDE-.43,TIDE-1.22]
const FLAT := Vector2(19.,15.)
const AXES := Vector2(22.65,18.85)
var _seascape := Archipelago.new()
var grass := preload("res://world/scenery/grass.gd").new()
var water_effects := preload("res://world/scenery/water_effects.gd").new()
var _lawn: ShaderMaterial
var _compact_meadow: Shader
var _meadow_shader := MEADOW
var _region := Region.new()
var region := "bay"
var _surfaces: Array[ShaderMaterial] = []
var _built := false
var _evening := 0.
var _shore := PackedVector3Array()
var _directions := PackedVector2Array()
var _radii: Array[PackedFloat32Array] = []


func setup() -> void:
	if _built:
		return
	_built = true
	var meadow := _surface("Meadow",_meadow_shader)
	_read_shore(meadow.mesh)
	_lawn = meadow.material_override
	add_child(grass)
	grass.setup(self)
	_surfaces.append(grass.paint)
	var tide := _surface("Tide",WATER)
	add_child(water_effects)
	water_effects.setup(tide,TIDE,FLAT)
	for material in _surfaces:
		material.set_shader_parameter("strokes",Pieces.STROKES)
	var pier := Pieces.make("pier")
	add_child(pier)
	pier.position.y = PIER_LEVEL
	_seascape.name = "Archipelago"
	add_child(_seascape)
	_seascape.setup(self)
	add_child(_region)
	_region.setup()
	set_region(region)
	set_time(_evening)
	_configure_ocean()
	Config.watch(self,["world.ocean","world.ocean.coral","world.ocean.alpine","world.ocean.autumn","world.ocean.mist"],_configure_ocean)


func set_compact_meadow(compact: bool) -> void:
	# On integrated Low, reuse the existing brush sample until the player
	# opts into richer ground materials. Keep one mesh in either mode.
	if compact and not _compact_meadow:
		_compact_meadow = Shader.new()
		_compact_meadow.code = "#define COMPACT_MEADOW\n" + MEADOW.code
	_meadow_shader = _compact_meadow if compact else MEADOW
	if _lawn and _lawn.shader != _meadow_shader: _lawn.shader = _meadow_shader


func layout(tiles: Texture2D, boxes: Dictionary) -> void:
	_lawn.set_shader_parameter("paths",tiles)
	grass.layout(tiles,boxes)


func _configure_ocean() -> void:
	var surface := water_effects.material
	var speed := Config.number("world.ocean","wave_speed",1.,0.,4.)
	var height := Config.number("world.ocean","wave_height",1.,0.,2.)
	for shore: ShaderMaterial in [surface, _lawn]:
		shore.set_shader_parameter("wave_speed",speed)
		shore.set_shader_parameter("wave_height",height)
	surface.set_shader_parameter("harbour_reflections",Config.flag("world.ocean","harbour_reflections",true))
	surface.set_shader_parameter("foam_color",Config.vector3("world.ocean","foam_color",Vector3(.85,.971,.876)).clamp(Vector3.ZERO,Vector3.ONE))
	surface.set_shader_parameter("horizon_tint",Config.vector3("world.ocean","horizon_water",Vector3(.064,.195,.433)).clamp(Vector3.ZERO,Vector3.ONE))
	_water_palette(surface)


func _water_palette(surface: ShaderMaterial) -> void:
	var section := "world.ocean" if region=="bay" else "world.ocean."+region
	var colors: Array = WATER_COLORS[region]
	surface.set_shader_parameter("shallow_tint",Config.vector3(section,"shallow_water",colors[0]).clamp(Vector3.ZERO,Vector3.ONE))
	surface.set_shader_parameter("lagoon_tint",Config.vector3(section,"lagoon_water",colors[1]).clamp(Vector3.ZERO,Vector3.ONE))
	surface.set_shader_parameter("deep_tint",Config.vector3(section,"open_water",colors[2]).clamp(Vector3.ZERO,Vector3.ONE))


func set_region(kind: String) -> void:
	var previous := region
	region = Region.key(kind)
	if not _built:
		return
	var index := Region.IDS.find(region)
	for surface in _surfaces:
		surface.set_shader_parameter("region_id", index)
		if surface == water_effects.material:
			_water_palette(surface)
			var cape := Archipelago.HEADLAND if index==0 else Region.ANCHOR
			surface.set_shader_parameter("landmark_position",Vector2(cape.x,cape.z))
	_seascape.set_home(region == "bay")
	_region.set_region(region)
	if region != previous:
		region_changed.emit()


func set_time(night: float, sun := Vector3(-.59,.73,.81)) -> void:
	_evening = clampf(night,0.,1.)
	for surface in _surfaces:
		surface.set_shader_parameter("evening", _evening)
		if surface == water_effects.material:
			surface.set_shader_parameter("sun_bearing", Vector2(sun.x,sun.z).normalized())
	Pieces.set_time(_evening)
	_seascape.set_time(_evening)
	_region.set_time(_evening)


func set_weather(amount: Vector2, cover: Texture2D) -> void:
	for surface in _surfaces:
		surface.set_shader_parameter("precipitation", amount)
		if surface != water_effects.material:
			surface.set_shader_parameter("weather_cover", cover)
	Pieces.set_weather(amount)
	_seascape.set_weather(amount)
	_region.set_weather(amount)


## Build a lookup once from the actual bank contours. Godot may reorder
## vertices at import. The outermost level point at each angle is the lip.
func _read_shore(meadow: Mesh) -> void:
	var levels := PackedFloat32Array(LAND_Y)
	_directions.resize(SLICES)
	_radii.resize(SLICES)
	for i in SLICES:
		_radii[i] = PackedFloat32Array()
		_radii[i].resize(levels.size())
	var points: PackedVector3Array = meadow.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex in points:
		var point := Vector2(vertex.x,vertex.z)
		var i := posmod(roundi((point / AXES).angle() * SLICES/TAU),SLICES)
		var row := levels.rfind(vertex.y)
		_radii[i][row] = maxf(_radii[i][row],point.length())
		if row == 5:
			_directions[i] = point.normalized()
	# Edge XZ and beach width for the map, wildlife and decoration.
	for i in SLICES:
		var edge := _directions[i]*_radii[i][5]
		_shore.append(Vector3(edge.x,edge.y,_radii[i][11]-_radii[i][5]))


func _shore_sample(angle: float) -> Vector3:
	# Keep the shoreline tangent continuous for animals following the surf.
	var station := angle*SLICES/TAU
	var start := floori(station)
	var i := posmod(start,SLICES)
	return _shore[i].cubic_interpolate(_shore[(i+1)%SLICES],
			_shore[posmod(i-1,SLICES)],_shore[(i+2)%SLICES],station-start)


func _coast(angle: float) -> Vector2:
	var sample := _shore_sample(angle)
	return Vector2(sample.x,sample.y)


func _beach_width(angle: float) -> float:
	return _shore_sample(angle).z


## Point arguments are world XZ. The island is a rounded rectangle with an
## irregular outline. The pier runs along +Z. Only decorative objects outside
## this walkable area are tall enough to obstruct movement.
func can_walk(point: Vector2) -> bool:
	# Bounds include a body margin around the rope posts and deck edges.
	if absf(point.x) < RAIL_X-POST_CLEARANCE and point.y >= 19.8 and point.y <= 29.-BODY_RADIUS:
		return true
	if absf(point.x) < 2.252-POST_CLEARANCE and point.y >= 26.082+POST_CLEARANCE and point.y <= 29.-BODY_RADIUS:
		return true
	# Walk around the post where the beach meets the pier. The first rope
	# keeps feet off the side of the deck as the beach falls away.
	if point.y >= FIRST_POST_Z-POST_CLEARANCE:
		var dx := absf(point.x)-RAIL_X
		var dz := maxf(0.,FIRST_POST_Z-point.y)
		if dx*dx+dz*dz < POST_CLEARANCE*POST_CLEARANCE:
			return false
	return _land_height(point) >= -.641


func ground_height(point: Vector2) -> float:
	var y := _land_height(point)
	if point.y >= 19.8 and point.y <= 29.:
		if absf(point.x) <= 1.33 or (point.y >= 26.22 and absf(point.x) <= 2.28):
			return maxf(y,PIER_LEVEL)
	return y


func _land_height(point: Vector2) -> float:
	if absf(point.x) <= FLAT.x and absf(point.y) <= FLAT.y:
		return 0.
	# Follow the bank diagonals from the Blender mesh so feet stay on the sand.
	var sector := posmod(floori((point / AXES).angle() * SLICES/TAU),SLICES)
	var next := (sector+1)%SLICES
	var u := _directions[sector]
	var v := _directions[next]
	var det := u.cross(v)
	var x := point.cross(v)/det
	var z := u.cross(point)/det
	var a := _radii[sector]
	var b := _radii[next]
	if x/a[2]+z/b[2] <= 1.:
		return 0.
	for j in range(3,a.size()):
		if x/a[j]+z/b[j] <= 1.:
			var t: float
			if x/a[j-1]+z/b[j] >= 1.:
				t = (x+z*a[j]/b[j]-a[j-1])/(a[j]-a[j-1])
			else:
				t = (z+x*b[j-1]/a[j-1]-b[j-1])/(b[j]-b[j-1])
			return lerpf(LAND_Y[j-1],LAND_Y[j],clampf(t,0.,1.))
	return LAND_Y.back()


func _surface(label: String, shader: Shader) -> MeshInstance3D:
	var skin := ShaderMaterial.new()
	skin.shader = shader
	if shader == WATER:
		skin.set_shader_parameter("harbour_map",REFLECTIONS)
		skin.set_shader_parameter("berths",PackedVector4Array(Archipelago.MOORINGS))
	_surfaces.append(skin)
	var item := MeshInstance3D.new()
	item.mesh = Pieces.mesh_for("coast/"+label.to_lower())
	item.name = label
	item.material_override = skin
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(item)
	return item
