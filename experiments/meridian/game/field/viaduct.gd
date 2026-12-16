extends StaticBody3D
## The lookout and survey station are connected by this arcaded viaduct.
## Its level deck and two continuous parapets are independent of the masonry.
const Geometry := preload("res://field/geometry.gd")
const STONE := Color("e0c8a4")
const SHELL := Color("fff1cc")
const SHADE := Color("ad977f")
const ACCENT := Color("195261")
const BRASS := Color("d79547")
const WEST := Vector3(-40,-1.25,-42)
const EAST := Vector3(10,-1.25,-32)
const RADIUS := 5.30
const COUNT := 6
const WALK := 1.68
const START := 4.75
var stone := Geometry.new()
var span := 0.0


func build(parent: Node3D, material: Material) -> void:
	name = "SunRoad"
	parent.add_child(self)
	position = WEST
	var x := WEST.direction_to(EAST)
	basis = Basis(x,Vector3.UP,x.cross(Vector3.UP))
	var length := WEST.distance_to(EAST)
	span = (length-2.0*START)/COUNT
	for i in COUNT+1:
		_pier(START + i*span)
		if i < COUNT:
			_portal(START + i*span + span*0.5)
	stone.block(Vector3(length*0.5,-0.205,0),Vector3(length-2.0*START,0.39,3.36),STONE)
	var slabs := 36
	var width := (length-2.0*START)/slabs
	for i in slabs:
		var pos := Vector3(START + width*(i+0.5),-0.02,0)
		stone.block(pos,Vector3(width-0.025,0.04,3.19),STONE.lerp(SHELL,sin(3.2*i)*0.16+0.23))
	for side: float in [-1,1]:
		stone.block(Vector3(length*0.5,-0.12,side*WALK),Vector3(length-2.0*START,0.12,0.14),SHELL)
		stone.block(Vector3(length*0.5,-0.29,side*WALK),Vector3(length-2.0*START,0.085,0.09),ACCENT)
		for y: float in [0.27,0.73]:
			var a := Vector3(START,y,side*(WALK-0.08))
			stone.rod(a,Vector3(length-START,y,a.z),0.046,0.046,BRASS,6)
		_barrier(Vector3(length*0.5,0.385,side*(WALK-0.08)),Vector3(length-2.0*START+0.25,0.87,0.21))
	_barrier(Vector3(length*0.5,-0.26,0),Vector3(length-2.0*START+0.34,0.52,3.34))
	_lookout()
	stone.finish(self,"Arcade",material,true)


func above(p: Vector3) -> bool:
	var q := to_local(p)
	return Vector2(q.x,q.z).length() < RADIUS-0.10 or (q.x > 0.0 and q.x < WEST.distance_to(EAST) and absf(q.z) < WALK)


func _lookout() -> void:
	var up := Vector3.UP
	stone.rod(-up*9.1,-up*0.41,5.4,4.9,SHADE,32,true)
	stone.rod(-up*0.88,-up*0.62,5.0,5.16,ACCENT,32,true)
	stone.rod(-up*0.62,-up*0.55,5.16,5.16,BRASS,32,true)
	stone.rod(-up*0.55,Vector3.ZERO,5.13,RADIUS,STONE,32,true)
	var hit := CollisionShape3D.new()
	var plinth := CylinderShape3D.new()
	plinth.height = 6.0
	plinth.radius = RADIUS
	hit.position.y = -3.0
	hit.shape = plinth
	add_child(hit)
	for i in range(1,16):
		var v := Vector3.RIGHT.rotated(up, TAU*i/16.0)*5.05
		var b := Vector3.RIGHT.rotated(up, TAU*(i+1)/16.0)*5.05
		var base := Basis(up, TAU*i/16.0)
		stone.block(v-up*3.21,Vector3(0.53,7.9,0.45),STONE,base)
		stone.block(v+up*0.81,Vector3(0.57,0.13,0.49),SHELL,base)
		if i != 15:
			var tangent := v.direction_to(b)
			var guard := Basis(tangent,up,tangent.cross(up))
			_barrier((v+b)*0.5 + up*0.37,Vector3(v.distance_to(b)+0.17,0.85,0.20),guard)
			stone.rod(v+up*0.63,b+up*0.63,0.063,0.063,BRASS)
			stone.rod(v+up*0.28,b+up*0.28,0.043,0.043,ACCENT)


func _pier(x: float) -> void:
	var p := Vector3(x,-4.3,0)
	stone.block(p,Vector3(1.06,7.81,3.26),SHADE)
	stone.block(p-Vector3.UP*0.94,Vector3(1.8,1.5,3.83),STONE)
	stone.block(p-Vector3.UP*0.15,Vector3(1.93,0.15,3.96),SHELL)
	stone.block(p+Vector3.UP*1.19,Vector3(1.31,0.19,3.6),STONE)
	for side: float in [-1,1]:
		var pole := Vector3(x,0,1.61*side)
		stone.block(pole-Vector3.UP*2.09,Vector3(0.48,4.33,0.47),STONE)
		stone.block(pole+Vector3(0,-2.1,side*0.22),Vector3(0.22,4.22,0.055),ACCENT)
		stone.block(pole+Vector3.UP*0.37,Vector3(0.39,0.93,0.42),STONE)
		stone.block(pole+Vector3.UP*0.84,Vector3(0.47,0.095,0.49),BRASS)
		stone.block(pole+Vector3.UP*0.95,Vector3(0.43,0.13,0.45),SHELL)
		stone.rod(pole+Vector3.UP,pole+Vector3.UP*1.29,0.18,0.0,ACCENT,8)


func _portal(x: float) -> void:
	var p := Vector3(x,-3.42,0)
	var r := (span-1.05)*0.5
	var depth := Vector3.BACK*1.55
	const SEGMENTS := 23
	for k in SEGMENTS:
		var a := PI*k/SEGMENTS
		var b := PI*(k+1)/SEGMENTS
		var d := Vector3(cos(a),sin(a),0)
		var e := Vector3(cos(b),sin(b),0)
		var v := p+r*d
		var w := p+r*e
		stone.quad(v-depth,w-depth,w+depth,v+depth,SHADE)
		for side: float in [-1,1]:
			var l := depth*side
			var u := Vector3(v.x,-0.37,0)
			var q := Vector3(w.x,-0.37,0)
			var tint := STONE.lerp(SHADE, 0.38+0.11*sin(1.39*k))
			if side > 0:
				stone.quad(v+l,w+l,q+l,u+l,tint)
			else:
				stone.quad(w+l,v+l,u+l,q+l,tint)
			var thickness := 0.20 if k != 11 else 0.27
			var j := v+d*thickness
			var m := w+e*thickness
			var edge := l*1.058
			var band := SHELL if k%3 or k==11 else STONE
			if side > 0:
				stone.quad(v+edge,w+edge,m+edge,j+edge,band)
			else:
				stone.quad(w+edge,v+edge,j+edge,m+edge,band)
			stone.quad(v+l,v+edge,w+edge,w+l,STONE)


func _barrier(center: Vector3, size: Vector3, frame := Basis.IDENTITY) -> void:
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	hit.transform = Transform3D(frame,center)
	add_child(hit)
