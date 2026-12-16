extends Node3D
## A drafting station with local +Z facing the user. The glass quad is a
## separate unshaded surface so live app textures never need a CPU copy.

const CABINET := preload("res://atelier/workbench.glb")
const FINISH := preload("res://atelier/enamel.gdshader")
const SILK := preload("res://atelier/pennant.gdshader")
const CHART := preload("res://atelier/firn.svg")
const SIZE := Vector2(1.4, 0.875)
const CENTER := Vector3(0.0, 1.505, -0.14)

var display := MeshInstance3D.new()
var _glass := StandardMaterial3D.new()
var _cloth := ShaderMaterial.new()
var tint := Color("208a7c"):
	set(value):
		tint = value
		_cloth.set_shader_parameter("tint", value)


func _init() -> void:
	_glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var quad := QuadMesh.new()
	quad.size = SIZE
	quad.material = _glass
	display.name = "Glass"
	display.position = CENTER
	display.mesh = quad
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)
	set_screen(null)
	_cloth.shader = SILK
	_cloth.set_shader_parameter("tint", tint)


func _ready() -> void:
	var furniture := CABINET.instantiate()
	add_child(furniture)
	var finish := ShaderMaterial.new()
	finish.shader = FINISH
	var cabinet := furniture.get_node("Cabinet") as MeshInstance3D
	cabinet.material_override = finish
	var flag := furniture.get_node("Pennant") as MeshInstance3D
	_cloth.set_shader_parameter("phase", global_position.dot(Vector3(0.6, 0.0, 0.35)))
	flag.material_override = _cloth
	flag.extra_cull_margin = 0.42
	flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	var body := StaticBody3D.new()
	body.name = "Furniture"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_box(body, Vector3(2.06, 1.19, 0.978), Vector3(0.0, 0.287, 0.0))
	_box(body, Vector3(1.56, 1.04, 0.18), CENTER - Vector3.BACK * 0.096)
	_box(body, Vector3(0.089, 3.28, 0.089), Vector3(-0.984, 2.51, -0.414))


## A live texture can continue updating in place. Null brings back the chart.
func set_screen(texture: Texture2D) -> void:
	_glass.albedo_texture = texture if texture != null else CHART
	_glass.disable_fog = texture != null


func _box(body: StaticBody3D, size: Vector3, offset: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = offset
	body.add_child(collider)
