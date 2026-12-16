extends RefCounted
## The parallax layer between the walkable headlands and high alpine
## skyline. Split the backdrop into districts so ground beyond the viewer's
## field of view never reaches the GPU.
const Geometry := preload("res://field/geometry.gd")
const Terrain := preload("res://field/terrain.gd")
var rng := RandomNumberGenerator.new()
var stone_patches := {}
var pine_patches := {}
var terrain_body := StaticBody3D.new()
var pebbles := Geometry.new()
var hill: Terrain
var parent: Node3D


func build(scene: Node3D, terrain: Terrain, paint: Material) -> void:
	parent = scene
	hill = terrain
	terrain_body.name = "Ridge"
	parent.add_child(terrain_body)
	rng.seed = 420606
	var places: Array[Vector4] = [
		Vector4(-76,-97,29,5.3),Vector4(-43,-128,31,7.1),Vector4(5,-150,25,5.6),
		Vector4(44,-114,22,8),Vector4(-75,-20,21,9),Vector4(-54,22,21,14),
		Vector4(4,78,22,12),Vector4(43,66,32,17),Vector4(90,27,31,17),
		Vector4(83,-45,26,12),Vector4(-94,60,26,15),
		Vector4(-50,-47,8,4.8),Vector4(-44,-45,4.0,3.8),
		Vector4(-29,-65,6.3,2.4),Vector4(-10,-29,2.5,1.45),
		Vector4(-38,-15,7.3,4.1), Vector4(-33,-11,3.1,2.1)
	]
	for p in places:
		_headland(Vector3(p.x,Terrain.LAKE,p.y),p.z,p.w)
	for i in 360:
		var x := rng.randf_range(-60.0,64.0)
		var z := rng.randf_range(-68.0,52.0)
		if x < 30.0 and z > -46 and z < 27:
			continue
		var p := hill.point(x,z)
		if p.y < Terrain.LAKE + 0.3 or hill.path(x,z) < 0.95:
			continue
		_conifer(p,rng.randf_range(2.4,7.2),true)
	for i in 23:
		var z := -13.0 - i*1.22
		var x := -7.3+10.6*smoothstep(12.0,29.0,-z) + rng.randf_range(-0.6,0.5)
		var base := hill.point(x,z,-1.37)
		if base.distance_to(Vector3(11,-1.25,-32)) > 7.3:
			_bluff(base, rng.randf_range(0.8,2.4),rng.randf_range(1.35,2.31),1.4)
	# Graded slopes at the east rim. Their rock breaks the horizon when
	# circling the screen or coming down from the highest points.
	for i in 50:
		var z := rng.randf_range(-46,37.0)
		var x := rng.randf_range(33.0,58.0)
		var width := rng.randf_range(1.5,3.9)
		var height := rng.randf_range(1.95,4.4)
		var base := hill.point(x,z,-1.1)
		_bluff(base,width,height,2.55)
		if height>1.8:
			_boulder(base+Vector3.UP*(height-1.66),minf(minf(width,2.55)*0.87,1.64))
	_trail()
	var shale := paint.duplicate() as ShaderMaterial
	shale.set_shader_parameter("structure",0.08)
	for key: Vector2i in stone_patches:
		stone_patches[key].finish(terrain_body,"Slate_%s_%s"%[key.x,key.y],shale)
	for key: Vector2i in pine_patches:
		pine_patches[key].finish(terrain_body,"Pines_%s_%s"%[key.x,key.y],shale)
	var stones := pebbles.finish(parent,"Riverstone",paint,true)
	stones.visibility_range_end = 58


func _patch(map: Dictionary, p: Vector3) -> Geometry:
	var cell := Vector2i(floori(p.x/48.0),floori(p.z/48.0))
	if not map.has(cell):
		map[cell] = Geometry.new()
	return map[cell]


func _boulder(p: Vector3, size: float) -> void:
	var hit := CollisionShape3D.new()
	var rock := SphereShape3D.new()
	rock.radius = size
	hit.shape = rock
	hit.position = p
	terrain_body.add_child(hit)


func _headland(c: Vector3, radius: float, high: float) -> void:
	var outcrop := _patch(stone_patches,c)
	var base := c - Vector3.UP*0.3
	outcrop.crown(base,Vector3(radius,high,radius*0.79),Color("344b5e"),Color("8da744"),0.13,15,8)
	for i in 19:
		var angle := TAU*i/19
		var size := radius*rng.randf_range(0.17,0.34)
		var x := cos(angle)*radius*0.83
		var z := sin(angle)*radius*0.65
		var p := base + Vector3(x,0,z)
		_bluff(p,size, high*rng.randf_range(0.35,0.86),size*0.92)
		if i%4==0:
			var rock := p + Vector3(cos(angle),0,sin(angle))*radius*rng.randf_range(0.4,0.71)
			_bluff(rock,size*0.64,high*rng.randf_range(0.09,0.28),size*0.61)
	for i in mini(84, int(radius*2.22)):
		var angle := rng.randf_range(0,TAU)
		var d := sqrt(rng.randf())*0.75
		var p := base + Vector3(cos(angle)*d*radius,sqrt(1.0-d*d)*high-0.35,sin(angle)*d*radius*0.79)
		_conifer(p,rng.randf_range(1.7,4.3)*clampf(radius*0.135,0.41,1.13))


func _bluff(bottom: Vector3, radius: float, height: float, thickness: float) -> void:
	var outcrop := _patch(stone_patches,bottom)
	var width := rng.randf_range(-0.23,0.23)
	var phase := rng.randf_range(0,7.0)
	var wall := Color("686d73").lerp(Color("b1a494"),rng.randf())
	var support := outcrop.points.size()
	for j in 5:
		var ring: float = [1.07,0.97,0.91,0.75,0.0][j]
		var level: float = [-0.78,0.27,0.82,0.96,1.0][j]
		for k in 9:
			var a := TAU*k/9.0 + phase
			var w := ring*(1.03+sin(k*5.13+phase)*0.15 + sin(j*6.85+phase)*0.066)
			var x := (cos(a)*w + level*width)*radius
			var z := sin(a)*w*thickness
			var y := height * (level + 0.084*ring*sin(k*9.13-phase) + (0.11*x/radius))
			var n := Vector3(cos(a), [0.1,0.12,0.23,0.83,7.0][j],sin(a)).normalized()
			var col := wall if j<3 else Color("97a858").lerp(wall,0.17)
			if j==0:
				col = Color("2d4654")
			elif j==1:
				col = col.lerp(Color("364656"),0.41)
			col = col.lerp(Color("3c485e"),0.33*maxf(0.0,cos(k*7.13+phase)))
			col = col.lerp(Color("d9c493"),0.13*maxf(0.0,sin(k*3.91+phase+j*0.41)))
			var t := outcrop.put(bottom+Vector3(x,y,z),n,col)
			if j:
				var other := support+j*9+(k+1)%9
				outcrop.join_quad(t-9,other-9,other,t)


func _conifer(p: Vector3, h: float, reachable := false) -> void:
	var cypress := _patch(pine_patches,p)
	if reachable:
		var hit := CollisionShape3D.new()
		var wood := CylinderShape3D.new()
		wood.height = h*0.78
		wood.radius = h*0.036
		hit.shape = wood
		hit.position = p+Vector3.UP*h*0.32
		terrain_body.add_child(hit)
	var low := Color("1c4051").lerp(Color("234946"),rng.randf())
	var high := Color("458269").lerp(Color("95a345"),rng.randf())
	var wide := rng.randf_range(0.096,0.171)*h
	cypress.rod(p-Vector3.UP*0.32,p+Vector3.UP*h*0.63,h*0.038,h*0.019,Color("5c493c"),5)
	var lean := rng.randf_range(-0.072,0.06)*h
	var base := cypress.points.size()
	for level in 7:
		var radius: float = [0.07,1.0,0.52,0.88,0.24,0.54,0.013][level]
		var y: float = [0.105,0.22,0.42,0.43,0.68,0.67,1.0][level]
		for k in 6:
			var a := TAU*k/6.0 + 0.32*level
			var wobble := rng.randf_range(0.8,1.22) * radius * wide
			var q := p + Vector3(y*y*lean + wobble*cos(a),h*(y+rng.randf_range(-0.056,0.04)*radius),wobble*sin(a))
			var n := Vector3(cos(a),0.48,sin(a)).normalized()
			var tint := low.lerp(high, clampf(y*0.84 - 0.24*cos(a) - 0.18*(level%2),0.0,1.0))
			var i := cypress.put(q,n,tint)
			if level:
				var b := base+level*6+(k+1)%6
				cypress.join_quad(i-6,b-6,b,i)


func _trail() -> void:
	for t in 196:
		var z := rng.randf_range(-23.0,27.0)
		var x := hill.lane(z) + rng.randf_range(-1.17,1.17)
		var size := rng.randf_range(0.036,0.21)
		var top := Color("e1b37b").lerp(Color("f9d8a6"),rng.randf())
		pebbles.crown(hill.point(x,z),Vector3(size,0.019,size*0.64),Color("996951"),top,0.31,6,3)
	for cluster: Vector3 in [
		Vector3(-2.48,0.38,10.7),Vector3(3.34,0.53,10.21),
		Vector3(-5.35,0.67,5.95),Vector3(-5.80,0.40,1.65),Vector3(0.52,0.36,2.45),
		Vector3(8.0,0.69,3.3),Vector3(8.15,0.41,-3.73),Vector3(0.0,0.68,-6.0),
		Vector3(12.4,0.91,-12.2),Vector3(10.2,0.96,-19.5),Vector3(1.0,0.56,-18.4),
		Vector3(21.6,1.53,-15.4),Vector3(14.7,0.47,25.0),Vector3(7.6,0.76,16.6)
	]:
		for k in 8:
			var a := rng.randf()*TAU
			var r := cluster.y*rng.randf_range(0.19,1.17)
			var p := hill.point(cluster.x+cos(a)*cluster.y,cluster.z+sin(a)*cluster.y,-0.045)
			if hill.path(p.x,p.z) < 0.55:
				continue
			if r>0.35:
				_boulder(p+Vector3.RIGHT*0.108*r,0.84*r)
			var tint := Color("cdc3aa").lerp(Color("737581"),rng.randf())
			pebbles.crown(p,Vector3(r*1.34,0.81*r,r),Color("4c5261"),tint,0.31,9,6,0.21*r)
