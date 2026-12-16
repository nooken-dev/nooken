extends MultiMeshInstance3D
## Peg lights, moths and the armillary's amber core share one additive draw.
## All movement stays on the GPU. This mesh only exists at blue hour.
const Bridge := preload("res://field/viaduct.gd")
var points := PackedVector3Array()
var keys := PackedColorArray()
var rng := RandomNumberGenerator.new()


func _glow(p: Vector3, diameter: float, anchored := true) -> void:
	points.append(p)
	keys.append(Color(diameter,1.0 if anchored else 0.0,rng.randf()*TAU,0.0))


func arrange(field: Node3D) -> void:
	name = "Lamplight"
	set_meta("animated_sky",true)
	rng.seed = 71022
	var bridge: Bridge = field.bridge
	for i in bridge.COUNT+1:
		for side: float in [-1,1]:
			var x: float = bridge.START+i*bridge.span
			_glow(bridge.to_global(Vector3(x,1.36,1.61*side)),2.23)
	for station: Node3D in field.sites.stations:
		_glow(station.to_global(Vector3(-0.984,4.185,-0.414)),1.42)
	var tower: Vector2 = field.hill.TOWER
	_glow(field.hill.point(tower.x,tower.y,12.85),17.5)
	for group: Vector2 in [Vector2(-4,8),Vector2(4,10),Vector2(10,1),Vector2(18,-21),Vector2(-9,-2),Vector2(5,-28)]:
		for k in 23:
			var p := group+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(0.2,5.7)
			_glow(field.hill.point(p.x,p.y,rng.randf_range(0.52,1.73)),rng.randf_range(0.17,0.31),false)
	var material := ShaderMaterial.new()
	material.shader = preload("res://field/lamplight.gdshader")
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lamps := MultiMesh.new()
	lamps.transform_format = MultiMesh.TRANSFORM_3D
	lamps.use_custom_data = true
	lamps.mesh = QuadMesh.new()
	lamps.instance_count = points.size()
	for i in points.size():
		lamps.set_instance_transform(i,Transform3D(Basis.IDENTITY,points[i]))
		lamps.set_instance_custom_data(i,keys[i])
	multimesh = lamps
	extra_cull_margin = 9.0
