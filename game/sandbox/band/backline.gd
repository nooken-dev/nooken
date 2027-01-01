extends RefCounted
## The kit and microphone stand stay visible during projection.
## The physical stage hardware and grounding shadows are separate batches.

const Art := preload("res://sandbox/band/mesh.gd")
const INK := Color("#272333")
const STEEL := Color("#a4a0ad")
const BRASS := Color("#eab65d")
const LINEN := Color("#f1d9b0")
const WOOD := Color("#a66d4f")
const CYMBAL_LEFT := Vector3(-.72, 1.12, .47)
const CYMBAL_RIGHT := Vector3(.78, 1.02, .39)
const MIC_HAND := Vector3(-.244, 1.568, .307)
const SNARE := Vector3(.47, .71, .59)
const TOM := Vector3(-.24, .795, .61)

var cymbal_left: Node3D
var cymbal_right: Node3D
var _art: Art
var _floor_hardware: Array[MeshInstance3D]


func _init(art: Art) -> void:
    _art = art


func set_hologram(enabled: bool) -> void:
    _art.set_hologram(enabled)
    for prop in _floor_hardware:
        prop.visible = not enabled


func kit(parent: Node3D) -> void:
    # The rear riser lifts the stool and the back of the kit by a few centimeters.
    _art.box(Vector3(0, .043, .095), Vector3(1.87, .086, 1.23), Color("#483746"))
    _art.box(Vector3(0, .091, .095), Vector3(1.80, .022, 1.18), Color("#6b535e"))
    _art.box(Vector3(0, .054, .720), Vector3(1.78, .022, .013), Color("#b8815d"))
    for x in [-.61, .0, .61]:
        _art.box(Vector3(x, .103, .095), Vector3(.011, .004, 1.13), Color("#41364a"))
    _floor_hardware.append(_art.attach(parent, "Riser"))
    _art.tube(Vector3(0, .11, -.173), Vector3(0, .53, -.173), .031, INK)
    _art.ball(Vector3(0, .556, -.173), Vector3(.43, .09, .31), INK)
    _drum(Vector3(.01, .377, .78), Vector3.BACK, .33, .42, Color("#5b6560"))
    _art.profile(PackedVector2Array([
        Vector2(-.07, .050), Vector2(.07, .050), Vector2(.014, -.015),
        Vector2(.073, -.015), Vector2(-.045, -.117), Vector2(-.015, -.034),
        Vector2(-.071, -.034),
    ]), Vector3(.01, .38, 1.011), .006, Color("#433343"), false)
    _art.tube(Vector3(-.242, .255, .85), Vector3(-.423, .025, .93), .019, STEEL)
    _art.tube(Vector3(.294, .255, .85), Vector3(.435, .025, .93), .019, STEEL)
    var left_axis := Vector3(0, .87, -.50).normalized()
    var right_axis := Vector3(.10, .92, -.38).normalized()
    _drum(TOM - left_axis * .073, left_axis, .186, .123, Color("#6d7a59"))
    _drum(Vector3(.155, .764, .61) - right_axis * .08, right_axis, .169, .133, Color("#8d835a"))
    _drum(SNARE - Vector3.UP * .072, Vector3.UP, .190, .123, Color("#773b50"))
    _drum(Vector3(-.54, .42, .51), Vector3.UP, .217, .235, Color("#65776a"))
    for x in [-.14, .14]:
        _art.tube(Vector3(-.54 + x, .111, .38), Vector3(-.54 + x * 1.29, .43, .43),
            .014, STEEL)
    _stand(Vector3(.48, .112, .48), SNARE, .17)
    _stand(Vector3(CYMBAL_LEFT.x, .114, CYMBAL_LEFT.z), CYMBAL_LEFT, .23)
    _stand(Vector3(CYMBAL_RIGHT.x, .114, CYMBAL_RIGHT.z), CYMBAL_RIGHT, .16)
    _art.attach(parent, "Kit")
    cymbal_left = _cymbal(parent, "Crash", CYMBAL_LEFT, .315)
    cymbal_right = _cymbal(parent, "HiHat", CYMBAL_RIGHT, .240)


func backline(parent: Node3D) -> void:
    # Pedals and grille sit low to keep the two string players legible.
    var amp := Vector3(2.01, .391, -.62)
    _art.box(amp, Vector3(.648, .748, .351), INK, 0., true)
    _art.box(amp + Vector3(0, .021, .181), Vector3(.614, .687, .019), Color("#647177"))
    _art.box(amp + Vector3(0, -.055, .195), Vector3(.532, .485, .014), Color("#312836"))
    _art.box(amp + Vector3(0, .262, .198), Vector3(.541, .092, .022), BRASS)
    for row in 6:
        _art.box(amp + Vector3(0, -.231 + .072 * row, .203),
            Vector3(.487, .012, .012), Color("#5b4c5b"))
    for knob in 5:
        _art.ball(amp + Vector3(-.198 + .086 * knob, .262, .224),
            Vector3(.041, .046, .041), INK, 0., false)
    _art.box(amp + Vector3(.234, .262, .219), Vector3(.026, .032, .011), Color("#d14031"))
    _art.tube(amp + Vector3(-.123, .391, 0), amp + Vector3(.123, .391, 0), .031, INK)
    for side in [-1., 1.]:
        _art.box(amp + Vector3(side * .126, .378, 0), Vector3(.043, .055, .092), STEEL)
        for y in [-.337, .337]:
            _art.box(amp + Vector3(side * .278, y, .199), Vector3(.085, .073, .055), STEEL)
    var pedal := Vector3(.43, .044, .946)
    _art.box(pedal, Vector3(.205, .084, .229), Color("#34303d"), .062, true)
    _art.box(pedal + Vector3(0, .045, .023), Vector3(.164, .018, .132), Color("#79566f"))
    _art.tube(pedal + Vector3(0, .048, .038), pedal + Vector3(0, .060, .038), .034, STEEL)
    _art.box(pedal + Vector3(.05, .057, -.055), Vector3(.026, .010, .020), Color("#f3a95c"))
    _cable(PackedVector3Array([
        Vector3(.43, .016, .84), Vector3(.56, .016, .744), Vector3(.83, .016, .735),
        Vector3(1.02, .016, .887), Vector3(1.23, .016, .887), Vector3(1.41, .016, .643),
        Vector3(1.57, .016, .477), Vector3(1.95, .016, .409), Vector3(2.23, .016, .102),
        Vector3(2.21, .017, -.396), Vector3(2.185, .23, -.417), amp + Vector3(.18, .259, .224),
    ]))
    _floor_hardware.append(_art.attach(parent, "AmplifierAndPedal"))


func microphone(parent: Node3D) -> void:
    var base := Vector3(-.219, .115, .49)
    var collar := Vector3(-.235, 1.415, .400)
    var boom := MIC_HAND
    var capsule := Vector3(-.191, 1.599, .260)
    _stand(base, collar, .229)
    _art.tube(collar, boom, .020, INK)
    _art.tube(boom, capsule, .029, INK)
    _art.ball(capsule, Vector3(.086, .095, .083), STEEL)
    for i in 3:
        var offset := Vector3(0, -.022 + .020 * i, 0)
        _art.tube(capsule + offset, capsule + offset + Vector3(.0, .002, .032), .032,
            Color("#56495a"))
    _art.attach(parent, "Microphone")
    _cable(PackedVector3Array([
        boom, Vector3(-.282, 1.44, .422), Vector3(-.22, 1.24, .48),
        Vector3(-.255, .49, .56), Vector3(-.37, .024, .705),
        Vector3(-.17, .017, .674), Vector3(.04, .017, .64), Vector3(.18, .018, .41),
        Vector3(.41, .018, .334), Vector3(.58, .018, .401),
    ]))
    _floor_hardware.append(_art.attach(parent, "MicrophoneCable"))


func guitar(parent: Node3D, bass: bool) -> void:
    # The neck points along +X. The player rig uses these same dimensions for
    # its picking and fretting targets.
    var body := Color("#236c70") if bass else Color("#5097c9")
    var pickguard := LINEN if bass else Color("#d0373a")
    var reach := .855 if bass else .728
    var shape := PackedVector2Array([
        Vector2(-.421, -.048), Vector2(-.405, -.141), Vector2(-.333, -.215),
        Vector2(-.219, -.231), Vector2(-.097, -.187), Vector2(-.031, -.115),
        Vector2(.066, -.120), Vector2(.151, -.078), Vector2(.163, -.037),
        Vector2(.095, -.008), Vector2(.078, .043), Vector2(.109, .114),
        Vector2(.213, .139), Vector2(.212, .179), Vector2(.124, .194),
        Vector2(.038, .166), Vector2(-.019, .123), Vector2(-.118, .155),
        Vector2(-.247, .202), Vector2(-.358, .175), Vector2(-.407, .099),
    ])
    _art.profile(shape, Vector3.ZERO, .078, INK)
    _art.profile(shape, Vector3(.003, 0, .027), .068, body)
    _art.profile(PackedVector2Array([
        Vector2(-.321, -.135), Vector2(-.233, -.177), Vector2(-.155, -.156),
        Vector2(-.038, -.087), Vector2(.082, -.077), Vector2(.103, -.048),
        Vector2(.045, -.008), Vector2(.028, .051), Vector2(.077, .083),
        Vector2(.021, .104), Vector2(-.095, .097), Vector2(-.190, .129),
        Vector2(-.289, .083),
    ]), Vector3(0, .0, .062), .021, pickguard, false)
    _art.box(Vector3((reach + .022) * .5, .001, .028),
        Vector3(reach + .022, .083 if bass else .074, .062), WOOD, 0., true)
    _art.box(Vector3(reach * .50, 0, .056), Vector3(reach, .071, .015),
        Color("#5a3340"))
    _art.profile(PackedVector2Array([
        Vector2(-.04, -.033), Vector2(.057, -.052), Vector2(.155, -.040),
        Vector2(.180, .012), Vector2(.150, .072), Vector2(.052, .058),
        Vector2(-.025, .038),
    ]), Vector3(reach - .021, .0, .02), .073, WOOD)
    for i in 11:
        var x := reach * (1. - pow(.83, 11.5 - i))
        _art.box(Vector3(x, .0, .066), Vector3(.009, .069, .009), BRASS)
    for i in 4:
        var x := reach + .019 + .035 * i
        _art.tube(Vector3(x, .029, .034), Vector3(x, .089, .034), .011, STEEL)
        _art.ball(Vector3(x, .086, .034), Vector3(.037, .028, .027), STEEL, 0., false)
    _art.box(Vector3(-.277, .0, .082), Vector3(.075, .132, .028), STEEL)
    for x in [-.183, -.093]:
        _art.box(Vector3(x, 0, .082), Vector3(.053, .118, .028), INK)
        _art.box(Vector3(x + .007, .0, .098), Vector3(.014, .101, .009), STEEL)
    for i in (4 if bass else 6):
        var y := (float(i) - (1.5 if bass else 2.5)) * (.016 if bass else .010)
        _art.tube(Vector3(-.301, y * 1.60, .102), Vector3(reach + .068, y, .080),
            .0025, LINEN)
    for i in 3:
        _art.ball(Vector3(-.225 + .069 * i, -.126 + .002 * i, .081),
            Vector3(.034, .034, .028), STEEL if bass else INK, 0., false)
    _art.attach(parent, "Bass" if bass else "Guitar")


func shadows(parent: Node3D) -> void:
    var mesh := PlaneMesh.new()
    mesh.size = Vector2(5.2, 3.02)
    var pigment := ShaderMaterial.new()
    pigment.shader = preload("res://sandbox/band/contact.gdshader")
    mesh.material = pigment
    var shadow := MeshInstance3D.new()
    shadow.name = "ContactShadows"
    shadow.mesh = mesh
    shadow.position = Vector3(0, .008, .19)
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(shadow)
    _floor_hardware.append(shadow)


func _stand(base: Vector3, top: Vector3, spread: float) -> void:
    var collar := base.lerp(top, .44)
    _art.tube(base, collar, .022, INK)
    _art.tube(collar, top, .015, STEEL)
    _art.tube(collar - Vector3.UP * .046, collar + Vector3.UP * .046, .028, INK)
    for angle in [0., TAU / 3., TAU * 2. / 3.]:
        var foot := Vector3(sin(angle) * spread, -.087, cos(angle) * spread) + base
        _art.tube(base + Vector3.UP * .12, foot, .015, STEEL)
        _art.ball(foot, Vector3(.068, .038, .067), INK)


func _drum(at: Vector3, normal: Vector3, radius: float, length: float, lacquer: Color) -> void:
    var back := at - normal * (length * .5)
    var skin := at + normal * (length * .5)
    _art.tube(back, skin, radius, lacquer, true)
    for rim in [back, skin]:
        _art.tube(rim - normal * .011, rim + normal * .011, radius + .016, INK)
        _art.tube(rim - normal * .006, rim + normal * .015, radius + .008, STEEL)
    _art.tube(skin + normal * .014, skin + normal * .021, radius - .015, LINEN)
    var basis := Basis(Quaternion(Vector3.UP, normal))
    for i in (10 if radius > .3 else 6):
        var angle := TAU * i / (10. if radius > .3 else 6.)
        var rim := basis * Vector3(cos(angle), 0., sin(angle)) * (radius + .010)
        _art.tube(back + rim + normal * .004, skin + rim - normal * .005, .009, STEEL)
        _art.ball(skin + rim, Vector3(.045, .048, .045), STEEL, 0., false)


func _cymbal(parent: Node3D, label: String, at: Vector3, radius: float) -> Node3D:
    var pivot := Node3D.new()
    pivot.name = label
    pivot.position = at
    parent.add_child(pivot)
    _art.loft([
        Vector4(-.015, radius * .98, radius * .98, .0),
        Vector4(-.004, radius, radius, .0),
        Vector4(.016, radius * .65, radius * .65, .0),
        Vector4(.033, radius * .24, radius * .24, .0),
        Vector4(.057, radius * .125, radius * .125, .0),
    ], BRASS, true)
    _art.ball(Vector3(0, .050, 0), Vector3(radius * .31, .063, radius * .31), Color("#fad188"))
    _art.tube(Vector3(0, .056, 0), Vector3(0, .104, 0), .018, STEEL)
    _art.ball(Vector3(0, .098, 0), Vector3(.065, .019, .039), INK, 0., false)
    _art.attach(pivot, "Brass")
    return pivot


func _cable(points: PackedVector3Array) -> void:
    var pen := points[0]
    for i in range(points.size() - 1):
        for step in range(1, 4):
            var next := points[i].cubic_interpolate(points[i + 1],
                points[maxi(0, i - 1)], points[mini(points.size() - 1, i + 2)], step / 3.)
            next.y = maxf(.013, next.y)
            _art.tube(pen, next, .010, INK)
            pen = next
