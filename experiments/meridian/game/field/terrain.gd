extends RefCounted

const Geometry := preload("res://field/geometry.gd")
const TOWER := Vector2(11.0, -32.0)
const LAKE := -7.0
const PITCH := 0.5
const CELLS := 268
const CENTER := Vector3(0, 0, -10)
const GREEN := Color("699e44")
const GOLD := Color("b2b93e")
const SHADE := Color("447858")
const TRACK := Color("ebc489")

var relief := FastNoiseLite.new()
var field := FastNoiseLite.new()
var workshop_height := 0.0
var archive_height := 0.0
var breaks := FastNoiseLite.new()
var heights := PackedFloat32Array()
var cx := Vector2(CENTER.x, CENTER.z)
var colors := PackedColorArray()


func _init() -> void:
	relief.seed = 29229
	relief.frequency = 0.031
	relief.fractal_octaves = 4
	field.seed = 62196
	field.frequency = 0.101
	field.fractal_octaves = 3
	breaks.seed = 93212
	breaks.frequency = 0.44
	breaks.fractal_octaves = 2
	workshop_height = _relief(5.62,5.40)
	archive_height = _relief(17.35,-25.2)


func lane(z: float) -> float:
	var t := clampf((9.0 - z) / 41.0, 0.0, 1.0)
	return 11.0 * smoothstep(0.0, 1.0, t) - sin(TAU * t * 1.65) * 3.28 * sin(t * PI) + sin((z-9.0)*0.29)*1.25


func path(x: float, z: float) -> float:
	var track := absf(x - lane(z)) - 1.05 + breaks.get_noise_2d(x, z) * 0.32
	track += clampf(-32.0 - z, 0.0, 8.0)
	track = minf(track, Vector2(x, z).distance_to(TOWER) - 6.50)
	track = minf(track,Vector2(x,z).distance_to(Vector2(5.62,5.40))-1.56)
	track = minf(track,Vector2(x,z).distance_to(Vector2(17.35,-25.2))-1.47)
	return smoothstep(-0.34, 0.44, track)


func level(x: float, z: float) -> float:
	var y := _relief(x,z)
	y = lerpf(workshop_height,y,smoothstep(1.32,2.72,Vector2(x,z).distance_to(Vector2(5.62,5.40))))
	return lerpf(archive_height,y,smoothstep(1.45,3.23,Vector2(x,z).distance_to(Vector2(17.35,-25.2))))


func _relief(x: float, z: float) -> float:
	# Sweep down into the lake on the west. A firmer knoll supports the
	# instrument and keeps all three steps of the observatory walkable.
	var hills := relief.get_noise_2d(x, z)
	var detail := field.get_noise_2d(x, z)
	var western_bank := -13.0 + 15.35 * smoothstep(-6.0, 22.0, -z) + hills * 2.3
	var water := maxf(1.0 - smoothstep(-8.0, 7.0, x - western_bank), smoothstep(38.0, 53.0, -z - x*0.04))
	var base := 0.155 * z + 0.036 * x + 0.24 * sin(0.174*x - 0.183*z) + 0.13 * sin(0.57*x + 0.23*z) + hills * 0.72 + 0.13 * detail + 0.053 * maxf(0.0,-z-4.0)
	var east := smoothstep(6.0, 42.0, x) * (5.2 + hills * 11.0)
	base += east + smoothstep(12.0,45.0,z) * (3.2 + hills * 9.0)
	base = lerpf(base, LAKE - 1.6 + hills * 0.9, water)
	return lerpf(-1.25, base, smoothstep(6.8, 12.0, Vector2(x,z).distance_to(TOWER)))


func _swatch(x: float, z: float, y: float) -> Color:
	var leaf := field.get_noise_2d(x * 0.8, z * 1.6)
	var stone := breaks.get_noise_2d(x,z)
	var cover := relief.get_noise_2d(x+31.0,z)
	var tint := SHADE.lerp(GREEN, smoothstep(-0.75,0.20,leaf + cover * 0.43))
	tint = tint.lerp(GOLD, smoothstep(-0.12,0.68,cover + leaf * 0.58 + 0.20 * stone))
	var dirt := TRACK.lerp(Color("b0805a"), clampf(0.28 - leaf * 0.4 + stone * 0.34, 0.0, 1.0))
	tint = dirt.lerp(tint, path(x,z))
	tint = tint.lerp(Color("878270"), smoothstep(50.0, 65.0, absf(x) + stone * 2.0))
	tint = tint.lerp(Color("d4c298"), 1.0 - smoothstep(LAKE + 0.4, LAKE + 1.7, y))
	return tint * Color(1.0 + stone*0.064, 0.99 + stone*0.08, 1.0 + stone*0.08)


func ground(parent: Node3D, paint: Material, sea: Material) -> void:
	var row := CELLS+1
	heights.resize(row * row)
	colors.resize(row * row)
	for v in row:
		var z := (v - CELLS*0.5) * PITCH + CENTER.z
		for u in row:
			var x := (u - CELLS*0.5) * PITCH + CENTER.x
			var y := level(x, z)
			var k := v*row + u
			heights[k] = y
			colors[k] = _swatch(x,z,y)
	# Frustum-cull the back of the landscape and omit faces below the
	# opaque water. Keep the exact same samples for grass and physics.
	var turf := Node3D.new()
	turf.name = "Sward"
	parent.add_child(turf)
	const PANEL := 45
	for j in range(0,CELLS,PANEL):
		for i in range(0,CELLS,PANEL):
			_panel(turf,paint,i,j,mini(CELLS,i+PANEL),mini(CELLS,j+PANEL))
	var body := StaticBody3D.new()
	body.name = "Landscape"
	var collider := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	shape.map_width = row
	shape.map_depth = row
	shape.map_data = heights
	collider.shape = shape
	collider.position = CENTER
	collider.scale = Vector3(PITCH,1,PITCH)
	body.add_child(collider)
	parent.add_child(body)
	var lake := Geometry.new()
	lake.quad(Vector3(-240,LAKE,-240), Vector3(240,LAKE,-240), Vector3(240,LAKE,240), Vector3(-240,LAKE,240), Color("54acbc"))
	lake.finish(parent, "Strait", sea)


func _panel(turf: Node3D, paint: Material, left: int, top: int, right: int, bottom: int) -> void:
	# Normals use neighbours in the full grid, including across panel edges.
	var patch := Geometry.new()
	var row := CELLS+1
	var width := right-left+1
	for v in range(top,bottom+1):
		var z := (v-CELLS*0.5)*PITCH+CENTER.z
		for u in range(left,right+1):
			var x := (u-CELLS*0.5)*PITCH+CENTER.x
			var k := v*row+u
			var dx := heights[k-int(u>0)] - heights[k+int(u<CELLS)]
			var dz := heights[k-row*int(v>0)] - heights[k+row*int(v<CELLS)]
			var n := Vector3(dx,PITCH*2.0,dz).normalized()
			var index := patch.put(Vector3(x,heights[k],z),n,colors[k])
			if v==top or u==left:
				continue
			if maxf(maxf(heights[k],heights[k-1]),maxf(heights[k-row],heights[k-row-1])) < LAKE-0.05:
				continue
			patch.join_quad(index-width-1,index-width,index,index-1)
	patch.finish(turf,"Sward_%s_%s"%[left,top],paint)


func point(x: float, z: float, y := 0.0) -> Vector3:
	return Vector3(x, level(x,z) + y, z)


func pigment(x: float, z: float) -> Color:
	var u := clampi(roundi((x-CENTER.x)/PITCH + CELLS*0.5), 0, CELLS)
	var v := clampi(roundi((z-CENTER.z)/PITCH + CELLS*0.5), 0, CELLS)
	return colors[u+v*(CELLS+1)]
