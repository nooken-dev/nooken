extends Node3D

## Choose a silhouette and a palette before adding the tree to the scene.
@export_enum("Upright", "Windward") var variant: int = 0
@export var autumn := false

const UPRIGHT := preload("res://canopy/upright.glb")
const WINDWARD := preload("res://canopy/windward.glb")
static var _wood: ShaderMaterial
static var _spring: ShaderMaterial
static var _fall: ShaderMaterial


func _ready() -> void:
	if _wood == null:
		_wood = ShaderMaterial.new()
		_wood.shader = preload("res://canopy/wood.gdshader")
		_wood.set_shader_parameter("grain", preload("res://canopy/grain.png"))
		_spring = ShaderMaterial.new()
		_spring.shader = preload("res://canopy/leaf.gdshader")
		_spring.set_shader_parameter("sprays", preload("res://canopy/sprays.png"))
		_fall = _spring.duplicate()
		_fall.set_shader_parameter("shade", Color("713437"))
		_fall.set_shader_parameter("body", Color("bc4724"))
		_fall.set_shader_parameter("sun", Color("fa8919"))
		_fall.set_shader_parameter("edge", Color("ffda69"))
	var tree := (WINDWARD if variant == 1 else UPRIGHT).instantiate()
	for part: MeshInstance3D in tree.find_children("*", "MeshInstance3D", true, false):
		match part.name:
			&"Wood":
				part.material_override = _wood
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			&"Foliage":
				part.material_override = _fall if autumn else _spring
				part.extra_cull_margin = 0.16
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			&"Silhouette":
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(tree)
