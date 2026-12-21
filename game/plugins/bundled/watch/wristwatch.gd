extends MeshInstance3D
## One rigid accessory per player, attached to the elbow-relative wrist.
## All finishes share a single draw. Only the strap and gauge values vary.
const STRAPS := ["Lagoon", "Mandarin", "Blueberry", "Graphite"]
const COLORS := [Color("17b49f"), Color("ff7957"), Color("9580e7"), Color("435974")]
const FINISH = preload("res://plugins/bundled/watch/wristwatch.gdshader")
enum { BAND, PIPING, METAL, GOLD, SEAL, GLASS }
static var _shared: ArrayMesh


func _init() -> void:
	name = &"PuffinWatch"
	position = Vector3(0., -.091, -.005)
	hide()
	if not _shared:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Rounded edges sewn around the band. The skin extends under both lips.
		_shell(tool, Transform3D(Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP),Vector3.ZERO),
			Vector2(.072,.075), 2., 40, [
				[.71,.022], [.93,.022,PIPING], [.99,.020,PIPING], [1.,.017,BAND],
				[1.,-.017,BAND], [.99,-.020,PIPING], [.93,-.022,PIPING],
				[.71,-.022,PIPING], [.71,.022,SEAL]])
		var face := Transform3D(Basis(Vector3.BACK,Vector3.UP,Vector3.LEFT),Vector3.ZERO)
		_shell(tool, face, Vector2(.041,.039), 3.45, 48, [
			[0.,.091], [.46,.0907,GLASS], [.77,.090,GLASS], [.825,.089,GLASS],
			[.854,.087,GLASS], [.88,.086,SEAL], [.917,.0865,GOLD], [.96,.085,METAL],
			[.995,.081,METAL], [1.,.077,METAL], [1.,.065,METAL], [.96,.061,METAL],
			[.87,.058,SEAL], [.67,.057,SEAL], [0.,.057,SEAL]])
		var crown := Transform3D(Basis.IDENTITY, Vector3(-.074,.009,.038))
		_shell(tool, crown, Vector2(.0085,.009), 2., 22, [
			[0.,.011], [.63,.011,SEAL], [.88,.011,GOLD], [1.,.009,GOLD],
			[1.,.003,GOLD], [.83,.0,SEAL], [.69,-.003,SEAL]])
		var material := ShaderMaterial.new()
		material.shader = FINISH
		tool.set_material(material)
		tool.generate_normals()
		tool.index()
		_shared = tool.commit()
	mesh = _shared


func strap(index: int) -> void:
	set_instance_shader_parameter(&"strap", COLORS[clampi(index,0,COLORS.size()-1)])


func levels(values: Vector3) -> void:
	set_instance_shader_parameter(&"meters", values)


# Sweep a rounded cross-section. Profile entries are radius, depth, material.
static func _shell(tool: SurfaceTool, frame: Transform3D, size: Vector2,
		power: float, count: int, profile: Array) -> void:
	var ring := PackedVector2Array()
	for i in count:
		var axis := Vector2.from_angle(-TAU*i/count)
		ring.append(axis / pow(pow(absf(axis.x),power) + pow(absf(axis.y),power),1./power))
	for k in range(1,profile.size()):
		var before: Array = profile[k-1]
		var after: Array = profile[k]
		tool.set_uv2(Vector2(after[2],0.))
		for i in count:
			var j := (i+1)%count
			var a := ring[i]*float(before[0])
			var b := ring[i]*float(after[0])
			var c := ring[j]*float(after[0])
			var d := ring[j]*float(before[0])
			if b != c:
				for p: Vector3 in [Vector3(a.x,a.y,before[1]),Vector3(b.x,b.y,after[1]),Vector3(c.x,c.y,after[1])]:
					tool.set_uv(Vector2(p.x,p.y))
					tool.add_vertex(frame * Vector3(p.x*size.x,p.y*size.y,p.z))
			if a != d:
				for p: Vector3 in [Vector3(a.x,a.y,before[1]),Vector3(c.x,c.y,after[1]),Vector3(d.x,d.y,before[1])]:
					tool.set_uv(Vector2(p.x,p.y))
					tool.add_vertex(frame * Vector3(p.x*size.x,p.y*size.y,p.z))
