extends RefCounted
## Bake all the paint on each moving assembly into one mesh. Only the
## articulated pivots move during playback.

const SILHOUETTE := [
    Vector2(1., 0), Vector2(.72, .72), Vector2(0, 1.), Vector2(-.72, .72),
    Vector2(-1., 0), Vector2(-.72, -.72), Vector2(0, -1.), Vector2(.72, -.72),
]

var _material := ShaderMaterial.new()
var _ball: Array
var _circle: Array
var _block: Array
var _pipe: Array
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _ink := PackedVector2Array()
var _indices := PackedInt32Array()


func _init() -> void:
    _material.shader = preload("res://sandbox/band/pigment.gdshader")
    var contour := ShaderMaterial.new()
    contour.shader = preload("res://sandbox/band/contour.gdshader")
    _material.next_pass = contour
    var sphere := SphereMesh.new()
    sphere.radial_segments = 16
    sphere.rings = 7
    sphere.radius = .5
    sphere.height = 1.
    _ball = sphere.get_mesh_arrays()
    var cube := BoxMesh.new()
    cube.size = Vector3.ONE
    _block = cube.get_mesh_arrays()
    var cylinder := CylinderMesh.new()
    cylinder.height = 1.
    cylinder.radial_segments = 16
    cylinder.rings = 0
    _pipe = cylinder.get_mesh_arrays()
    for i in 16:
        _circle.append(Vector2.from_angle(TAU * i / 16.))


func set_hologram(enabled: bool) -> void:
    _parameter(&"hologram", enabled)


func set_projection(progress: float) -> void:
    _parameter(&"projection", progress)


func set_projection_plane(pose: Transform3D) -> void:
    # Measure from the soles in band-local metres, even when a parent scales
    # the entire device. Both draws use this plane for every articulated part.
    var up := pose.basis.y / maxf(pose.basis.y.length_squared(), .000001)
    _parameter(&"height_axis", Vector4(up.x, up.y, up.z, -up.dot(pose.origin)))


func _parameter(key: StringName, value: Variant) -> void:
    _material.set_shader_parameter(key, value)
    var contour := _material.next_pass as ShaderMaterial
    contour.set_shader_parameter(key, value)


func ball(at: Vector3, size: Vector3, pigment: Color, angle := 0., ink := true) -> void:
    _primitive(_ball, Transform3D(Basis(Vector3.BACK, angle).scaled_local(size), at),
        pigment, ink)


func box(at: Vector3, size: Vector3, pigment: Color, angle := 0., ink := false) -> void:
    _primitive(_block, Transform3D(Basis(Vector3.BACK, angle).scaled_local(size), at),
        pigment, ink)


func tube(from: Vector3, to: Vector3, radius: float, pigment: Color, ink := false) -> void:
    var ray := to - from
    var size := Vector3(radius * 2., ray.length(), radius * 2.)
    var axes := Basis(Quaternion(Vector3.UP, ray.normalized())).scaled_local(size)
    _primitive(_pipe, Transform3D(axes, (from + to) * .5), pigment, ink)


func loft(rings: Array[Vector4], pigment: Color, circular := false) -> void:
    # Each ring holds the height, two half widths and a center shift along +Z.
    var section := _circle if circular else SILHOUETTE
    for row in range(rings.size() - 1):
        var low := rings[row]
        var high := rings[row + 1]
        for corner in section.size():
            var a: Vector2 = section[corner]
            var b: Vector2 = section[(corner + 1) % section.size()]
            _quad(_ring_point(low, a), _ring_point(high, a),
                _ring_point(high, b), _ring_point(low, b), pigment, true)
    var bottom: Vector4 = rings.front()
    var top: Vector4 = rings.back()
    for corner in section.size():
        var a: Vector2 = section[corner]
        var b: Vector2 = section[(corner + 1) % section.size()]
        _triangle(Vector3(0, bottom.x, bottom.w), _ring_point(bottom, a),
            _ring_point(bottom, b), pigment, false)
        _triangle(Vector3(0, top.x, top.w), _ring_point(top, b),
            _ring_point(top, a), pigment, false)


func profile(points: PackedVector2Array, at: Vector3, depth: float,
        pigment: Color, ink := true) -> void:
    # A beveled, sometimes concave silhouette with a flat front.
    var triangles := Geometry2D.triangulate_polygon(points)
    var center := Vector2.ZERO
    for point in points:
        center += point
    center /= float(points.size())
    var front := PackedVector3Array()
    var back := PackedVector3Array()
    for point in points:
        var face_point := point.lerp(center, .055)
        front.append(at + Vector3(face_point.x, face_point.y, depth * .5))
        back.append(at + Vector3(point.x, point.y, -depth * .5))
    for i in range(0, triangles.size(), 3):
        var a := triangles[i]
        var b := triangles[i + 1]
        var c := triangles[i + 2]
        if (points[b] - points[a]).cross(points[c] - points[a]) < 0.:
            var swap := b
            b = c
            c = swap
        _triangle(front[a], front[b], front[c], pigment, false)
        _triangle(back[c], back[b], back[a], pigment, false)
    var signed_area := 0.
    for i in points.size():
        signed_area += points[i].cross(points[(i + 1) % points.size()])
    for i in points.size():
        var next := (i + 1) % points.size()
        if signed_area > 0.:
            _quad(front[i], back[i], back[next], front[next], pigment, ink)
        else:
            _quad(front[next], back[next], back[i], front[i], pigment, ink)


func blade(base: Vector3, edge: Vector3, root: Vector3, tip: Vector3,
        pigment: Color, ink := true) -> void:
    # Four faces give a hair lock a ridge at the root and weight in profile.
    var inside := (base + edge + root + tip) * .25
    _facet(base, tip, edge, inside, pigment, ink)
    _facet(edge, tip, root, inside, pigment.darkened(.12), ink)
    _facet(root, tip, base, inside, pigment.darkened(.07), ink)
    _facet(base, edge, root, inside, pigment, ink)


func _facet(a: Vector3, b: Vector3, c: Vector3, inside: Vector3, pigment: Color, ink: bool) -> void:
    if (b - a).cross(c - a).dot(inside - a) > .0:
        _triangle(c, b, a, pigment, ink)
    else:
        _triangle(a, b, c, pigment, ink)


func attach(parent: Node3D, label: String) -> MeshInstance3D:
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _points
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_COLOR] = _colors
    arrays[Mesh.ARRAY_TEX_UV] = _ink
    arrays[Mesh.ARRAY_INDEX] = _indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    mesh.surface_set_material(0, _material)
    var painted := MeshInstance3D.new()
    painted.name = label
    painted.mesh = mesh
    painted.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(painted)
    _points = PackedVector3Array()
    _normals = PackedVector3Array()
    _colors = PackedColorArray()
    _ink = PackedVector2Array()
    _indices = PackedInt32Array()
    return painted


func _ring_point(ring: Vector4, point: Vector2) -> Vector3:
    return Vector3(point.x * ring.y, ring.x, point.y * ring.z + ring.w)


func _primitive(arrays: Array, local: Transform3D, pigment: Color, ink: bool) -> void:
    var offset := _points.size()
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var normal_matrix := local.basis.inverse().transposed()
    for i in vertices.size():
        _vertex(local * vertices[i], (normal_matrix * normals[i]).normalized(), pigment, ink)
    for index in indices:
        _indices.append(offset + index)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, pigment: Color, ink: bool) -> void:
    _triangle(a, b, c, pigment, ink)
    _triangle(a, c, d, pigment, ink)


func _triangle(a: Vector3, b: Vector3, c: Vector3, pigment: Color, ink: bool) -> void:
    var at := _points.size()
    var normal := (b - a).cross(c - a).normalized()
    _vertex(a, normal, pigment, ink)
    _vertex(b, normal, pigment, ink)
    _vertex(c, normal, pigment, ink)
    # Godot expects clockwise triangles on the outward face.
    _indices.append_array([at + 2, at + 1, at])


func _vertex(point: Vector3, normal: Vector3, pigment: Color, ink: bool) -> void:
    _points.append(point)
    _normals.append(normal)
    _colors.append(pigment)
    _ink.append(Vector2(float(ink), 0.))
