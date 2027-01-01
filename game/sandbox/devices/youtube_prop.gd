extends Node3D
## The video surface mounts at Screen. The rest of the station shares one mesh.

const SCREEN_SIZE := Vector2(2.52, 1.4175)
const MAT_SIZE := Vector2(4.91, 2.66)
const MAT_CENTER := Vector2(.335, .325)
const MAT_RADIUS := .46

# Pigments are sRGB. The alpha channel carries the polished finish.
const IVORY := Color(.91, .80, .63, .46)
const BONE := Color(.99, .89, .73, .49)
const EDGE := Color(.67, .49, .32, .40)
const BRASS := Color(.76, .49, .19, .94)
const GOLD := Color(.91, .65, .31, .92)
const BRONZE := Color(.48, .32, .22, .74)
const STEEL := Color(.24, .20, .18, .63)
const INK := Color(.15, .122, .125, .25)
const RECESS := Color(.087, .080, .092, .39)
const LEATHER := Color(.24, .132, .115, .48)
const LINING := Color(.121, .086, .091, .15)
const RED := Color(.78, .13, .080, .75)
const CARMINE := Color(.44, .08, .066, .49)
const CREAM := Color(.99, .935, .78, .28)
const CLOTH := Color(.89, .78, .62, .04)
const THREAD := Color(.99, .893, .743, .11)
const STITCH := Color(.72, .47, .34, .10)
const BLUE := Color(.285, .505, .68, .16)
const NAVY := Color(.128, .33, .50, .15)
const WATER := Color(.225, .53, .60, .15)
const HILL := Color(.35, .58, .53, .12)
const BUTTER := Color(.97, .71, .335, .21)

const FACE := Transform3D(Basis(Vector3.RIGHT, -.1745329252), Vector3(0, 1.90, 0))
const FLOOR := Transform3D(Basis(Vector3.RIGHT, -PI * .5), Vector3(MAT_CENTER.x, 0, MAT_CENTER.y))

const FINISH := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

varying vec3 prop_position;

void vertex() {
    prop_position = VERTEX;
}

float shadow_patch(vec2 p, vec2 center, vec2 size) {
    vec2 d = (p - center) / size;
    return exp(-dot(d, d) * 2.0);
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-4.0, 7.0, 4.0));
    float facing = dot(n, key);
    float lit = smoothstep(-.57, .88, facing);
    vec3 shade = mix(vec3(.61, .53, .50), vec3(1.055, 1.045, 1.012), lit);
    float gloss = COLOR.a;
    float half_lit = max(dot(n, normalize(key + normalize(VIEW))), 0.0);
    float highlight = pow(half_lit, mix(13.0, 56.0, gloss));
    float bounce = pow(1.0 - max(dot(n, normalize(VIEW)), 0.0), 3.0);
    vec3 color = COLOR.rgb * shade * UV.x;
    color += vec3(1.0, .87, .67) * gloss * (.30 * highlight + .075 * bounce);

    if (UV.y > .5) {
        vec2 p = prop_position.xz;
        vec2 grid = sin(p * vec2(422.0, 371.0));
        float thread = grid.x * grid.y;
        float detail = 1.0 - smoothstep(.37, 2.3, length(fwidth(p) * 360.0));
        float contact = .25 * shadow_patch(p, vec2(.16, -.05), vec2(1.78, .69));
        contact += .38 * shadow_patch(p, vec2(2.12, .67), vec2(.82, .80));
        contact += .32 * shadow_patch(p, vec2(-1.27, .77), vec2(.23, .23));
        contact += .32 * shadow_patch(p, vec2(1.27, .77), vec2(.23, .23));
        contact += .25 * shadow_patch(p, vec2(.17, -.73), vec2(.25, .19));
        color *= (1.0 - contact) * (1.0 + thread * .04 * detail);
    }

    ALBEDO = OUTPUT_IS_SRGB ? color : pow(max((color + .055) / 1.055, vec3(0.0)), vec3(2.4));
}
"""

var screen: Marker3D
var _selected := false
var _selection: MeshInstance3D
var _positions := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _finish := PackedVector2Array()
var _indices := PackedInt32Array()


func _ready() -> void:
    var material := ShaderMaterial.new()
    material.shader = Shader.new()
    material.shader.code = FINISH
    _mat()
    _cabinet()
    _stand()
    _headphones()
    _card_tray()
    _mount("Station", material)

    # The quad sits just below the black lip. Only its outer corners tuck under it.
    screen = Marker3D.new()
    screen.name = "Screen"
    screen.transform = _at(FACE, Vector3(0, 0, .221))
    add_child(screen)

    _border(FLOOR, [
        Vector4(4.643, 2.393, .327, .085), Vector4(4.643, 2.393, .327, .095),
        Vector4(4.570, 2.320, .290, .095), Vector4(4.570, 2.320, .290, .085),
    ], Color(.27, .68, .61, .26))
    _selection = _mount("Selection", material)
    _selection.visible = _selected


func set_selected(value: bool) -> void:
    _selected = value
    if _selection:
        _selection.visible = value


func _mat() -> void:
    _slab(_at(FLOOR, Vector3(0, 0, .023)), Vector3(MAT_SIZE.x, MAT_SIZE.y, .042),
        MAT_RADIUS, .013, EDGE, .91)
    _slab(_at(FLOOR, Vector3(0, 0, .052)), Vector3(MAT_SIZE.x, MAT_SIZE.y, .064),
        MAT_RADIUS, .025, CLOTH, 1., true)
    var edge := _rounded(MAT_SIZE - Vector2.ONE * .075, MAT_RADIUS - .0375)
    _tube(FLOOR, _loop_points(edge, .075), Vector2(.014, .016), THREAD, true)
    var piping := _rounded(MAT_SIZE - Vector2.ONE * .181, MAT_RADIUS - .09)
    _tube(FLOOR, _loop_points(piping, .081), Vector2(.013, .014), STITCH, true)
    var stitches := _rounded(MAT_SIZE - Vector2.ONE * .123, MAT_RADIUS - .0615)
    for i in stitches.size():
        var a := stitches[i]
        var b := stitches[(i + 1) % stitches.size()]
        var tangent := (b - a).normalized()
        var across := tangent.orthogonal() * .006
        var count := maxi(1, roundi(a.distance_to(b) / .088))
        for j in count:
            var point := a.lerp(b, (j + .53) / count)
            var along := tangent * minf(.018, a.distance_to(b) / count * .28)
            _ink(FLOOR, [point - along - across, point - along + across,
                point + along + across, point + along - across], .082, STITCH)


func _cabinet() -> void:
    _slab(_at(FACE, Vector3(0, 0, -.085)), Vector3(2.97, 1.86, .39), .215, .103, IVORY)
    _slab(_at(FACE, Vector3(0, 0, -.267)), Vector3(2.77, 1.68, .079), .18, .032, EDGE)
    # The rear shell leaves a dark join under the cream front frame.
    _border(FACE, [
        Vector4(2.97, 1.86, .17, .055), Vector4(3.085, 1.97, .202, .085),
        Vector4(3.09, 1.975, .205, .136), Vector4(3.057, 1.94, .181, .194),
        Vector4(2.981, 1.865, .151, .225), Vector4(2.841, 1.727, .112, .229),
        Vector4(2.768, 1.653, .087, .197), Vector4(2.762, 1.645, .085, .091),
    ], BONE)
    _slab(_at(FACE, Vector3(0, 0, .149)), Vector3(2.847, 1.726, .102), .121, .043, INK)
    _slab(_at(FACE, Vector3(0, 0, .192)), Vector3(2.570, 1.467, .026), .055, .011, RECESS)
    _border(FACE, [
        Vector4(2.738, 1.614, .082, .186), Vector4(2.731, 1.607, .078, .214),
        Vector4(2.682, 1.558, .069, .235), Vector4(2.534, 1.428, .048, .233),
        Vector4(2.521, 1.419, .044, .211), Vector4(2.521, 1.419, .044, .187),
    ], INK)
    for sign_x in [-1., 1.]:
        var top := _pose(FACE, Vector3(sign_x * 1.399, .868, .192), Basis(Vector3.BACK, -.13 * sign_x))
        _slab(top, Vector3(.284, .265, .232), .095, .061, BRONZE)
        _slab(_at(top, Vector3(0, 0, .071)), Vector3(.264, .245, .130), .094, .053, BRASS)
        _screw(_at(top, Vector3(0, 0, .141)), .069)
        _screw(_at(FACE, Vector3(sign_x * 1.382, -.829, .225)), .048)

    var rear := _pose(FACE, Vector3(0, -.04, -.308), Basis(Vector3.UP, PI))
    _slab(rear, Vector3(2.565, 1.465, .12), .158, .054, IVORY)
    _slab(_at(rear, Vector3(0, .19, .058)), Vector3(1.36, .53, .046), .105, .019, EDGE, .87)
    _slab(_at(rear, Vector3(0, .19, .074)), Vector3(1.30, .469, .038), .085, .016, STEEL)
    for i in 9:
        var x := float(i - 4) * .131
        _slab(_at(rear, Vector3(x, .19, .096)), Vector3(.055, .314, .024), .026, .008, RECESS)
    for side: float in [-1., 1.]:
        for h in [-.54, .55]:
            _screw(_at(rear, Vector3(side * 1.095, h, .066)), .047)
    _slab(_at(rear, Vector3(0, -.363, .060)), Vector3(.55, .235, .114), .056, .032, BRONZE)

    var marquee := _at(FACE, Vector3(0, 1.016, .190))
    _slab(_at(marquee, Vector3(0, -.052, -.056)), Vector3(.573, .378, .158), .095, .029, BRONZE)
    _badge(marquee, Vector2(.695, .422))
    _slab(_at(FACE, Vector3(1.026, -.861, .231)), Vector3(.172, .045, .023), .021, .008, EDGE)
    _slab(_at(FACE, Vector3(1.072, -.861, .245)), Vector3(.036, .016, .010), .007, .004, CARMINE)


func _stand() -> void:
    for s in [-1., 1.]:
        var socket := FACE * Vector3(s * 1.048, -.934, -.005)
        var toe := Vector3(s * 1.27, .167, .774)
        _leg(socket, toe, .056)
        _screw(_at(FACE, Vector3(s * 1.049, -.986, .129)), .057)
        _foot(toe, .247, .264)
    var heel := Vector3(.17, .162, -.726)
    _leg(FACE * Vector3(.115, -.355, -.493), heel, .061)
    _foot(heel, .243, .271)
    _rod(FACE * Vector3(-.04, -.61, -.352), Vector3(.155, .42, -.63), .030, BRONZE)


func _leg(top: Vector3, end: Vector3, radius: float) -> void:
    _rod(top, end, radius, STEEL)
    _rod(top + (top - end).normalized() * .071, top.lerp(end, .152), radius * 1.62, BRASS)
    _rod(top.lerp(end, .112), top.lerp(end, .172), radius * 1.2, BRONZE)
    _rod(top.lerp(end, .913), end, radius * 1.36, BRONZE)
    _rod(top.lerp(end, .93), top.lerp(end, .96), radius * 1.51, GOLD)


func _foot(center: Vector3, width: float, length: float) -> void:
    var upright := Transform3D(FLOOR.basis, center)
    _slab(_at(upright, Vector3(0, 0, -.043)), Vector3(width, length, .081), .065, .021, INK)
    _slab(_at(upright, Vector3(0, 0, .014)), Vector3(width, length, .126), .067, .031, BRASS)


func _headphones() -> void:
    var arc := PackedVector3Array()
    var lining := PackedVector3Array()
    var seam := PackedVector3Array()
    for i in 21:
        var t := i / 20.
        var a := lerpf(-.20, PI + .10, t)
        var p := Vector3(1.583 + cos(a) * .496, .443 + sin(a) * .509, lerpf(.006, -.306, t))
        var radial := Vector3(cos(a), sin(a), 0)
        arc.append(p)
        lining.append(p - radial * .053)
        seam.append(p + radial * .009 + Vector3(0, 0, .093))
    _tube(FACE, arc, Vector2(.098, .043), LEATHER)
    _tube(FACE, lining, Vector2(.078, .031), LINING)
    _tube(FACE, seam, Vector2(.008, .008), EDGE)

    _slab(_pose(FACE, Vector3(1.45, .563, -.22), Basis(Vector3.UP, .4)),
        Vector3(.229, .176, .227), .055, .037, BRONZE)
    for i in [0, arc.size() - 1]:
        var start := FACE * arc[i]
        var end := FACE * (arc[i] + Vector3(-.051, -.270, .084))
        _rod(start, end, .044, BRASS)
        _rod(start, start.lerp(end, .36), .063, LEATHER)
        _rod(start.lerp(end, .77), end, .060, BRONZE)

    var inner := _pose(FACE, Vector3(1.398, .022, -.233), Basis(Vector3.UP, .83))
    _earcup(inner, false)
    var outer := _pose(FACE, Vector3(1.990, -.024, .119),
        Basis(Vector3.UP, .56) * Basis(Vector3.BACK, -.13))
    _earcup(outer, true)
    var cable := Curve3D.new()
    cable.bake_interval = .027
    cable.add_point(Vector3(1.900, -.277, .061), Vector3.ZERO, Vector3(-.017, -.103, -.012))
    cable.add_point(Vector3(1.725, -.481, -.079),
        Vector3(.089, 0, .093), Vector3(-.089, 0, -.093))
    cable.add_point(Vector3(1.449, -.399, -.255), Vector3(.118, -.008, .044))
    _tube(FACE, cable.get_baked_points(), Vector2(.014, .014), LEATHER)


func _earcup(frame: Transform3D, decorated: bool) -> void:
    _slab(_at(frame, Vector3(0, 0, -.081)), Vector3(.507, .563, .176), .248, .061, LINING)
    var pad := _pose(frame, Vector3(0, 0, -.169), Basis(Vector3.UP, PI))
    _border(pad, [
        Vector4(.443, .497, .215, -.022), Vector4(.457, .514, .225, .002),
        Vector4(.419, .482, .207, .026), Vector4(.341, .390, .162, .031),
        Vector4(.278, .329, .135, .011), Vector4(.277, .325, .135, -.021),
    ], Color(.205, .133, .119, .22))
    _slab(frame, Vector3(.527, .578, .199), .259, .059, LEATHER)
    _border(frame, [
        Vector4(.506, .555, .251, .035), Vector4(.521, .574, .257, .078),
        Vector4(.483, .527, .238, .141), Vector4(.440, .485, .217, .155),
        Vector4(.414, .458, .204, .126), Vector4(.445, .487, .220, .049),
    ], IVORY)
    _slab(_at(frame, Vector3(0, 0, .132)), Vector3(.451, .494, .089), .222, .033, CARMINE)
    _slab(_at(frame, Vector3(0, 0, .159)), Vector3(.415, .457, .086), .204, .033, RED)
    if decorated:
        _glyph(_at(frame, Vector3(.009, -.005, .204)), Vector2(.182, .224))


func _card_tray() -> void:
    var tray := Transform3D(Basis.IDENTITY, Vector3(2.098, 0, .68))
    var bottom := _pose(tray, Vector3(0, .143, 0), FLOOR.basis)
    _slab(bottom, Vector3(1.138, 1.063, .126), .127, .040, BRONZE)
    _slab(_at(bottom, Vector3(0, 0, .038)), Vector3(1.159, 1.070, .124), .120, .04, IVORY)
    _slab(_at(tray, Vector3(0, .329, -.419)), Vector3(1.099, .354, .162), .074, .052, EDGE)
    _slab(_at(tray, Vector3(0, .279, .451)), Vector3(1.121, .310, .181), .073, .053, IVORY)
    _badge(_at(tray, Vector3(0, .268, .548)), Vector2(.351, .201))
    for s in [-1., 1.]:
        var side := _pose(tray, Vector3(s * .526, .266, .02), Basis(Vector3.UP, PI * .5 * s))
        _slab(side, Vector3(.901, .220, .122), .044, .030, IVORY)
        var rail_a := tray * Vector3(s * .539, .356, .407)
        var rail_b := tray * Vector3(s * .539, .555, -.383)
        _rod(rail_a, rail_b, .037, BRASS)
        _rod(rail_b, tray * Vector3(s * .539, .208, -.402), .040, BRONZE)
        _screw(_at(tray, Vector3(s * .440, .294, .539)), .033)
    for i in [2, 1, 0]:
        var card := _pose(tray, Vector3([.018, -.028, .008][i], .564 + .155 * i, .235 - .238 * i),
            Basis(Vector3.RIGHT, -.4538) * Basis(Vector3.BACK, [-.054, .057, -.018][i]))
        _card(card, i)


func _card(frame: Transform3D, art: int) -> void:
    _slab(frame, Vector3(.896, .645, .055), .079, .019, [BONE, IVORY, EDGE][art])
    _slab(_at(frame, Vector3(0, .035, .028)), Vector3(.798, .486, .020), .044, .008,
        [BLUE, BLUE, NAVY][art])
    match art:
        0:
            _ink(frame, [Vector2(-.376, -.056), Vector2(-.232, .024), Vector2(-.131, -.037),
                Vector2(.061, .032), Vector2(.169, -.007), Vector2(.351, .066),
                Vector2(.376, .052), Vector2(.376, -.158), Vector2(-.376, -.158)], .039, HILL)
            _ink(frame, [Vector2(-.016, -.173), Vector2(.018, .083), Vector2(.035, .083),
                Vector2(.031, -.173)], .040, CREAM)
            var hub := Vector2(.027, .108)
            for i in 3:
                var blade := Vector2.from_angle(PI * .5 + TAU * i / 3.)
                var tip := hub + blade * .147
                _ink(frame, [hub - blade.orthogonal() * .011, hub + blade.orthogonal() * .013,
                    tip + blade.orthogonal() * .021, tip], .041, CREAM)
            _slab(_at(frame, Vector3(hub.x, hub.y, .042)), Vector3(.036, .036, .008), .017, .003, BUTTER)
        1:
            _ink(frame, [Vector2(-.376, -.077), Vector2(.376, -.077), Vector2(.376, -.161),
                Vector2(-.376, -.161)], .039, WATER)
            _ink(frame, [Vector2(-.239, -.11), Vector2(.217, -.11), Vector2(.147, -.15),
                Vector2(-.177, -.15)], .041, LEATHER)
            _ink(frame, [Vector2(-.032, .247), Vector2(-.032, -.092), Vector2(-.258, -.092)], .041, CREAM)
            _ink(frame, [Vector2(-.015, .209), Vector2(.193, -.092), Vector2(-.015, -.092)], .041, BUTTER)
        2:
            for n in 3:
                var y := .044 + .084 * n
                _ink(frame, [Vector2(-.338, y), Vector2(.338, y), Vector2(.338, y + .005),
                    Vector2(-.338, y + .005)], .039, BLUE)
            var gear := PackedVector2Array()
            for i in 40:
                var r := .105 if i % 4 in [0, 3] else .130
                gear.append(Vector2(.026, .115) + Vector2.from_angle(TAU * i / 40.) * r)
            _ink(frame, gear, .040, BUTTER)
            _slab(_at(frame, Vector3(.026, .115, .044)), Vector3(.111, .111, .009), .054, .003, BRONZE)
            _slab(_at(frame, Vector3(.026, .115, .048)), Vector3(.061, .061, .008), .030, .003, NAVY)


func _badge(frame: Transform3D, size: Vector2) -> void:
    var scale := size.y / .422
    _slab(frame, Vector3(size.x, size.y, .160 * scale), size.y * .255, .042 * scale, CARMINE)
    _slab(_at(frame, Vector3(0, 0, .050 * scale)),
        Vector3(size.x * .970, size.y * .94, .135 * scale), size.y * .209, .043 * scale, RED)
    _glyph(_at(frame, Vector3(.013 * scale, 0, .119 * scale)), Vector2(.226, .253) * scale)


func _glyph(frame: Transform3D, size: Vector2) -> void:
    var points := PackedVector2Array([Vector2(-.44, -.5) * size, Vector2(.56, 0) * size,
        Vector2(-.44, .5) * size])
    var contour := PackedVector2Array()
    for i in points.size():
        var p := points[i]
        var a := p.lerp(points[(i + 2) % 3], .19)
        var b := p.lerp(points[(i + 1) % 3], .19)
        for j in 5:
            var t := j * .25
            contour.append(a.lerp(p, t).lerp(p.lerp(b, t), t))
    _loft(frame, [_loop_points(contour, -.002),
        _loop_points(contour, size.y * .072)], CREAM, 1., false, true)


func _screw(frame: Transform3D, radius: float) -> void:
    _slab(frame, Vector3(radius * 2.40, radius * 2.40, radius * .43),
        radius * 1.18, radius * .16, BRONZE)
    _slab(_at(frame, Vector3(0, 0, radius * .24)), Vector3(radius * 1.94, radius * 1.94, radius * .55),
        radius * .95, radius * .22, GOLD)
    var slot := _pose(frame, Vector3(0, 0, radius * .513), Basis(Vector3.BACK, -.40))
    _slab(slot, Vector3(radius * 1.04, radius * .19, radius * .057),
        radius * .084, radius * .021, BRONZE)


func _at(frame: Transform3D, point: Vector3) -> Transform3D:
    return Transform3D(frame.basis, frame * point)


func _pose(frame: Transform3D, point: Vector3, rotation_basis: Basis) -> Transform3D:
    return frame * Transform3D(rotation_basis, point)


func _rounded(size: Vector2, radius: float, steps := 6) -> PackedVector2Array:
    var points := PackedVector2Array()
    var r := clampf(radius, .001, minf(size.x, size.y) * .5 - .0004)
    var span := size * .5 - Vector2.ONE * r
    for quadrant in 4:
        var middle := Vector2.from_angle((quadrant + .5) * PI * .5).sign() * span
        for i in steps + 1:
            var angle := (quadrant + float(i) / steps) * PI * .5
            points.append(middle + Vector2.from_angle(angle) * r)
    return points


func _loop_points(contour: PackedVector2Array, depth: float) -> PackedVector3Array:
    var points := PackedVector3Array()
    for p in contour:
        points.append(Vector3(p.x, p.y, depth))
    return points


func _slab(frame: Transform3D, size: Vector3, radius: float, bevel: float, paint: Color,
        shade := 1., cloth := false) -> void:
    var profile: Array[PackedVector3Array] = []
    var outline := Vector2(size.x, size.y)
    var edge := minf(bevel, size.z * .46)
    var corner_steps := clampi(3 + int(radius * 18.), 3, 6)
    var bevel_steps := 3 if bevel > .033 else 2
    for side: float in [-1., 1.]:
        for i in bevel_steps + 1:
            var step := i if side < 0. else bevel_steps - i
            var angle := float(step) / bevel_steps * PI * .5
            var inset := edge * (1. - sin(angle))
            var z := side * (size.z * .5 - edge * (1. - cos(angle)))
            profile.append(_loop_points(_rounded(outline - 2. * Vector2.ONE * inset,
                radius - inset, corner_steps), z))
    _loft(frame, profile, paint, shade, cloth, true)


func _border(frame: Transform3D, sections: Array[Vector4], paint: Color) -> void:
    var profile: Array[PackedVector3Array] = []
    for section in sections:
        profile.append(_loop_points(_rounded(Vector2(section.x, section.y), section.z), section.w))
    _loft(frame, profile, paint, 1., false, false, true)


func _rod(a: Vector3, b: Vector3, radius: float, paint: Color) -> void:
    var axis := b - a
    var span := axis.length() * .5
    var bevel := minf(radius * .3, span * .45)
    var frame := Transform3D(Basis(Quaternion(Vector3.BACK, axis.normalized())), (a + b) * .5)
    var profile: Array[PackedVector3Array] = []
    for z in [-span, bevel - span, span - bevel, span]:
        var ring := PackedVector3Array()
        var r := radius - bevel if absf(z) == span else radius
        for i in 12:
            ring.append(Vector3(r * cos(TAU * i / 12.), r * sin(TAU * i / 12.), z))
        profile.append(ring)
    _loft(frame, profile, paint, 1., false, true)


func _tube(frame: Transform3D, path: PackedVector3Array, radius: Vector2, paint: Color,
        closed := false) -> void:
    var profile: Array[PackedVector3Array] = []
    var count := path.size()
    for i in count:
        var previous := (i + count - 1) % count if closed else maxi(0, i - 1)
        var following := (i + 1) % count if closed else mini(count - 1, i + 1)
        var axis := (path[following] - path[previous]).normalized()
        var front := Vector3.BACK.slide(axis).normalized()
        var side := axis.cross(front)
        var ring := PackedVector3Array()
        for j in 10:
            var angle := TAU * j / 10.
            ring.append(path[i] + front * (radius.x * cos(angle)) + side * (radius.y * sin(angle)))
        profile.append(ring)
    _loft(frame, profile, paint, 1., false, not closed, closed)


func _loft(frame: Transform3D, profile: Array[PackedVector3Array], paint: Color, shade: float,
        cloth: bool, caps: bool, closed := false) -> void:
    # Each ring winds counterclockwise when seen along the extrusion's +Z.
    # Adjacent sections supply the smooth normal across each rounded edge.
    var start := _positions.size()
    var rings := profile.size()
    var sides := profile[0].size()
    var finish := Vector2(shade, 1. if cloth else 0.)
    for i in rings:
        var current := profile[i]
        var previous := profile[(i + rings - 1) % rings if closed else maxi(0, i - 1)]
        var following := profile[(i + 1) % rings if closed else mini(rings - 1, i + 1)]
        for j in sides:
            var k := (j + 1) % sides
            var around := current[k] - current[(j + sides - 1) % sides]
            var normal := around.cross(following[j] - previous[j]).normalized()
            _vertex(frame, current[j], normal, paint, finish)
            if closed or i + 1 < rings:
                var a := start + i * sides
                var b := start + ((i + 1) % rings) * sides
                _triangle(a + j, b + j, a + k)
                _triangle(a + k, b + j, b + k)
    if caps:
        _cap(frame, profile[0], false, paint, finish)
        _cap(frame, profile[rings - 1], true, paint, finish)


func _cap(frame: Transform3D, ring: PackedVector3Array, front: bool, paint: Color, finish: Vector2) -> void:
    var start := _positions.size()
    var normal := (ring[1] - ring[0]).cross(ring[ring.size() >> 1] - ring[0]).normalized()
    if not front:
        normal = -normal
    for p in ring:
        _vertex(frame, p, normal, paint, finish)
    for i in range(2, ring.size()):
        if front:
            _triangle(start, start + i, start + i - 1)
        else:
            _triangle(start, start + i - 1, start + i)


func _ink(frame: Transform3D, shape: PackedVector2Array, depth: float, paint: Color) -> void:
    var start := _positions.size()
    var triangles := Geometry2D.triangulate_polygon(shape)
    for p in shape:
        _vertex(frame, Vector3(p.x, p.y, depth), Vector3.BACK, paint, Vector2(1, 0))
    for i in range(0, triangles.size(), 3):
        var a := triangles[i]
        var b := triangles[i + 1]
        var c := triangles[i + 2]
        if (shape[b] - shape[a]).cross(shape[c] - shape[a]) > 0.:
            _triangle(start + a, start + c, start + b)
        else:
            _triangle(start + a, start + b, start + c)


func _vertex(frame: Transform3D, point: Vector3, normal: Vector3, paint: Color, finish: Vector2) -> void:
    _positions.append(frame * point)
    _normals.append(frame.basis * normal)
    _colors.append(paint)
    _finish.append(finish)


func _triangle(a: int, b: int, c: int) -> void:
    _indices.append(a)
    _indices.append(b)
    _indices.append(c)


func _mount(title: String, material: Material) -> MeshInstance3D:
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = _positions
    arrays[Mesh.ARRAY_NORMAL] = _normals
    arrays[Mesh.ARRAY_COLOR] = _colors
    arrays[Mesh.ARRAY_TEX_UV] = _finish
    arrays[Mesh.ARRAY_INDEX] = _indices
    var batch := ArrayMesh.new()
    batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    _positions = PackedVector3Array()
    _normals = PackedVector3Array()
    _colors = PackedColorArray()
    _finish = PackedVector2Array()
    _indices = PackedInt32Array()
    var model := MeshInstance3D.new()
    model.name = title
    model.mesh = batch
    model.material_override = material
    model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(model)
    return model
