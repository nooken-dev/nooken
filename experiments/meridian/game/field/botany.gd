extends RefCounted

const Geometry := preload("res://field/geometry.gd")
const Terrain := preload("res://field/terrain.gd")
const Cypress := preload("res://canopy/cypress.gd")
const Bracken := preload("res://canopy/bracken.gd")
const HUES := [Color("ed482b"),Color("ff8335"),Color("fff6d7"),Color("fff4bd"),Color("9d7af2"),Color("f4cf50")]

var flowers := Geometry.new()
var rng := RandomNumberGenerator.new()
var wall: Terrain
var shrubs: Array[Transform3D] = []
var pines: Array[Transform3D] = []
var batches: Array[MultiMeshInstance3D] = []
var hull: MeshInstance3D


func build(parent: Node3D, ground: Terrain) -> void:
	wall = ground
	rng.seed = 91872
	for center: Vector3 in [
		Vector3(18.7,1.47,-1),Vector3(19,1.13,-8),Vector3(15,1.3,-15),Vector3(13,0.89,-18),
		Vector3(24,1.34,-21),Vector3(20,1.56,-31),Vector3(28,1.18,-23),Vector3(31,1.46,9),
		Vector3(-7.2,0.97,-5.8),Vector3(-5.71,0.53,-5.5),Vector3(-7.2,1.61,17)
	]:
		for i in (2 if center.x<0 else 3):
			var q := wall.point(center.x+rng.randf_range(-1.25,1.25),center.z+rng.randf_range(-1.38,1.38),-0.10)
			if q.y<ground.LAKE+0.06 or wall.path(q.x,q.z)<0.9:
				continue
			var s := rng.randf_range(0.63,1.12)*center.y
			pines.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*s),q))
	for c: Vector2 in [Vector2(-2.7,10.2),Vector2(3.65,9.96),Vector2(-5.17,5.44),Vector2(8.2,5.65),
			Vector2(6.5,1.31),Vector2(-1.83,4.3),Vector2(1.7,-0.5),Vector2(12,-8.4),Vector2(-5.5,13.0),Vector2(-6.2,8.89),
			Vector2(12.6,-14.8),Vector2(3.4,-18.66),Vector2(0.8,-9.52),Vector2(10.3,-22.93),Vector2(21.3,-25.7)]:
		for i in 3:
			var p := wall.point(c.x+rng.randf_range(-0.6,0.6),c.y+rng.randf_range(-0.63,0.53),-0.05)
			if wall.path(p.x,p.z)>0.62 and p.y > wall.LAKE:
				var s := rng.randf_range(0.91,1.67)
				shrubs.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*s),p))
	# Small clusters, with room for quiet sections between brush strokes.
	for i in 246:
		var z := rng.randf_range(-32,25)
		var x := wall.lane(z) + rng.randf_range(-9.0,9.0)
		if i < 48:
			z = rng.randf_range(0.1,13.0)
			x = wall.lane(z)+rng.randf_range(1.4,4.3)*(-1 if i%2 else 1)
		var hue := rng.randi_range(0,5)
		_patch(x,z,hue,rng.randi_range(4,12))
	for p: Vector3 in [Vector3(-1.29,0,9.4),Vector3(2.16,0,10.46),Vector3(-4.25,0,6.9),Vector3(0.7,0,6.13),
			Vector3(3.58,0,6.71),Vector3(3.14,0,8.63),Vector3(-2.1,0,8.82),Vector3(-3.55,0,4.66)]:
		_patch(p.x,p.z,0,12)
		_patch(p.x+0.33,p.z,2,11)
		_patch(p.x-0.53,p.z-0.38,4,3)
	var grove := StaticBody3D.new()
	grove.name = "Grove"
	parent.add_child(grove)
	for pose in pines:
		var hit := CollisionShape3D.new()
		var trunk := CylinderShape3D.new()
		trunk.height = 3.1*pose.basis.x.length()
		trunk.radius = 0.15*pose.basis.x.length()
		hit.position = pose.origin+Vector3.UP*trunk.height*0.45
		hit.shape = trunk
		grove.add_child(hit)
	batches.append(Cypress.plant(grove,pines))
	batches.append(Bracken.plant(grove,shrubs))
	var material := ShaderMaterial.new()
	material.shader = preload("res://field/poppy.gdshader")
	flowers.finish(parent,"Wildflowers",material)
	flowers = null # The uploaded mesh owns the vertex data now.


## Keep all the original plant geometry in sight. Economy casts just the
## volume of a cypress or a fern into the sun atlas instead of animating and
## alpha-testing each leaf twice. Build the combined hull on first use.
func detail(low: bool) -> void:
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for group in batches:
		group.cast_shadow = mode
	if low and not hull:
		var shape := Geometry.new()
		for t in pines:
			var k := t.basis.x.length()
			var tip := t*Vector3(-0.234,3.30,0.0)
			shape.rod(t.origin,t*Vector3(0,1.1,0),k*0.071,k*0.046,Color.WHITE,5)
			shape.rod(t*Vector3(-0.045,0.57,0),tip,k*0.54,k*0.046,Color.WHITE,8,true)
			shape.rod(t*Vector3(-0.12,1.71,0),tip,k*0.4,k*0.046,Color.WHITE,7)
		for t in shrubs:
			for i in 8:
				var axis := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/8.0)
				var side := axis.cross(Vector3.UP)*0.067
				var end := t*(axis*0.44+Vector3.UP*0.21)
				var mid := axis*0.23+Vector3.UP*0.32
				shape.quad(t.origin,t*(mid+side),end,t*(mid-side),Color.WHITE)
		var solid := StandardMaterial3D.new()
		solid.cull_mode = BaseMaterial3D.CULL_DISABLED
		hull = shape.finish(batches[0].get_parent(),"GroveShadow",solid,true)
		hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	if hull:
		hull.visible = low


func _patch(x: float, z: float, hue: int, number: int) -> void:
	for _flower in number:
		var a := rng.randf()*TAU
		var r := rng.randf_range(0.17,1.00)
		var q := wall.point(x+r*cos(a),z+r*0.72*sin(a))
		if q.y < Terrain.LAKE+0.72 or wall.path(q.x,q.z)<0.55:
			continue
		var h := rng.randf_range(0.265,0.51) + (0.12 if hue==4 else 0.0)
		var size := rng.randf_range(0.026,0.061) * (1.25 if hue==0 else 0.82)
		var flower := q+Vector3(0.088+0.078*cos(a),h,0.091*sin(a))
		var tint: Color = HUES[hue].lerp(Color("ffd281"),rng.randf_range(0.0,0.19))
		var start := flowers.points.size()
		var stem := Vector3(0.009,0.0,0.00)
		flowers.tri(q-stem,q+stem,flower,Color("49703a"))
		var up := Vector3(cos(a)*0.39,0.54+rng.randf()*0.73,0.16+sin(a)*0.45).normalized()
		if hue==4:
			for b in 6:
				var spot := flower-Vector3.UP*float(b)*0.028
				var wing := Vector3(0.011+b*0.0046,0,sin(b*3.0)*0.016)
				var petal := Color("8066bd").lerp(Color("b7a1f6"), 1.0-b*0.16)
				var ear := Vector3(0.019*cos(2.5*b),0.025,0)
				flowers.tri(spot+ear-wing,spot-Vector3.UP*0.024,spot+ear+wing,petal,up)
				flowers.tri(spot+ear-wing,spot+ear*1.55,spot+ear+wing,petal.lightened(0.12),up)
		else:
			var along := up.cross(Vector3.RIGHT).normalized()
			var right := up.cross(along)
			var sides := 5 if hue<2 else 7
			var close := q.distance_squared_to(Vector3(0,0,9))<156
			for k in sides:
				var theta := TAU*k/sides+a
				var edge := cos(theta)*right+sin(theta)*along
				var width := edge.cross(up)*size*(0.52 if hue<2 else 0.268)
				var peak := flower + edge*size*0.89 + up*size*(0.51+0.20*sin(a*3.7+k))
				var color := tint.lightened(0.105*absf(cos(theta)))
				var n := (up-edge*0.25).normalized()
				if close:
					var i := flowers.put(flower,n,tint.darkened(0.29))
					flowers.put(peak-width*0.74,n,color)
					flowers.put(peak+edge*size*0.15-width*0.36,n,color.lightened(0.11))
					flowers.put(peak+edge*size*0.15+width*0.36,n,color.lightened(0.13))
					flowers.put(peak+width*0.74,n,color)
					flowers.put(flower+(peak-flower)*0.42+width*0.73,n,tint)
					flowers.put(flower+(peak-flower)*0.42-width*0.73,n,tint)
					flowers.join_quad(i+6,i+1,i+4,i+5)
					flowers.join_quad(i+1,i+2,i+3,i+4)
					flowers.tris.append_array(PackedInt32Array([i,i+5,i+6]))
				else:
					flowers.tri(flower,peak+width,peak-width,color,n)
			var core := flower+up*0.15*size
			var b := right*0.27*size
			var gold := Color("6c3526") if hue==0 else Color("f6aa27")
			flowers.tri(core-b,core+along*size*0.32,core+b,gold,up)
			flowers.tri(core-b,core-along*size*0.32,core+b,gold,up)
		for k in range(start,flowers.points.size()):
			flowers.tex[k] = Vector2(0.0,clampf((flowers.points[k].y-q.y)/h,0.0,1.0))
