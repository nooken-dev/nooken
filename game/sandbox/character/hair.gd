extends Node3D
## Combed locks following the pilot's head, with a sprung three-part ponytail.
## Profiles are in millimetres, local +Z forward. UV.x is the tint, UV.y the
## length of the lock, UV2.x the transverse coordinate and UV2.y the sway.

const Shell := preload("res://sandbox/character/shell.gd")
const MM := .001
const PONY := 1
const RIBBON := 2
const TIE := Vector3(16, 152, -151)
const TIE_AXIS := Vector3(.26, .48, -.84)
const JOINTS := [&"knot", &"fall", &"flick"]

var _paint := ShaderMaterial.new()
var _angles := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _velocity := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _time := 0.

var _points := PackedVector3Array()
var _shading := PackedVector2Array()
var _comb := PackedVector2Array()
var _normals := PackedVector3Array()
var _axes := PackedFloat32Array()
var _indices := PackedInt32Array()


func _init() -> void:
    name = "Ponytail"
    _paint.shader = preload("res://sandbox/character/hair.gdshader")
    _crown()
    _fringe()
    _clasp()
    _tail()
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _points
    arrays[Mesh.ARRAY_TEX_UV] = _shading
    arrays[Mesh.ARRAY_TEX_UV2] = _comb
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_TANGENT] = _axes
    arrays[Mesh.ARRAY_INDEX] = _indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var hair := MeshInstance3D.new()
    hair.name = "Locks"
    hair.mesh = mesh
    hair.extra_cull_margin = .65
    hair.material_override = _paint
    add_child(hair)
    animate(0., 0., true)


func _crown() -> void:
    # A continuous hairline beneath the overlapping crown, temples and nape.
    const SIDES := 44
    for row in 15:
        var t := float(row) / 14.
        for i in SIDES:
            var a := -TAU * i / SIDES
            var hairline := lerpf(-131., 83., smoothstep(-.26, .9, cos(a)))
            var rise := lerpf(.001, acos((hairline - 7.) / 169.), t)
            var p := Vector3(155. * sin(a) * sin(rise), 7. + 169. * cos(rise),
                -11. + 169. * cos(a) * sin(rise))
            _points.append(p * MM)
            _shading.append(Vector2(.79, t))
            _comb.append(Vector2.ZERO)
    _stitch(0, 15, SIDES)
    for s in [-1., 1.]:
        _lock(.92, [[127*s, -60, 13, 8, 5], [147*s, -43, -40, 34, 15],
            [119*s, -12, -113, 43, 20], [77*s, 61, -152, 49, 18],
            [39*s, 117, -147, 26, 13], [18, 151, -145, 1, 1]])
        _lock(.76, [[59*s, -119, -63, 1, 1], [77*s, -73, -121, 50, 17],
            [58*s, 1, -166, 53, 19], [37*s, 76, -163, 43, 19], [13, 148, -140, 1, 1]])
        _lock(.91, [[137*s, 32, 13, 13, 8], [147*s, 34, -49, 31, 12],
            [110*s, 67, -115, 38, 18], [56*s, 117, -127, 29, 20], [14, 150, -136, 2, 2]])
        _lock(1., [[28*s, 138, 74, 6, 4], [58*s, 164, 14, 41, 16],
            [64*s, 152, -54, 47, 20], [42*s, 134, -105, 44, 24], [16, 151, -144, 3, 2]])
        _lock(.78, [[135*s, -37, -48, 3, 2], [129*s, -67, -90, 21, 11],
            [104*s, -117, -90, 14, 9], [102*s, -147, -68, .3, .3]])
    _lock(.85, [[-30, 141, 50, 7, 3], [-15, 170, 8, 38, 16],
        [0, 163, -70, 44, 21], [12, 144, -119, 28, 24], [17, 155, -149, 2, 2]])


func _fringe() -> void:
    # An asymmetric part, long sweep on the right and split wisps over the brow.
    _lock(.98, [[-30, 165, 37, 6, 5], [23, 157, 77, 38, 22],
        [78, 122, 98, 43, 21], [119, 80, 89, 30, 18], [152, 43, 52, 1, .5]])
    _lock(1.08, [[-42, 153, 58, 9, 6], [-7, 159, 91, 36, 19],
        [24, 126, 134, 43, 21], [58, 86, 146, 34, 18],
        [94, 59, 136, 20, 11], [112, 29, 108, .4, .4]])
    _lock(1., [[-34, 160, 55, 7, 5], [-36, 136, 116, 28, 18],
        [-16, 94, 154, 25, 16], [11, 55, 161, 16, 10], [17, 14, 157, .5, .5]])
    _lock(.9, [[-43, 146, 77, 5, 5], [-50, 116, 129, 20, 16],
        [-45, 76, 148, 13, 9], [-28, 42, 151, .5, .5]])
    _lock(1.03, [[-13, 167, 40, 6, 4], [-55, 149, 89, 33, 19],
        [-84, 109, 117, 38, 19], [-92, 68, 127, 26, 15], [-116, 18, 109, .4, .4]])
    _lock(.93, [[-52, 149, 31, 4, 5], [-98, 127, 72, 25, 15],
        [-132, 84, 76, 31, 16], [-150, 36, 54, 13, 9], [-150, 11, 60, .5, .4]])
    for s in [-1., 1.]:
        # Tuck the right side behind the boom mic at cheek level.
        var tuck := 16 if s > 0. else 0
        _lock(.96, [[80*s, 116, 81, 4, 4], [113*s, 75, 103, 26, 15],
            [130*s, 15, 102, 24, 13], [129*s, -59, 101 - tuck, 16, 12],
            [117*s, -113, 98 - tuck, 10, 7], [135*s, -160, 111, .4, .4]])
        _lock(.83, [[106*s, 97, 53, 5, 5], [141*s, 55, 74, 22, 15],
            [155*s, -22, 64, 26, 15], [148*s, -99, 62, 22, 12],
            [159*s, -156, 78, 10, 5], [(181+s*4)*s, -177+s*10, 66, .4, .4]])
        _lock(1.05, [[129*s, 37, 90, 2, 2], [143*s, -10, 91, 8, 7],
            [151*s, -66, 84 - tuck, 6, 5], [171*s, -117, 99 - tuck * 3, .3, .3]])


func _clasp() -> void:
    var shell := Shell.new()
    var axis := TIE_AXIS.normalized()
    var frame := Basis(Quaternion(Vector3.UP, axis))
    shell.disc(Shell.Paint.BRASS, TIE, 65., 59., frame, 28)
    shell.disc(Shell.Paint.GOLD, TIE, 68., 44., frame, 28)
    for s in [-1., 1.]:
        shell.rim(Shell.Paint.CREAM, TIE + axis * s * 16., 67., 67., 3., frame, 28)
    shell.mount(self, "GoldTie")


func _tail() -> void:
    _lock(.81, [[13, 139, -136, 43, 43], [43, 199, -224, 73, 68],
        [102, 160, -302, 89, 76], [143, 48, -350, 97, 70],
        [156, -96, -363, 83, 60], [206, -233, -355, 52, 42],
        [278, -314, -324, 27, 19], [352, -341, -282, .5, .5]], PONY)
    _lock(1., [[17, 154, -157, 21, 26], [52, 229, -239, 53, 41],
        [111, 202, -339, 62, 40], [182, 94, -398, 45, 36],
        [187, -67, -432, 58, 41], [212, -213, -421, 45, 23],
        [269, -288, -414, 24, 16], [336, -306, -440, .4, .4]], PONY)
    _lock(.92, [[18, 152, -152, 17, 19], [96, 206, -213, 32, 32],
        [165, 157, -272, 48, 42], [204, 55, -326, 53, 40],
        [236, -56, -332, 46, 35], [243, -168, -309, 39, 25],
        [302, -260, -284, 20, 13], [360, -267, -246, .4, .4]], PONY)
    _lock(.92, [[5, 145, -148, 27, 21], [1, 174, -240, 46, 40],
        [28, 127, -325, 46, 37], [59, 12, -393, 53, 46],
        [82, -116, -421, 41, 32], [115, -207, -397, 23, 20],
        [140, -272, -344, 12, 9], [128, -312, -312, .4, .4]], PONY)
    _lock(1.06, [[12, 132, -130, 29, 28], [74, 145, -206, 52, 42],
        [135, 113, -239, 41, 36], [146, 12, -267, 45, 34],
        [174, -105, -288, 34, 27], [216, -205, -276, 21, 18],
        [230, -276, -286, 9, 8], [221, -333, -305, .3, .3]], PONY)
    _lock(1.13, [[34, 159, -168, 5, 6], [108, 211, -235, 12, 12],
        [192, 165, -301, 21, 15], [256, 55, -322, 14, 11],
        [278, -63, -337, 10, 8], [316, -132, -363, .3, .3]], PONY)
    _lock(1., [[19, 162, -164, 14, 12], [2, 210, -246, 27, 23],
        [21, 177, -361, 26, 18], [96, 58, -431, 34, 24],
        [174, -36, -458, 31, 21], [201, -115, -457, 16, 12],
        [192, -198, -466, .4, .4]], PONY)
    _lock(2., [[65, 151, -138, 20, 5], [108, 155, -163, 19, 4],
        [171, 115, -206, 25, 4], [212, 45, -223, 23, 4],
        [267, 8, -216, 23, 4], [313, -5, -191, .5, .4]], RIBBON)
    _lock(2., [[70, 159, -134, 20, 4], [123, 179, -168, 21, 5],
        [169, 170, -206, 18, 4], [204, 136, -210, 19, 4],
        [244, 107, -184, 14, 4], [292, 103, -141, .5, .4]], RIBBON)


# Profile samples carry x, y, z, half width and thickness. The frame follows
# the scalp for the bangs, and parallel-transports along the falling tail.
func _lock(tint: float, profile: Array, kind := 0) -> void:
    const STEPS := 4
    const SIDES := 12
    var path := PackedVector3Array()
    var radii := PackedVector2Array()
    for row in profile:
        path.append(Vector3(row[0], row[1], row[2]))
        radii.append(Vector2(row[3], row[4]))
    var start := _points.size()
    var last := path.size() - 1
    var count := last * STEPS + 1
    var wide := Vector3.RIGHT
    for i in count:
        var j := mini(floori(float(i) / STEPS), last - 1)
        var t := float(i - j * STEPS) / STEPS
        var before := maxi(0, j - 1)
        var after := mini(j + 2, last)
        var p := path[j].cubic_interpolate(path[j + 1], path[before], path[after], t)
        var r := radii[j].cubic_interpolate(radii[j + 1], radii[before], radii[after], t)
        var ahead := path[j].cubic_interpolate(path[j + 1], path[before], path[after], t + .001)
        var axis := (ahead - p).normalized()
        if kind == 0:
            wide = p.cross(axis).normalized()
        elif kind == RIBBON:
            wide = Vector3.BACK.cross(axis).normalized()
        else:
            wide = wide.slide(axis).normalized()
        var normal := axis.cross(wide)
        var u := float(i) / (count - 1)
        if kind == PONY:
            # Gather every layer inside the clasp before it fans out.
            var spread := smoothstep(.01, .15, u)
            p -= (p - TIE).slide(TIE_AXIS.normalized()) * (1. - spread)
            r *= lerpf(.58, 1., spread)
        var sway := u if kind == PONY else (.49 * u if kind == RIBBON else 0.)
        for k in SIDES:
            var a := TAU * k / SIDES
            var point := p + wide * (r.x * cos(a)) + normal * (r.y * sin(a))
            _points.append(point * MM)
            _shading.append(Vector2(tint, u))
            _comb.append(Vector2(cos(a), sway))
    _stitch(start, count, SIDES)


func _stitch(first: int, count: int, sides: int) -> void:
    for i in count:
        var offset := first + i * sides
        var above := offset + sides if i < count - 1 else offset
        var below := offset - sides if i > 0 else offset
        for j in sides:
            var k := (j + 1) % sides
            var edge := _points[offset + k] - _points[offset + (j + sides - 1) % sides]
            var axis := (_points[above + j] - _points[below + j]).normalized()
            _normals.append(edge.cross(axis).normalized())
            _axes.append_array(PackedFloat32Array([axis.x, axis.y, axis.z, 1.]))
            if i < count - 1:
                _indices.append_array(PackedInt32Array([
                    offset + j, above + j, offset + k, offset + k, above + j, above + k,
                ]))


func animate(delta: float, speed: float, reduced_motion: bool,
        stride_phase := 0., turn := 0.) -> void:
    if reduced_motion:
        _angles.fill(Vector3.ZERO)
        _velocity.fill(Vector3.ZERO)
    else:
        _time += delta
        var pace := clampf(speed / 4.8, 0., 1.)
        var phase := stride_phase * TAU
        var response := Vector3(.42 * pace + .16 * pace * sin(2. * phase) + .027 * sin(_time * 1.74),
            -.45 * turn + .165 * pace * sin(phase) + .045 * sin(_time * 1.12),
            -.21 * turn + .18 * pace * cos(phase) + .044 * sin(_time * 1.52))
        # Keep the springs stable on a slow frame. Each joint follows the
        # preceding link, so the tips arrive after a step or change of course.
        var elapsed := minf(delta, .1)
        while elapsed > .00001:
            var step := minf(elapsed, 1. / 120.)
            for i in 3:
                var frequency := 33. - i * 6.
                var goal: Vector3 = response if i == 0 else _angles[i - 1]
                _velocity[i] += ((goal - _angles[i]) * frequency - 1.47 * _velocity[i]) * frequency * step
                _angles[i] += _velocity[i] * step
            elapsed -= step
    for i in 3:
        _paint.set_shader_parameter(JOINTS[i], Basis.from_euler(_angles[i] * (.52 - i * .12)))
