extends RefCounted
## Source-side landscape interchange for the independent Windows renderer.
## No windows, user documents, procedural textures or user session state
## are exported. A compact color-only sky is the final fallback mesh.
const Geometry := preload("res://field/geometry.gd")
const Detail := preload("res://bake_detail.gd")
const LightRig := preload("res://field/light.gd")
const Field := preload("res://field/field.gd")
const SUN := LightRig.SUN

var stream: FileAccess
var count := 0
var vertices := 0
var camera: Camera3D
var occluders: Array[Vector3] = []
var boot: Vector2


func save(field: Field, path: String) -> Error:
	camera = field.camera
	if not path.ends_with(".mrd") or not path.is_absolute_path():
		return ERR_INVALID_PARAMETER
	stream = FileAccess.open(path, FileAccess.WRITE)
	if not stream:
		return FileAccess.get_open_error()
	stream.store_buffer("MRD1".to_ascii_buffer())
	var eye := camera.global_position
	var heading := -camera.global_basis.z
	for f in [eye.x, eye.y, eye.z, heading.x, heading.y, heading.z, camera.fov]:
		stream.store_float(f)
	stream.store_32(0)
	boot = Vector2(field.body.position.x, field.body.position.z)
	var sprays := preload("res://canopy/sprays.png").get_image()
	var sprigs := preload("res://canopy/sprigs.png").get_image()
	if sprays.is_compressed():
		sprays.decompress()
	if sprigs.is_compressed():
		sprigs.decompress()
	for child in field.sites.get_children():
		if "autumn" in child:
			occluders.append(Vector3(child.position.x,child.scale.x,child.position.z))
	for part: MeshInstance3D in field.find_children("*","MeshInstance3D",true,false):
		if not part.is_visible_in_tree() or not part.mesh or part.get_meta("private",false) or part.get_meta("animated_sky",false):
			continue
		if part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or part.name == &"Strait":
			continue
		var skin := part.mesh
		if part.skin:
			skin = part.bake_mesh_from_current_skeleton_pose()
		for s in skin.get_surface_count():
			var arrays := skin.surface_get_arrays(s)
			if arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			var effect := str(part.name)
			var tint := Color.WHITE
			if effect == "Pennant":
				tint = part.get_parent().get_parent().tint.srgb_to_linear()
				var fabric := PackedColorArray()
				fabric.resize(arrays[Mesh.ARRAY_VERTEX].size())
				fabric.fill(Color.WHITE)
				arrays[Mesh.ARRAY_COLOR] = fabric
				var cloth := Detail.new().refine(arrays,effect,5,null,PackedColorArray(),tint)
				_append(cloth.points,cloth.normals,cloth.colors,cloth.tris,part.global_transform,effect)
				continue
			if arrays[Mesh.ARRAY_COLOR] == null:
				continue
			if effect == "Foliage":
				var owner := part.get_parent()
				while owner and not "autumn" in owner:
					owner = owner.get_parent()
				var red: bool = owner!=null and owner.autumn
				var dist := eye.distance_to(part.global_position)
				if dist<17.0:
					var ramp := PackedColorArray()
					for step in 256:
						ramp.append(_leaf(step/255.0,red))
					var near := part.global_position.z < eye.z and dist < 15.6
					var crown := Detail.new().refine(arrays,effect,5 if near else 3,sprays,ramp,Color.WHITE)
					_append(crown.points,crown.normals,crown.colors,crown.tris,part.global_transform,effect)
					continue
				var leaves: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
				for k in leaves.size():
					leaves[k] = _leaf(leaves[k].r,red)
				arrays[Mesh.ARRAY_COLOR] = leaves
			_append(arrays[Mesh.ARRAY_VERTEX],arrays[Mesh.ARRAY_NORMAL],arrays[Mesh.ARRAY_COLOR],arrays[Mesh.ARRAY_INDEX],part.global_transform,effect,tint)
	for patch: MultiMeshInstance3D in field.find_children("*","MultiMeshInstance3D",true,false):
		if patch == field.grass or not patch.is_visible_in_tree() or patch.get_meta("animated_sky",false):
			continue
		var mm := patch.multimesh
		if not mm or not mm.mesh:
			continue
		var a := mm.mesh.surface_get_arrays(0)
		var sprig := Detail.new().refine(a,"Sprig",2,sprigs,PackedColorArray(),Color.WHITE)
		for i in mm.instance_count:
			var pose := patch.global_transform * mm.get_instance_transform(i)
			if camera.global_position.distance_to(pose.origin)>46.0:
				continue
			if camera.global_position.distance_to(pose.origin)<14.0:
				_append(sprig.points,sprig.normals,sprig.colors,sprig.tris,pose,"Sprig")
				continue
			_append(a[Mesh.ARRAY_VERTEX],a[Mesh.ARRAY_NORMAL],a[Mesh.ARRAY_COLOR],a[Mesh.ARRAY_INDEX],pose,"Sprig")
	for station in field.sites.stations:
		_chart(station)
	_lake()
	var blades := field.grass.export_patch(field.hill, camera.global_position)
	_append(blades.points,blades.normals,blades.colors,blades.tris,Transform3D.IDENTITY,"Sedge")
	_sky()
	var size := stream.get_position()
	stream.seek(32)
	stream.store_32(count)
	stream.flush()
	var err := stream.get_error()
	stream.close()
	print("Meridian export: %s, %d meshes, %d vertices, %d bytes" % [path,count,vertices,size])
	return err


func _append(points: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array, transform: Transform3D, effect: String, tint := Color.WHITE) -> void:
	if points.is_empty() or points.size() != colors.size():
		return
	if indices.is_empty():
		indices.resize(points.size())
		for i in points.size():
			indices[i] = i
	stream.store_32(points.size())
	stream.store_32(indices.size())
	var data := PackedByteArray()
	data.resize(points.size()*16)
	var normal_basis := transform.basis.inverse().transposed()
	var direct := effect in ["Chart","Sky","Strait"]
	var low := effect.begins_with("Sward") or effect in ["Sedge","Wildflowers","Riverstone"]
	for i in points.size():
		var p := transform * points[i]
		var rgb := colors[i] * tint
		if not direct:
			var n := (normal_basis * normals[i]).normalized()
			var d := SUN.dot(n)
			var lit := 0.43 * smoothstep(-0.07,0.20,d) + 0.56 * maxf(0.0, d)
			if low:
				lit *= _shadow(p)
			if effect == "Foliage":
				lit = 0.26 + smoothstep(-0.51,0.84,d)*0.69
			if effect == "Pennant":
				lit = 0.63 + absf(d)*0.33
			if effect == "Sprig" or effect == "Wildflowers":
				lit += 0.16
			var light := Color(0.20,0.28,0.44) + Color(1.10,0.94,0.71)*lit
			rgb *= light
			var depth := camera.global_position.distance_to(p)
			rgb = rgb.lerp(Color(0.38,0.56,0.75), clampf(1.0 - exp(-0.0026*depth),0.0,0.75))
		var color := rgb.linear_to_srgb().clamp()
		var off := i*16
		data.encode_float(off, p.x)
		data.encode_float(off+4, p.y)
		data.encode_float(off+8, p.z)
		data[off+12] = color.r8
		data[off+13] = color.g8
		data[off+14] = color.b8
		data[off+15] = 255
	stream.store_buffer(data)
	stream.store_buffer(indices.to_byte_array())
	count += 1
	vertices += points.size()


func _sky() -> void:
	var g := Geometry.new()
	var painting := LightRig.CLOUDS.get_image()
	if painting.is_compressed():
		painting.decompress()
	const COLUMNS := 1096
	const ROWS := 177
	for j in ROWS+1:
		var a := lerpf(-0.14,0.69,float(j)/ROWS)
		if j == ROWS:
			a = PI*0.5
		var v := clampf(0.838 - a*1.76,0.003,0.997)
		for k in COLUMNS+1:
			var t := TAU*float(k)/COLUMNS-PI
			var u := 1.0-absf(fposmod(t/PI+0.361,2.0)-1.0)
			var p := Vector3(sin(t)*cos(a),sin(a),-cos(t)*cos(a))
			var paint := painting.get_pixel(int(u*(painting.get_width()-1)),int(v*(painting.get_height()-1)))
			paint = paint.lerp(Color("195cae"),smoothstep(0.37,0.78,a))
			paint = Color("739fc4").lerp(paint,smoothstep(-0.13,-0.03,a))
			paint = paint.lerp(Color("c0dbe7"),0.18*(1.0-smoothstep(-0.04,0.25,a)))
			var i := g.put(camera.global_position + p * 1200.0,-p,paint)
			if k and j:
				g.join_quad(i-COLUMNS-2,i-COLUMNS-1,i,i-1)
	_append(g.points, g.normals,g.colors,g.tris,Transform3D.IDENTITY,"Sky")


func _leaf(key: float, red: bool) -> Color:
	var shade := Color("612934") if red else Color("164136")
	var mid := Color("b54423") if red else Color("3b843b")
	var bright := Color("f58919") if red else Color("abcf3c")
	var top := Color("ffda69") if red else Color("e9ed78")
	var base := shade.lerp(mid,smoothstep(0.03,0.49,key))
	return base.lerp(bright,smoothstep(0.44,0.88,key)).lerp(top,smoothstep(0.89,1.13,key)).srgb_to_linear()


func _shadow(p: Vector3) -> float:
	var uv := Vector2(p.x,p.z)
	var ray := Vector2(0.891,-0.452)
	var across := ray.orthogonal()
	var person := uv-boot
	var sk := Vector2((person.dot(ray)-0.80)*0.83,person.dot(across)*3.0)
	var factor := smoothstep(0.31,1.0,sk.length_squared())
	for occluder in occluders:
		var v := uv-Vector2(occluder.x,occluder.z)
		var scale := occluder.y
		if v.length_squared()>90.0*scale*scale:
			continue
		v -= ray*scale*4.1
		var r := v.length_squared() / (scale*scale)
		factor *= 0.19+0.81*smoothstep(4.3,10.4,r+sin(p.x*8.1+p.z*11.5)*1.1)
	for desk: Vector2 in [Vector2(5.62,5.40), Vector2(17.35,-25.2)]:
		var d := uv-desk-ray*0.71
		factor *= 0.14+0.86*smoothstep(0.72,1.37,d.length_squared())
	return factor


func _chart(station: Node3D) -> void:
	# Always the supplied illustration, never a readback from a client.
	var picture := preload("res://atelier/firn.svg").get_image()
	var patch := Geometry.new()
	for j in 55:
		var y := float(j)/54.0
		for k in 87:
			var x := float(k)/86.0
			var local := Vector3((x-0.5)*1.4,(0.5-y)*0.875,0)
			var color := picture.get_pixel(roundi(x*(picture.get_width()-1)),roundi(y*(picture.get_height()-1)))
			var i := patch.put(local,Vector3.BACK,color)
			if j and k:
				patch.join_quad(i-88,i-87,i,i-1)
	_append(patch.points,patch.normals,patch.colors,patch.tris,station.display.global_transform,"Chart")


func _lake() -> void:
	var g := Geometry.new()
	var wind := FastNoiseLite.new()
	wind.frequency = 0.034
	wind.seed = 653
	const ROW := 262
	for j in ROW:
		var z := float(j)*0.51-86.0
		if j==0: z = -320.0
		if j==ROW-1: z = 320.0
		for k in ROW:
			var x := float(k)*0.50-84.0
			if k==0: x = -320.0
			if k==ROW-1: x = 320.0
			var n := wind.get_noise_2d(x*4.31,z*9.71)
			var hue := Color("227fa1").lerp(Color("37b7ba"),0.49+n*0.42)
			var point := Vector3(x,-7.0,z)
			var ray := camera.global_position.direction_to(point)
			var cross_track := Vector3(-0.196116,0,0.980581)
			var delta := point-Vector3(-40,-7,-42)
			var slope := ray.dot(cross_track)
			if slope < -0.01:
				var t := (1.54-delta.dot(cross_track))/slope
				var foot := delta+ray*t
				var along := foot.dot(Vector3(0.980581,0,0.196116))+0.28*n
				var h := -foot.y + n*0.23
				var gap := Vector2(fposmod(along-4.75,6.915)-3.4575,maxf(0.0,h-2.33))
				if t>0 and along>0 and along<46.23 and h<6.4 and gap.length()>2.91:
					hue = hue.lerp(Color("3c818f"),0.82)
			hue = hue.lerp(Color("acd7df"),smoothstep(26.0,167.0,Vector2(x,z).length())*0.68)
			var wave := wind.get_noise_2d(x*12.0,z*120.0)
			hue = hue.lerp(Color("dbffff"),smoothstep(0.48,0.78,wave))
			var i := g.put(Vector3(x,-7.0,z),Vector3.UP,hue)
			if j and k:
				g.join_quad(i-ROW-1,i-ROW,i,i-1)
	_append(g.points,g.normals,g.colors,g.tris,Transform3D.IDENTITY,"Strait")
