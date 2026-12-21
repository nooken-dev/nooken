extends RefCounted
## Small machined parts share one indexed surface per moving assembly.
## The two UV channels select a pigment and a finish in Puffin Bay's glaze.

enum { SHELL, TRIM, STRIPE, PETROL, STEEL, RUBBER, GLASS, SKY, GOLD, WARM,
       ICE, PEARL, CELL, GRID, BARK, LEAF, LIME, ORANGE, FABRIC, EMBER, INDIGO }
const FINISH := [5, 11, 5, 7, 8, 9, 7, 7, 4, 6, 6, 11, 7, 4, 2, 0, 0, 5, 3, 6, 7]
const FRONT := Basis(Vector3.RIGHT, PI * .5)

var _positions := PackedVector3Array()
var _normals := PackedVector3Array()
var _paint := PackedVector2Array()
var _shading := PackedColorArray()
var _indices := PackedInt32Array()


func finish() -> ArrayMesh:
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _positions
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_TEX_UV] = _paint
    arrays[Mesh.ARRAY_COLOR] = _shading
    arrays[Mesh.ARRAY_INDEX] = _indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    return mesh


func point(at: Vector3, normal: Vector3, pigment: int) -> void:
    _positions.append(at)
    _normals.append(normal)
    _paint.append(Vector2(pigment + .25, FINISH[pigment] + .25))
    var occlusion := (.92 + .08 * normal.y) * (.77 + .23 * smoothstep(-.04, .19, at.y))
    _shading.append(Color(occlusion, occlusion, occlusion))


func quad(a: int, b: int, c: int, d: int) -> void:
    _indices.append(a)
    _indices.append(b)
    _indices.append(c)
    _indices.append(c)
    _indices.append(d)
    _indices.append(a)


func _cap(start: int, count: int, reverse: bool) -> void:
    for i in range(1, count - 1):
        _indices.append(start)
        _indices.append(start + i + int(reverse))
        _indices.append(start + i + int(not reverse))


## Spin a profile of [radius, height, ...] about Y. A returning profile
## leaves its centre open, as on the speaker horn and porthole surrounds.
func spin(at: Vector3, profile: Array, pigment: int, count := 20,
        axis := Basis.IDENTITY, depth := 1., caps := true) -> void:
    var circle := PackedVector2Array()
    for i in count:
        circle.append(Vector2.from_angle(i * TAU / count))
    var first := _positions.size()
    for j in range(0, profile.size(), 2):
        var low := maxi(j - 2, 0)
        var high := mini(j + 2, profile.size() - 2)
        var side: float = profile[high + 1] - profile[low + 1]
        var up: float = profile[low] - profile[high]
        var start := _positions.size()
        for i in count:
            var radial := circle[i]
            var p := Vector3(radial.x * profile[j], profile[j + 1], radial.y * profile[j] * depth)
            var n := Vector3(radial.x * side, up, radial.y * side / depth).normalized()
            point(at + axis * p, axis * n, pigment)
            if j > 0:
                var next := start + (i + 1) % count
                quad(start + i - count, next - count, next, start + i)
    if caps:
        var last := _positions.size() - count
        for upper in [false, true]:
            var start := _positions.size()
            var n := axis.y if upper else -axis.y
            for i in count:
                point(_positions[(last if upper else first) + i], n, pigment)
            _cap(start, count, not upper)


func rod(a: Vector3, b: Vector3, radius: float, pigment: int, count := 8) -> void:
    spin(a, [radius, 0., radius, a.distance_to(b)], pigment, count,
        Basis(Quaternion(Vector3.UP, a.direction_to(b))))


func orb(at: Vector3, radius: float, pigment: int, count := 10) -> void:
    spin(at, [.18 * radius, -.98 * radius, .71 * radius, -.71 * radius,
        radius, 0., .71 * radius, .71 * radius, .18 * radius, .98 * radius], pigment, count)


## Extrude a convex outline anticlockwise in XY with a bevel on both rims.
func plate(at: Vector3, outline: PackedVector2Array, thickness: float, pigment: int,
        bevel: float, basis := Basis.IDENTITY) -> void:
    var count := outline.size()
    var start := _positions.size()
    for i in count:
        var p := outline[i]
        var a := outline[i - 1].direction_to(p).orthogonal()
        var b := p.direction_to(outline[(i + 1) % count]).orthogonal()
        var inset := p - (a + b) * (bevel / (1. + a.dot(b)))
        var normal := basis * Vector3(a.x + b.x, a.y + b.y, 0.).normalized()
        for side in [-1., 1.]:
            point(at + basis * Vector3(inset.x, inset.y, side * thickness * .5), basis.z * side, pigment)
            point(at + basis * Vector3(p.x, p.y, side * (thickness * .5 - bevel)), normal, pigment)
        var j := start + 4 * i
        var k := start + 4 * ((i + 1) % count)
        quad(j, j + 1, k + 1, k)
        quad(j + 1, j + 3, k + 3, k + 1)
        quad(j + 3, j + 2, k + 2, k + 3)
        if i > 1:
            _indices.append_array([start, j - 4, j, start + 2, j + 2, j - 2])


func panel(at: Vector3, size: Vector3, pigment: int, radius := .035, basis := Basis.IDENTITY) -> void:
    var half := Vector2(size.x, size.y) * .5
    var limit := minf(half.x, half.y)
    var arc_steps := 1 if minf(radius, limit) < .06 else 4
    # The mitres on opposing corners must not cross on a very narrow face.
    var r := minf(radius, limit * (.75 if arc_steps == 1 else .92))
    var outline := PackedVector2Array()
    for corner in 4:
        var sign_xy := Vector2(1. if corner in [0, 3] else -1., 1. if corner < 2 else -1.)
        var centre := (half - Vector2.ONE * r) * sign_xy
        for j in arc_steps + 1:
            var angle := (corner + float(j) / arc_steps) * PI * .5
            outline.append(centre + Vector2.from_angle(angle) * r)
    plate(at, outline, size.z, pigment, minf(r * .55, size.z * .34), basis)
