extends MultiMeshInstance3D
## Roots are stationary in landscape space. The GPU moves a deterministic
## set of patches in a ring as the player walks, with no per-frame CPU work.
const Terrain := preload("res://field/terrain.gd")
const Geometry := preload("res://field/geometry.gd")
var paint := ShaderMaterial.new()
var tuft := Geometry.new()
var contour: Image
var meadow: Image


func build(hill: Terrain) -> void:
	name = "Meadow"
	var row := Terrain.CELLS + 1
	contour = Image.create_empty(row,row,false,Image.FORMAT_RGF)
	meadow = Image.create_empty(row,row,false,Image.FORMAT_RGBA8)
	for j in row:
		var z := (j-Terrain.CELLS * 0.5) * Terrain.PITCH + Terrain.CENTER.z
		for i in row:
			var x := (i-Terrain.CELLS * 0.5) * Terrain.PITCH + Terrain.CENTER.x
			var y := hill.heights[i+j*row]
			var tint := hill.colors[i+j*row]
			tint.a = hill.path(x,z) * smoothstep(Terrain.LAKE + 0.32,Terrain.LAKE+1.1,y)
			tint.a *= smoothstep(7.0,7.9,Vector2(x,z).distance_to(Terrain.TOWER))
			var high := clampf(1.0 + hill.field.get_noise_2d(x, z*2.1)*0.73,0.48,1.5)
			contour.set_pixel(i,j,Color(y,high,0))
			meadow.set_pixel(i,j,tint)
	paint.shader = preload("res://field/sedge.gdshader")
	paint.set_shader_parameter("contour",ImageTexture.create_from_image(contour))
	paint.set_shader_parameter("pigment",ImageTexture.create_from_image(meadow))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	material_override = paint
	var r := RandomNumberGenerator.new()
	r.seed = 502007
	for cluster in 285:
		var pos := Vector3(r.randf_range(-2.0,2.0),0,r.randf_range(-2.0,2.0))
		var tint := Color(r.randf(), r.randf(), 0.0, r.randf())
		for blade in 4:
			var p := pos + Vector3(r.randf_range(-0.16,0.16),0,r.randf_range(-0.16,0.16))
			var lean := Vector2.from_angle(r.randf()*TAU)
			var w := lean.orthogonal() * r.randf_range(0.017,0.042)
			var height := r.randf_range(0.17,0.43)
			var tip := lean * r.randf_range(0.036,0.165) + Vector2(0.073,0.0)
			tuft.tris.append(tuft.put(p,Vector3.UP,tint,-w))
			tuft.tris.append(tuft.put(p,Vector3.UP,tint,w))
			tuft.tris.append(tuft.put(p+Vector3.UP*height,Vector3.UP,tint,tip))
	var as_mesh := tuft.finish(self,"Patch",paint)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = as_mesh.mesh
	as_mesh.free()
	custom_aabb = AABB(Vector3(-92,-25,-102),Vector3(184,66,184))
	detail(false)


func detail(low: bool) -> void:
	var radius := 3 if low else 5
	var transforms := PackedVector3Array()
	for x in range(-radius,radius+1):
		for z in range(-radius,radius+1):
			if Vector2(x,z).length() > radius+0.24:
				continue
			transforms.append(Vector3(x*4.0,0,z*4.0))
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i,Transform3D(Basis.IDENTITY,transforms[i]))
	paint.set_shader_parameter("depth",float(radius)*4.0-1.8)
	paint.set_shader_parameter("density",0.81 if low else 1.0)


## Static copy for the independent renderer. Use the same roots, widths
## and tint as the moving patch shader, evaluated once around the camera.
func export_patch(hill: Terrain, center: Vector3) -> Geometry:
	var baked := Geometry.new()
	var snap := center.snapped(Vector3(4.0,1.0,4.0))
	snap.y = 0.0
	for t in multimesh.instance_count:
		var p := snap + multimesh.get_instance_transform(t).origin
		for i in range(0,tuft.points.size(),3):
			var q := p+tuft.points[i]
			if (q-snap).length_squared() > 280 or q.z>center.z+1.0:
				continue
			var cover := hill.path(q.x,q.z)
			if cover < 0.48:
				continue
			var base := hill.point(q.x,q.z,-0.028)
			var col := hill.pigment(q.x,q.z)
			var high := col.lerp(Color("f1d371"),tuft.colors[i].r*0.75)
			for k in 3:
				var d := tuft.tex[i+k]
				var spot := base+Vector3(d.x,tuft.points[i+k].y,d.y)
				baked.tris.append(baked.put(spot,Vector3.UP,col.darkened(0.20) if k<2 else high))
	return baked
