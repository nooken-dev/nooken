extends Node3D
## Write depth where the native-resolution canvas will draw opaque windows.
## All edges are inset to leave room for reconstruction and FXAA.

var tiles: Array[MeshInstance3D] = []
var quad := QuadMesh.new()
var shader := Shader.new()


func _init() -> void:
	quad.size = Vector2(2,2)
	shader.code = """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled;
uniform vec4 extent;
uniform vec3 fill = vec3(0.005,0.012,0.018);
void vertex() {
	POSITION = vec4(extent.xy + VERTEX.xy * extent.zw, 1.0, 1.0);
}
void fragment() {
	ALBEDO = fill;
}
"""


func _tile() -> MeshInstance3D:
	var tile := MeshInstance3D.new()
	var surface := ShaderMaterial.new()
	surface.shader = shader
	surface.render_priority = Material.RENDER_PRIORITY_MIN
	tile.mesh = quad
	tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.position.z = -0.1
	tile.material_override = surface
	tiles.append(tile)
	add_child(tile)
	return tile


func sync(rects: Dictionary, size: Vector2, scale_3d: float) -> void:
	var count := 0
	for id in rects:
		var bounds: Rect2 = rects[id]
		var inner := bounds.grow(-ceilf(6.0/scale_3d))
		if inner.size.x < 96 or inner.size.y < 96:
			continue
		var tile := tiles[count] if count<tiles.size() else _tile()
		var middle := inner.get_center()/size * 2.0 - Vector2.ONE
		var radii := inner.size/size
		# POSITION bypasses Godot's projection. Vulkan clip Y increases down.
		tile.material_override.set_shader_parameter("extent", Vector4(middle.x,middle.y,radii.x,radii.y))
		tile.show()
		count += 1
	for i in range(count,tiles.size()):
		tiles[i].hide()
