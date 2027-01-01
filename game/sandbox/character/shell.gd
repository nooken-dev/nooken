extends RefCounted
## Turned metal, enamel fairings and round trim. Authored in millimeters, +Z forward.
## A whole moving assembly shares a single surface, including its different paints.

enum Paint { GOLD, BRASS, GASKET, GRAPHITE, GLASS, TURQUOISE, CREAM, AMBER,
    HONEY, POPPY, SKIN, LEATHER, TWILL }

const FRONT := Basis(Vector3.RIGHT, PI / 2.0)
const SIDE := Basis(Vector3.BACK, -PI / 2.0)
const MM := 0.001

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _finish := PackedVector2Array()
var _indices := PackedInt32Array()
var _paint := ShaderMaterial.new()


func _init() -> void:
    _paint.shader = preload("res://sandbox/character/enamel.gdshader")
    var ink := ShaderMaterial.new()
    ink.shader = preload("res://sandbox/character/ink.gdshader")
    _paint.next_pass = ink


func mount(parent: Node3D, title: String, pivot := Vector3.ZERO) -> MeshInstance3D:
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _verts
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_TEX_UV] = _finish
    arrays[Mesh.ARRAY_INDEX] = _indices
    var assembly := MeshInstance3D.new()
    assembly.name = title
    assembly.position = pivot * MM
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    assembly.mesh = mesh
    assembly.material_override = _paint
    parent.add_child(assembly)
    _verts = PackedVector3Array()
    _normals = PackedVector3Array()
    _finish = PackedVector2Array()
    _indices = PackedInt32Array()
    return assembly


## Cross sections ordered bottom up. Rows hold Y, X radius, Z radius, optional Z
## offset, contact shade and X offset. Exponents below one square off the footprint.
func loft(paint: Paint, rows: Array, at := Vector3.ZERO, frame := Basis.IDENTITY,
        sides := 20, exponent := 1.0) -> void:
    var first := _verts.size()
    var ring := PackedVector3Array()
    for j in sides:
        var a := TAU * j / sides
        var x := sin(a)
        var z := cos(a)
        ring.append(Vector3(signf(x) * pow(absf(x), exponent), 0.0, signf(z) * pow(absf(z), exponent)))
    for row in rows:
        var center := at + frame * Vector3(row[5] if row.size() > 5 else 0,
                row[0], row[3] if row.size() > 3 else 0)
        var radii := Vector3(row[1], 0, row[2])
        var finish := Vector2(paint, row[4] if row.size() > 4 else 1.0)
        for sample in ring:
            _verts.append((center + frame * (sample * radii)) * MM)
            _finish.append(finish)
    _join(first, rows.size(), sides, false)


## An open garment, with a visible lining and a different cut at each height.
## Rows hold Y, X/Z radii, Z offset, opening half-angle and front hem rise.
func drape(paint: Paint, rows: Array, thickness: float, sides := 30) -> void:
    var first := _verts.size()
    for row in rows:
        var angle := deg_to_rad(row[4])
        for j in 2 * sides:
            var inner := j >= sides
            var k := 2 * sides - j - 1 if inner else j
            var a := lerpf(angle, TAU - angle, float(k) / (sides - 1))
            var inset := thickness if inner else 0.0
            var rise: float = row[5] * cos(a)
            var p := Vector3((row[1] - inset) * sin(a), row[0] + rise,
                    row[3] + (row[2] - inset) * cos(a))
            _verts.append(p * MM)
            _finish.append(Vector2(paint, .62 if inner else 1.0))
    _join(first, rows.size(), 2 * sides, false, true)


## Round trim follows an ellipse in the local XZ plane.
func rim(paint: Paint, at: Vector3, rx: float, rz: float, radius: float,
        frame := Basis.IDENTITY, sides := 24) -> void:
    var first := _verts.size()
    for i in 8:
        var b := TAU * i / 8.0
        var finish := Vector2(paint, 0.93 + 0.07 * cos(b))
        for j in sides:
            var a := TAU * j / sides
            var r := radius * cos(b)
            var p := Vector3((rx + r) * sin(a), radius * sin(b), (rz + r) * cos(a))
            _verts.append((at + frame * p) * MM)
            _finish.append(finish)
    _join(first, 8, sides, true)


func ball(paint: Paint, at: Vector3, radii: Vector3, frame := Basis.IDENTITY,
        sides := 16) -> void:
    var rows := []
    var count := maxi(6, sides >> 1)
    for i in count + 1:
        var a := PI * (float(i) / count - 0.5)
        var r := maxf(cos(a), 0.001)
        rows.append([radii.y * sin(a), radii.x * r, radii.z * r])
    loft(paint, rows, at, frame, sides)


func disc(paint: Paint, at: Vector3, radius: float, depth: float,
        frame := Basis.IDENTITY, sides := 16) -> void:
    var h := depth / 2.0
    var bevel := minf(radius * 0.17, h * 0.6)
    loft(paint, [
        [-h, radius - bevel, radius - bevel], [bevel - h, radius, radius],
        [h - bevel, radius, radius], [h, radius - bevel, radius - bevel],
    ], at, frame, sides)


## Carry a round profile along a bent seam without gaps between segments.
func cord(paint: Paint, path: Array, radius: float, sides := 10) -> void:
    var first := _verts.size()
    var cross_axis := Vector3.BACK
    for i in path.size():
        var prev: Vector3 = path[maxi(0, i - 1)]
        var next: Vector3 = path[mini(path.size() - 1, i + 1)]
        var axis := (next - prev).normalized()
        cross_axis = cross_axis.slide(axis).normalized()
        var radial := cross_axis.cross(axis)
        for j in sides:
            var angle := TAU * j / sides
            var n := cross_axis * sin(angle) + radial * cos(angle)
            _verts.append((path[i] + n * radius) * MM)
            _finish.append(Vector2(paint, 1.0))
    _join(first, path.size(), sides, false)


func rod(paint: Paint, a: Vector3, b: Vector3, radius: float, sides := 10) -> void:
    var axis := (b - a).normalized()
    disc(paint, (a + b) * 0.5, radius, a.distance_to(b),
            Basis(Quaternion(Vector3.UP, axis)), sides)


func _join(first: int, count: int, sides: int, loop: bool, open_front := false) -> void:
    # Differentiate along each ring and along the profile. A wrapped profile
    # has no end caps, so its inside edge keeps the same smooth normals.
    for i in count:
        var start := first + i * sides
        var below := start - sides if i > 0 else (start + (count - 1) * sides if loop else start)
        var above := start + sides if i + 1 < count else (first if loop else start)
        for j in sides:
            var k := (j + 1) % sides
            var tangent := _verts[start + k] - _verts[start + (j + sides - 1) % sides]
            var rise := _verts[above + j] - _verts[below + j]
            _normals.append(tangent.cross(rise).normalized())
            if above != start:
                _indices.append_array(PackedInt32Array([
                    start + j, above + j, start + k, start + k, above + j, above + k,
                ]))
    if open_front:
        _hem(first, sides, -1)
        _hem(first + sides * (count - 1), sides, 1)
    elif not loop:
        _cap(first, sides, -1)
        _cap(first + sides * (count - 1), sides, 1)


func _hem(offset: int, sides: int, direction: int) -> void:
    # Bridge the outer and inner edges of an open curve, leaving the neck free.
    for j in (sides >> 1) - 1:
        var a := offset + j
        var b := offset + sides - j - 1
        var first := _verts.size()
        var along := _verts[a + 1] - _verts[a]
        var across := _verts[b] - _verts[a]
        var normal := along.cross(across).normalized() * direction
        for k in [a, b, a + 1, b - 1]:
            _verts.append(_verts[k])
            _normals.append(normal)
            _finish.append(_finish[a])
        for k in ([0, 1, 2, 2, 1, 3] if direction > 0 else [0, 2, 1, 2, 3, 1]):
            _indices.append(first + k)


func _cap(offset: int, sides: int, direction: int) -> void:
    var first := _verts.size()
    var center := (_verts[offset] + _verts[offset + (sides >> 1)]) * 0.5
    var a := _verts[offset] - center
    var b := _verts[offset + 1] - center
    var normal := a.cross(b).normalized() * direction
    var finish := _finish[offset]
    for j in sides:
        _verts.append(_verts[offset + j])
        _normals.append(normal)
        _finish.append(finish)
        if j > 1:
            _indices.append(first)
            _indices.append(first + j if direction > 0 else first + j - 1)
            _indices.append(first + j - 1 if direction > 0 else first + j)
