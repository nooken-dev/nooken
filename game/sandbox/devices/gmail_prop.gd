extends "res://sandbox/devices/youtube_prop.gd"
## An arched mail receiver and writing tray on one stone base. Reuses the
## station's mesh batch, material palette and selection API.

const GRIPS := [
    AABB(Vector3(-2.025, .081, -.79), Vector3(3.39, 2.572, 1.619)),
    AABB(Vector3(-1.91, 2.43, -.77), Vector3(3.12, .63, 1.40)),
    AABB(Vector3(.78, 2.62, .27), Vector3(.59, .78, .40)),
    AABB(Vector3(1.26, 1.30, -.29), Vector3(.17, .39, .43)),
    AABB(Vector3(-1.19, .65, .66), Vector3(1.72, .34, .48)),
    AABB(Vector3(1.26, .081, -.06), Vector3(1.48, 1.159, 1.44)),
    AABB(Vector3(1.96, 1.19, .15), Vector3(.66, .65, .83)),
]

const MAIL_FACE := Transform3D(Basis(Vector3.RIGHT, -.13962634), Vector3(-.337, 1.804, .24))
const CASE := Color(.335, .252, .212, .50)
const CASE_END := Color(.455, .335, .254, .50)
const STONE := Color(.80, .717, .630, .05)
const MORTAR := Color(.65, .550, .463, .10)
const ENAMEL_BLUE := Color(.196, .387, .570, .57)
const SLOT_BLUE := Color(.18, .52, .78, .46)
const SLOT_LIGHT := Color(.56, .85, .98, .26)
const LAMP := Color(1., .84, .46, .09)
const PAPER_LINE := Color(.69, .55, .44, .06)

const MAIL_FINISH := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

varying vec3 prop_position;

void vertex() {
    prop_position = VERTEX;
}

float cover(vec2 p, vec2 center, vec2 extent) {
    vec2 d = (p - center) / extent;
    return exp(-dot(d, d) * 2.0);
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-4.0, 7.0, 4.0));
    vec3 viewer = normalize(VIEW);
    float lit = smoothstep(-.64, .85, dot(n, key));
    vec3 shade = mix(vec3(.65, .57, .55), vec3(1.06, 1.04, 1.005), lit);
    float gloss = COLOR.a;
    float highlight = pow(max(dot(n, normalize(key + viewer)), 0.0), mix(15.0, 60.0, gloss));
    float rim = pow(1.0 - max(dot(n, viewer), 0.0), 3.0);
    vec3 color = COLOR.rgb * shade * UV.x;
    color += vec3(1.0, .88, .66) * gloss * (.29 * highlight + .067 * rim);

    if (UV.y > .5) {
        vec2 p = prop_position.xz;
        float row = floor((p.y + .18) / .48);
        vec2 joints = vec2(p.x + mod(row, 2.0) * .42, p.y + .18);
        joints += .017 * sin(p.yx * 9.3) + .007 * sin(p.yx * 21.0);
        vec2 cells = joints / vec2(.84, .48);
        vec2 edge = abs(fract(cells + .5) - .5) * vec2(.84, .48);
        float seam = 1.0 - smoothstep(.006, .027 + fwidth(p.x) * .35, min(edge.x, edge.y));
        float variation = sin(dot(floor(cells), vec2(11.1, 21.3)));
        float irregularity = sin(p.x * 18.0 + sin(p.y * 16.0)) * sin(p.y * 17.0 - p.x * 5.0);
        float under = .30 * cover(p, vec2(-.35, .03), vec2(2.04, 1.07));
        under += .33 * cover(p, vec2(2.0, .61), vec2(.91, .80));
        color *= (1.0 - under) * (1.0 - .095 * seam + .028 * variation + .024 * irregularity);
    }

    ALBEDO = OUTPUT_IS_SRGB ? color : pow(max((color + .055) / 1.055, vec3(0.0)), vec3(2.4));
}
"""


func _ready() -> void:
    var material := ShaderMaterial.new()
    material.shader = Shader.new()
    material.shader.code = MAIL_FINISH
    _paving()
    _receiver()
    _mail_slot()
    _mail_flag()
    _writing_tray()
    _mount("Station", material)

    screen = Marker3D.new()
    screen.name = "Screen"
    screen.transform = _at(MAIL_FACE, Vector3(0, 0, .353))
    add_child(screen)

    _border(FLOOR, [
        Vector4(4.728, 2.478, .369, .083), Vector4(4.728, 2.478, .369, .102),
        Vector4(4.665, 2.415, .337, .102), Vector4(4.665, 2.415, .337, .083),
    ], Color(.28, .68, .63, .30))
    _selection = _mount("Selection", material)
    _selection.visible = _selected


func _paving() -> void:
    _slab(_at(FLOOR, Vector3(0, 0, .026)), Vector3(MAT_SIZE.x, MAT_SIZE.y, .049),
        MAT_RADIUS, .018, MORTAR)
    _slab(_at(FLOOR, Vector3(0, 0, .052)), Vector3(MAT_SIZE.x, MAT_SIZE.y, .064),
        MAT_RADIUS, .025, STONE, 1., true)
    var bead := _rounded(MAT_SIZE - Vector2.ONE * .107, MAT_RADIUS - .0535)
    _tube(FLOOR, _loop_points(bead, .076), Vector2(.012, .012), BONE, true)


func _receiver() -> void:
    var plinth := Transform3D(FLOOR.basis, Vector3(MAIL_FACE.origin.x, .181, .057))
    _slab(plinth, Vector3(3.278, 1.514, .191), .211, .039, INK)
    _slab(_at(plinth, Vector3(0, 0, .126)), Vector3(3.211, 1.446, .227), .176, .063, CASE)
    _slab(_at(plinth, Vector3(0, 0, .264)), Vector3(3.260, 1.499, .091), .173, .032, BRASS)

    # The roof rises above the rectangular face and continues as a single curve.
    _arch_loft([
        Vector2(.099, -.868), Vector2(.038, -.838), Vector2(.006, -.758),
        Vector2(0, -.671), Vector2(0, .182), Vector2(.056, .236),
    ], CASE)
    _arch_loft([
        Vector2(.006, .068), Vector2(-.018, .125), Vector2(-.019, .222),
        Vector2(.002, .290), Vector2(.064, .319), Vector2(.079, .252),
    ], BRASS, true)
    _arch_loft([
        Vector2(.042, .154), Vector2(.030, .219), Vector2(.048, .296), Vector2(.112, .333),
    ], BONE)
    _arch_loft([
        Vector2(.024, -.838), Vector2(-.012, -.789), Vector2(-.016, -.725),
        Vector2(.029, -.681), Vector2(.057, -.717), Vector2(.068, -.786),
    ], EDGE, true)

    _slab(_at(MAIL_FACE, Vector3(0, 0, .315)), Vector3(2.770, 1.652, .056), .111, .024, RECESS)
    _border(MAIL_FACE, [
        Vector4(2.773, 1.651, .114, .320), Vector4(2.754, 1.628, .105, .359),
        Vector4(2.675, 1.545, .079, .367), Vector4(2.530, 1.423, .046, .366),
        Vector4(2.521, 1.418, .042, .341), Vector4(2.521, 1.418, .042, .322),
    ], INK)
    for side: float in [-1., 1.]:
        for height: float in [-1.079, .619]:
            _screw(_at(MAIL_FACE, Vector3(side * 1.449, height, .337)), .049)
    var seal := _at(MAIL_FACE, Vector3(0, .983, .343))
    _slab(seal, Vector3(.444, .266, .073), .056, .024, EDGE)
    _slab(_at(seal, Vector3(0, 0, .039)), Vector3(.402, .225, .050), .049, .018, ENAMEL_BLUE)
    _letter_symbol(_at(seal, Vector3(0, 0, .066)), Vector2(.240, .130), CREAM, ENAMEL_BLUE)

    var rear := _pose(MAIL_FACE, Vector3(0, -.283, -.880), Basis(Vector3.UP, PI))
    _slab(rear, Vector3(2.65, 1.392, .097), .172, .042, CASE_END)
    _slab(_at(rear, Vector3(0, .172, .051)), Vector3(1.236, .333, .034), .073, .012, STEEL)
    for i in 7:
        _slab(_at(rear, Vector3((i - 3) * .149, .172, .070)),
            Vector3(.070, .202, .026), .032, .011, RECESS)
    _rod(rear * Vector3(-.348, -.269, .088), rear * Vector3(.348, -.269, .088), .044, BRASS)
    for side: float in [-1., 1.]:
        _screw(_at(rear, Vector3(side * 1.149, .464, .055)), .042)
        _screw(_at(rear, Vector3(side * 1.149, -.457, .055)), .042)

    var side_lens := _pose(MAIL_FACE, Vector3(1.665, -.280, -.365), Basis(Vector3.UP, PI * .5))
    _slab(side_lens, Vector3(.282, .313, .085), .065, .024, BRASS)
    _slab(_at(side_lens, Vector3(0, 0, .050)), Vector3(.209, .237, .056), .054, .020, ENAMEL_BLUE)
    _letter_symbol(_at(side_lens, Vector3(0, 0, .081)), Vector2(.123, .078), SLOT_LIGHT, ENAMEL_BLUE)


func _arch(inset: float) -> PackedVector2Array:
    var outline := PackedVector2Array()
    var half := 1.661 - inset
    var spring := .565
    var peak := .628 - inset
    var bottom := -1.270 + inset
    var fillet := .165 - inset * .55
    for i in 17:
        var angle := PI * i / 16.
        outline.append(Vector2(half * cos(angle), spring + peak * sin(angle)))
    for side in 2:
        var corner := Vector2((-1. if side == 0 else 1.) * (half - fillet), bottom + fillet)
        for i in 5:
            var angle := PI + (side + i * .25) * PI * .5
            outline.append(corner + fillet * Vector2.from_angle(angle))
    return outline


func _arch_loft(rows: Array[Vector2], paint: Color, closed := false) -> void:
    var profile: Array[PackedVector3Array] = []
    for row in rows:
        profile.append(_loop_points(_arch(row.x), row.y))
    _loft(MAIL_FACE, profile, paint, 1., false, not closed, closed)


func _mail_slot() -> void:
    var slot := _at(MAIL_FACE, Vector3(0, -1.024, .343))
    _slab(slot, Vector3(1.736, .284, .108), .089, .033, BRONZE)
    _border(slot, [
        Vector4(1.704, .268, .079, .015), Vector4(1.688, .253, .073, .082),
        Vector4(1.612, .206, .059, .101), Vector4(1.482, .141, .051, .093),
        Vector4(1.443, .116, .043, .063), Vector4(1.522, .164, .047, .030),
    ], GOLD)
    _slab(_at(slot, Vector3(0, 0, .059)), Vector3(1.532, .156, .064), .055, .017, NAVY)
    _slab(_at(slot, Vector3(0, .008, .090)), Vector3(1.358, .090, .033), .037, .014, SLOT_BLUE)
    _slab(_at(slot, Vector3(0, .028, .106)), Vector3(1.295, .030, .014), .014, .006, SLOT_LIGHT)
    var envelope := _pose(slot, Vector3(.043, -.044, .216),
        Basis(Vector3.RIGHT, -1.215) * Basis(Vector3.BACK, -.045))
    _slab(envelope, Vector3(1.163, .296, .033), .037, .012, SLOT_LIGHT)
    _slab(_at(envelope, Vector3(0, -.009, .017)), Vector3(1.093, .231, .021), .025, .008, CREAM)
    _letter_symbol(_at(envelope, Vector3(0, -.008, .028)), Vector2(.966, .179), CREAM, PAPER_LINE)


func _mail_flag() -> void:
    var flag := _pose(MAIL_FACE, Vector3(1.222, .829, .288), Basis(Vector3.BACK, -.098))
    _slab(flag, Vector3(.181, .224, .146), .054, .038, BRASS)
    _screw(_at(flag, Vector3(0, 0, .086)), .052)
    _slab(_at(flag, Vector3(.004, .326, .010)), Vector3(.096, .625, .073), .043, .019, RED)
    _slab(_at(flag, Vector3(.171, .591, .013)), Vector3(.436, .237, .101), .047, .032, CARMINE)
    _slab(_at(flag, Vector3(.174, .594, .044)), Vector3(.424, .226, .080), .048, .026, RED)


func _writing_tray() -> void:
    var tray := Transform3D(Basis.IDENTITY, Vector3(1.997, 0, .573))
    var foot := _pose(tray, Vector3(0, .173, .071), FLOOR.basis)
    _slab(foot, Vector3(1.410, 1.239, .185), .146, .052, CASE)
    _slab(_at(foot, Vector3(0, 0, .102)), Vector3(1.428, 1.245, .138), .144, .043, BRONZE)
    _slab(_at(foot, Vector3(0, 0, .174)), Vector3(1.459, 1.271, .118), .159, .046, IVORY)
    _rod(Vector3(1.232, .326, .314), Vector3(1.428, .326, .314), .066, BRONZE)
    var fascia := _at(tray, Vector3(0, .248, .700))
    _slab(fascia, Vector3(.706, .165, .054), .041, .018, EDGE)
    _slab(_at(fascia, Vector3(0, 0, .028)), Vector3(.655, .136, .035), .035, .012, CASE)
    _rod(fascia * Vector3(-.143, -.008, .061), fascia * Vector3(.143, -.008, .061), .028, GOLD)

    var papers := _pose(tray, Vector3(-.141, .707, .080), Basis(Vector3.RIGHT, -.573))
    _slab(papers, Vector3(.986, .736, .143), .084, .042, CASE)
    _slab(_at(papers, Vector3(0, 0, .074)), Vector3(.967, .705, .043), .079, .017, BRONZE)
    _slab(_at(papers, Vector3(0, -.018, .100)), Vector3(.877, .652, .046), .070, .018, CARMINE)
    var under := _pose(papers, Vector3(-.045, .038, .126), Basis(Vector3.BACK, .115))
    _slab(under, Vector3(.748, .541, .029), .034, .010, IVORY)
    _slab(_at(under, Vector3(-.224, .244, .013)), Vector3(.185, .088, .032), .017, .010, RED)
    var top := _pose(papers, Vector3(.017, -.017, .145), Basis(Vector3.BACK, -.041))
    _slab(top, Vector3(.739, .534, .029), .033, .012, CREAM)
    _slab(_at(top, Vector3(.212, .242, .016)), Vector3(.160, .097, .026), .017, .010, ENAMEL_BLUE)
    for i in 3:
        var y := .100 - i * .113
        _slab(_at(top, Vector3(-.217, y, .016)), Vector3(.058, .058, .014), .011, .004, PAPER_LINE)
        _slab(_at(top, Vector3(-.217, y, .025)), Vector3(.034, .034, .008), .005, .003, CREAM)
        _slab(_at(top, Vector3(.058 - i * .035, y, .016)),
            Vector3(.397 - .070 * i, .028, .011), .013, .004, PAPER_LINE)
    _rod(papers * Vector3(-.352, -.296, .157), papers * Vector3(.352, -.296, .157), .026, BRASS)
    _lamp(tray)


func _lamp(tray: Transform3D) -> void:
    var base := _pose(tray, Vector3(.510, .422, -.262), FLOOR.basis)
    _slab(base, Vector3(.284, .298, .115), .137, .042, BRONZE)
    _slab(_at(base, Vector3(0, 0, .054)), Vector3(.214, .214, .092), .105, .028, GOLD)
    var neck := Curve3D.new()
    neck.bake_interval = .053
    neck.add_point(Vector3(.510, .467, -.262), Vector3.ZERO, Vector3(0, .320, 0))
    neck.add_point(Vector3(.515, 1.210, -.252), Vector3(0, -.260, -.013), Vector3(0, .256, .022))
    neck.add_point(Vector3(.417, 1.554, -.080), Vector3(.081, -.033, -.104), Vector3(-.115, .058, .130))
    neck.add_point(Vector3(.173, 1.605, .154), Vector3(.081, .072, -.139))
    _tube(tray, neck.get_baked_points(), Vector2(.037, .037), BRASS)
    _rod(tray * Vector3(.510, .457, -.263), tray * Vector3(.511, .643, -.260), .061, BRONZE)
    _rod(tray * Vector3(.513, 1.167, -.255), tray * Vector3(.515, 1.250, -.246), .053, GOLD)
    var shade := _pose(tray, Vector3(.169, 1.512, .173),
        Basis(Vector3.RIGHT, PI * .46) * Basis(Vector3.UP, .26))
    var profile: Array[PackedVector3Array] = []
    # Flared spun metal with a separate rolled brass edge and warm inner diffuser.
    for row: Vector2 in [Vector2(.068, -.149), Vector2(.113, -.112), Vector2(.149, -.066),
            Vector2(.188, -.017), Vector2(.194, .012), Vector2(.184, .027)]:
        profile.append(_loop_points(_oval(Vector2(row.x, row.x * .96)), row.y))
    _loft(shade, profile, ENAMEL_BLUE, 1., false, true)
    _slab(_at(shade, Vector3(0, 0, .017)), Vector3(.397, .377, .038), .187, .012, GOLD)
    _slab(_at(shade, Vector3(0, 0, .036)), Vector3(.331, .313, .028), .152, .010, LAMP)


func _oval(radii: Vector2) -> PackedVector2Array:
    var contour := PackedVector2Array()
    for i in 22:
        contour.append(Vector2.from_angle(TAU * i / 22.) * radii)
    return contour


func _letter_symbol(frame: Transform3D, extent: Vector2, paper: Color, seam: Color) -> void:
    _slab(frame, Vector3(extent.x, extent.y, .011), extent.y * .16, .003, paper)
    var half := extent * .5
    var flap := -half.y * .13
    _ink(frame, [Vector2(-half.x * .87, half.y * .70), Vector2(-half.x * .94, half.y * .49),
        Vector2(0, flap - extent.y * .12), Vector2(half.x * .94, half.y * .49),
        Vector2(half.x * .87, half.y * .70), Vector2(0, flap)], .006, seam)
