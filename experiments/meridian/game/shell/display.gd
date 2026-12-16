extends Node3D
## The exact same native texture can be placed on a movable scene surface.
## The warm strip is the grab handle. No second viewport or panel capture.
var app := -1
var pixels := Vector2i(1280,800)
var title := ""
var extent := Vector2(2.45,1.53125)
var glass := StandardMaterial3D.new()
var rim := StandardMaterial3D.new()
var copper := StandardMaterial3D.new()
var grip := MeshInstance3D.new()
var ports: Array[MeshInstance3D] = []
var face := MeshInstance3D.new()
var backing := MeshInstance3D.new()
var depth := 3.5
var handle := 0.067


func _ready() -> void:
	face.mesh = QuadMesh.new()
	face.material_override = glass
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.position.z = 0.008
	add_child(face)
	backing.mesh = BoxMesh.new()
	backing.material_override = rim
	backing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(backing)
	grip.mesh = BoxMesh.new()
	grip.material_override = copper
	grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grip)
	for i in 3:
		var stud := MeshInstance3D.new()
		stud.mesh = SphereMesh.new()
		stud.mesh.radial_segments = 10
		stud.mesh.rings = 4
		stud.mesh.radius = 0.008
		stud.mesh.height = 0.016
		stud.material_override = copper
		stud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ports.append(stud)
		add_child(stud)
	for mat: StandardMaterial3D in [glass,rim,copper]:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.disable_fog = true
	rim.albedo_color = Color("172731")
	copper.albedo_color = Color("ffcd84")
	glass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_resize()


func _resize() -> void:
	face.mesh.size = extent
	backing.mesh.size = Vector3(extent.x+0.021,extent.y+handle+0.01,0.046)
	backing.position = Vector3(0,handle*0.5,-0.023)
	grip.mesh.size = Vector3(0.28,0.011,0.004)
	grip.position = Vector3(0,extent.y*0.5+handle*0.53,0.004)
	for k in ports.size():
		ports[k].position = Vector3(-extent.x*0.5+0.038+0.032*k,grip.position.y,0.002)


func stage(camera: Camera3D, idx: int) -> void:
	var sign_x := 1.0 if idx%2==0 else -1.0
	depth = 2.95 + idx * 0.29
	var offset := clampf(camera.get_viewport().get_visible_rect().size.aspect()*1.41-1.36,0.0,1.37)
	global_transform = camera.global_transform.translated_local(Vector3(sign_x*offset,0.23-0.18*(idx%3),-depth))
	fit(camera)


func fit(camera: Camera3D) -> void:
	# Request pixels at the projected size, with a lower bound for browser
	# layouts. Never resize the client every frame while walking or orbiting.
	var distance := maxf(0.45,-camera.to_local(global_position).z)
	var unit := camera.get_viewport().get_visible_rect().size.y / (2.0*tan(deg_to_rad(camera.fov*0.5))*distance)
	var multiple := clampi(roundi(2.53*unit*scale.x/16.0),46,152)
	pixels = Vector2i(16,10)*multiple


func content(texture: Texture2D, caption: String) -> void:
	title = caption
	glass.albedo_texture = texture
	if texture and texture.get_height()>0:
		extent.x = minf(2.53,texture.get_size().aspect()*1.72)
		extent.y = extent.x/texture.get_size().aspect()
		_resize()


func ray(camera: Camera3D, at: Vector2, unbounded := false) -> Dictionary:
	if not visible:
		return {}
	var start := camera.project_ray_origin(at)
	var dir := camera.project_ray_normal(at)
	var normal := global_basis.z
	if dir.dot(normal)>-0.065:
		return {}
	var surface := Plane(normal,global_position+normal*0.008)
	var cross_point: Variant = surface.intersects_ray(start,dir)
	if cross_point==null:
		return {}
	var local := to_local(cross_point)
	var uv := Vector2(local.x,-local.y)/extent + Vector2.ONE*0.5
	if not unbounded:
		if uv.x<0 or uv.x>1 or uv.y < -handle/extent.y or uv.y>1:
			return {}
		var cast := PhysicsRayQueryParameters3D.create(start,cross_point+normal*0.014,1)
		if not get_world_3d().direct_space_state.intersect_ray(cast).is_empty():
			return {}
	return {"id":app,"uv":uv,"point":cross_point,"dist":start.distance_to(cross_point),"handle":uv.y<0}


func drag(camera: Camera3D, cursor: Vector2, offset: Vector3) -> void:
	var dir := camera.project_ray_normal(cursor)
	global_position = camera.global_position + dir*depth/maxf(0.10,dir.dot(-camera.global_basis.z)) + offset
