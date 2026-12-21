extends Node3D
## Permanent, unfurnished terrain. The buildable rectangle is level at Y=0.
## UV.x is distance in metres from the surf, UV.y locates the grass/sand seam.

const Config := preload("res://config/game_config.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const Archipelago := preload("res://world/scenery/archipelago.gd")
const Region := preload("res://world/regions/region.gd")
const MEADOW := preload("res://world/scenery/meadow.gdshader")
const WATER := preload("res://world/scenery/water.gdshader")
const REFLECTIONS := preload("res://world/regions/reflection_atlas.res")
const WATER_COLORS := {
	"bay": [Vector3(.179,.628,.496),Vector3(.033,.464,.449),Vector3(.013,.264,.401)],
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
const LAND_SAND := [0.,0.,0.,.05,.08,.25,.46,.73,1.,1.,1.,1.,1.,1.]
const FLAT := Vector2(19.,15.)
const AXES := Vector2(22.65,18.85)
var _seascape := Archipelago.new()
var _region := Region.new()
var region := "bay"
var _surfaces: Array[ShaderMaterial] = []
var _built := false
var _evening := 0.
var _directions := PackedVector2Array()
var _radii: Array[PackedFloat32Array] = []


func setup() -> void:
	if _built:
		return
	_built = true
	_make_coast(false)
	_make_coast(true)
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


func _configure_ocean() -> void:
	for surface in _surfaces:
		if surface.shader != WATER:
			continue
		surface.set_shader_parameter("wave_speed",Config.number("world.ocean","wave_speed",1.,0.,4.))
		surface.set_shader_parameter("wave_height",Config.number("world.ocean","wave_height",1.,0.,2.))
		surface.set_shader_parameter("harbour_reflections",Config.flag("world.ocean","harbour_reflections",true))
		surface.set_shader_parameter("foam_color",Config.vector3("world.ocean","foam_color",Vector3(.85,.971,.876)).clamp(Vector3.ZERO,Vector3.ONE))
		surface.set_shader_parameter("horizon_tint",Config.vector3("world.ocean","horizon_water",Vector3(.191,.473,.621)).clamp(Vector3.ZERO,Vector3.ONE))
		_water_palette(surface)


func _water_palette(surface: ShaderMaterial) -> void:
	var section := "world.ocean" if region=="bay" else "world.ocean."+region
	var colors: Array = WATER_COLORS[region]
	surface.set_shader_parameter("shallow_tint",Config.vector3(section,"shallow_water",colors[0]).clamp(Vector3.ZERO,Vector3.ONE))
	surface.set_shader_parameter("lagoon_tint",Config.vector3(section,"lagoon_water",colors[1]).clamp(Vector3.ZERO,Vector3.ONE))
	surface.set_shader_parameter("deep_tint",Config.vector3(section,"open_water",colors[2]).clamp(Vector3.ZERO,Vector3.ONE))


func set_region(kind: String) -> void:
	region = Region.key(kind)
	if not _built:
		return
	var index := Region.IDS.find(region)
	for surface in _surfaces:
		surface.set_shader_parameter("region_id", index)
		if surface.shader == WATER:
			_water_palette(surface)
			var cape := Archipelago.HEADLAND if index==0 else Region.ANCHOR
			surface.set_shader_parameter("landmark_position",Vector2(cape.x,cape.z))
	_seascape.set_home(region == "bay")
	_region.set_region(region)


func set_time(night: float) -> void:
	_evening = clampf(night,0.,1.)
	for surface in _surfaces:
		surface.set_shader_parameter("evening", _evening)
	Pieces.set_time(_evening)
	_seascape.set_time(_evening)
	_region.set_time(_evening)


func set_weather(amount: Vector2, cover: Texture2D) -> void:
	for surface in _surfaces:
		surface.set_shader_parameter("precipitation", amount)
		if surface.shader == MEADOW:
			surface.set_shader_parameter("weather_cover", cover)
	Pieces.set_weather(amount)
	_seascape.set_weather(amount)
	_region.set_weather(amount)


func _coast(angle: float) -> Vector2:
	# The superellipse leaves a margin even at (19,15).
	var v := Vector2.from_angle(angle)
	var radius := 1. / pow(pow(absf(v.x),8.) + pow(absf(v.y),8.),.125)
	var edge := v * AXES * radius
	var ripple := .52*sin(angle*7.) + .49*sin(angle*4.+.2) + .21*sin(angle*13.)
	edge += edge.normalized()*ripple
	if edge.y > 0.:
		var weight := 1.-smoothstep(1.68,4.65,absf(edge.x))
		edge *= lerpf(1.,18.62/maxf(.001,edge.y),weight)
	return edge


func _beach_width(angle: float) -> float:
	var sand := 2.61 + .53*sin(angle*3.) + .36*cos(angle*8.+.33)
	return lerpf(sand,3.15,1.-smoothstep(.083,.294,absf(wrapf(angle-PI*.5,-PI,PI))))


func _offsets(radius: float, sand: float) -> Array:
	return [-radius,-.86,-.32,-.214,-.094,.026,.184,.286,.402,
			sand*.45,sand*.78,sand,sand+.71,sand+1.3]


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
	# Resolve the same two triangles used by _make_coast rather than fitting a
	# second analytic surface, which can move feet through the curved bank.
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


func _make_coast(ocean: bool) -> void:
	var points := PackedVector3Array()
	var tex := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var ring_count := 0
	for i in SLICES:
		var a := TAU*float(i)/SLICES
		var edge := _coast(a)
		var outward := edge.normalized()
		var radius := edge.length()
		var sand := _beach_width(a)
		# Relative radial offset, height, sand factor.
		var rings := []
		if not ocean:
			var offsets := _offsets(radius,sand)
			var distances := PackedFloat32Array()
			_directions.append(outward)
			for n in LAND_Y.size():
				distances.append(radius+offsets[n])
				rings.append([offsets[n],LAND_Y[n],LAND_SAND[n]])
			_radii.append(distances)
		if ocean:
			for distance in [-.64,0.,.46,1.,2.,3.5,5.3,7.7,11.,15.,21.,30.,44.,68.,120.,240.]:
				rings.append([sand+distance,TIDE,1.])
		ring_count = rings.size()
		for j in ring_count:
			var offset: float = rings[j][0]
			var pos := outward*(radius+offset)
			points.append(Vector3(pos.x,rings[j][1],pos.y))
			tex.append(Vector2(offset-sand,rings[j][2]))
			if j+1 < ring_count:
				var p := i*ring_count+j
				var q := ((i+1)%SLICES)*ring_count+j
				indices.append_array(PackedInt32Array([p,p+1,q+1]))
				if ocean or j != 0:
					indices.append_array(PackedInt32Array([p,q+1,q]))
	for i in SLICES:
		for j in ring_count:
			if ocean or j == 0:
				normals.append(Vector3.UP)
			else:
				var across := points[((i+1)%SLICES)*ring_count+j] - points[posmod(i-1,SLICES)*ring_count+j]
				var out := points[i*ring_count+mini(ring_count-1,j+1)] - points[i*ring_count+j-1]
				normals.append(across.cross(out).normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var skin := ShaderMaterial.new()
	skin.shader = WATER if ocean else MEADOW
	if ocean:
		skin.set_shader_parameter("harbour_map",REFLECTIONS)
		skin.set_shader_parameter("berths",PackedVector4Array(Archipelago.MOORINGS))
	_surfaces.append(skin)
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.name = "Tide" if ocean else "Meadow"
	item.material_override = skin
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(item)
