@tool
extends EditorScenePostImport

# Transparent glass needs the deep wall first and the lip last. Restore
# that order after the scene importer optimizes the triangle cache.
func _post_import(scene: Node) -> Object:
    var throat: MeshInstance3D = scene.get_node("Throat")
    var arrays := throat.mesh.surface_get_arrays(0)
    var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
    var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var rings: Dictionary[float, PackedInt32Array] = {}
    for i in range(0,faces.size(),3):
        var depth := minf(uv[faces[i]].y,minf(uv[faces[i+1]].y,uv[faces[i+2]].y))
        if not rings.has(depth): rings[depth] = PackedInt32Array()
        rings[depth].append(faces[i])
        rings[depth].append(faces[i+1])
        rings[depth].append(faces[i+2])
    var depths := rings.keys()
    depths.sort()
    depths.reverse()
    var order := PackedInt32Array()
    for depth in depths: order.append_array(rings[depth])
    arrays[Mesh.ARRAY_INDEX] = order
    var glass := ArrayMesh.new()
    glass.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    throat.mesh = glass
    return scene
