extends RefCounted
## Batch a rigid assembly into one indexed mesh. The host's glaze shader reads
## the dye and finish from UV, just as it does on the island's baked props.

const OAK := Vector2(1, 1)
const HONEY := Vector2(2, 1)
const BARK := Vector2(3, 2)
const SHELL := Vector2(4, 5)
const MAIN := Vector2(5, 11)
const SHADE := Vector2(6, 5)
const ACCENT := Vector2(7, 11)
const POP := Vector2(8, 5)
const CHINA := Vector2(9, 7)
const INK := Vector2(10, 9)
const CLOTH := Vector2(11, 3)
const WEAVE := Vector2(12, 3)
const GOLD := Vector2(13, 4)
const TRIM := Vector2(14, 11)
# The last six slots replace the host's keyboard dyes.
const STEEL := Vector2(15, 8)
const AQUA := Vector2(16, 6)
const GLOW := Vector2(17, 6)
const LEAF := Vector2(18, 0)
const LIME := Vector2(19, 0)
const BLUE := Vector2(20, 7)
const EXTRA_DYES := ["abc4cb", "70ebcf", "ffdf83", "298763", "85c465", "7bc3da"]

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uv := PackedVector2Array()
var _indices := PackedInt32Array()


func finish() -> ArrayMesh:
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _vertices
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_COLOR] = _colors
    arrays[Mesh.ARRAY_TEX_UV] = _uv
    arrays[Mesh.ARRAY_INDEX] = _indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    return mesh


func _point(p: Vector3, n: Vector3, paint: Vector2) -> void:
    _vertices.append(p)
    _normals.append(n)
    _uv.append(paint + Vector2(.25, .25))
    # Soft bounce under the edges and a little contact shade at the feet.
    var light := (.82 + .18 * smoothstep(0., .16, p.y)) * (.94 + .06 * n.y)
    _colors.append(Color(light, light, light))


func _face(a: int, b: int, c: int, d := -1) -> void:
    # Godot fronts wind clockwise. Corners and opposite edges use the same
    # topology, reflected across the box, so orient from their vertex normals.
    var face := (_vertices[b] - _vertices[a]).cross(_vertices[c] - _vertices[a])
    var flip := face.dot(_normals[a] + _normals[b] + _normals[c]) > 0.
    _indices.append(a)
    _indices.append(c if flip else b)
    _indices.append(b if flip else c)
    if d >= 0:
        _indices.append(a)
        _indices.append(d if flip else c)
        _indices.append(c if flip else d)


func box(x: float, y: float, z: float, w: float, h: float, d: float, paint: Vector2,
        bevel := .018, rotation := Basis.IDENTITY) -> void:
    var origin := Vector3(x, y, z)
    var radius := minf(bevel, minf(w, minf(h, d)) * .45)
    var half := Vector3(w, h, d) * .5 - Vector3.ONE * radius
    var start := _vertices.size()
    # Each of the eight corners has a point on each of its three faces.
    # Reuse them along the bevels for continuous normals and crisp flat faces.
    for corner in 8:
        var side := Vector3(1 if corner & 1 else -1, 1 if corner & 2 else -1, 1 if corner & 4 else -1)
        for axis in 3:
            var normal := rotation[axis] * side[axis]
            _point(origin + rotation * (half * side) + normal * radius, normal, paint)
        if radius > 0.:
            var i := start + 3 * corner
            _face(i, i + 1, i + 2)
    for axis in 3:
        var j := (axis + 1) % 3
        var k := (axis + 2) % 3
        for side in 2:
            var a := start + axis + 3 * (side << axis)
            _face(a, a + (3 << j), a + (3 << j) + (3 << k), a + (3 << k))
        if radius > 0.:
            for edge in 4:
                var a := start + 3 * (((edge & 1) << j) + ((edge >> 1) << k))
                _face(a + j, a + k, a + k + (3 << axis), a + j + (3 << axis))


## Revolve consecutive [radius, height] pairs. Increasing heights face out.
## Fold the profile back in toward its base to make a bowl with an inner wall.
func turned(x: float, y: float, z: float, profile: Array, paint: Vector2,
        depth := 1., steps := 16, basis := Basis.IDENTITY) -> void:
    var origin := Vector3(x, y, z)
    var rings := int(profile.size() / 2)
    var loop: bool = profile[0] == profile[-2] and profile[1] == profile[-1]
    for ring in rings:
        var i := 2 * ring
        var prev := maxi(0, i - 2)
        var next := mini(profile.size() - 2, i + 2)
        var rise: float = profile[next + 1] - profile[prev + 1]
        var slope: float = profile[prev] - profile[next]
        var start := _vertices.size()
        for j in steps:
            var v := Vector2.from_angle(TAU * j / steps)
            var normal := Vector3(v.x * rise, slope, v.y * rise / depth).normalized()
            var point := Vector3(v.x * profile[i], profile[i + 1], v.y * depth * profile[i])
            _point(origin + basis * point, basis * normal, paint)
        if ring > 0:
            for j in steps:
                var a := start + j
                var b := start + (j + 1) % steps
                _face(a - steps, b - steps, b, a)
        if not loop and (ring == 0 or ring == rings - 1):
            # Duplicate just the rim so caps stay flat.
            var cap := _vertices.size()
            var normal := basis.y * (-1. if ring == 0 else 1.)
            for j in steps:
                _point(_vertices[start+j], normal, paint)
            for j in range(1, steps - 1):
                _face(cap, cap + j, cap + j + 1)


func rod(a: Vector3, b: Vector3, radius: float, paint: Vector2, steps := 10) -> void:
    var axis := b - a
    var rotation := Basis(Quaternion(Vector3.UP, axis.normalized()))
    turned(a.x, a.y, a.z, [radius, 0., radius, axis.length()], paint, 1., steps, rotation)


func disc(x: float, y: float, z: float, radius: float, depth: float, paint: Vector2) -> void:
    turned(x, y, z, [radius, 0., radius, depth], paint, 1., 16, Basis(Vector3.RIGHT, PI * .5))


func frond(base: Vector3, angle: float, reach: float, rise: float, arc: float, paint: Vector2) -> void:
    var out := Vector3(cos(angle), 0., sin(angle))
    var side := Vector3(-out.z, 0., out.x)
    # A creased blade curving out from the stem. Both faces are visible.
    for sign_dir: float in [1., -1.]:
        for i in 7:
            var t := i / 6.
            var centre := base + out * reach * t + Vector3.UP * (rise * t + arc * sin(PI * t))
            var width := .003 + .082 * sin(PI * t)
            var normal := (out * (-rise - PI * arc * cos(PI * t)) + Vector3.UP * reach).normalized()
            for offset: int in [-1, 0, 1]:
                var at := centre + side * offset * width - normal * absf(offset) * width * .33
                _point(at, (normal + side * offset * .42).normalized() * sign_dir, paint)
            if i > 0:
                var a := _vertices.size() - 6
                _face(a, a + 1, a + 4, a + 3)
                _face(a + 1, a + 2, a + 5, a + 4)
