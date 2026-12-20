extends "res://people/attention_act.gd"
## Crow's Nest. The flat-pack fruit crate locks open under a jump. The
## spyglass is raised to one eye, then lowered when the lookout spots you.
const BOUNDS := AABB(Vector3(-.79, -.04, -.47), Vector3(1.58, 2.55, 1.57))
const SIGHT := [Vector3(.0, .26, .33), Vector3(.0, 1.59, .15), Vector3(.35, 1.63, .73)]
const HEIGHT := .428
const DOWN := 4.71
const LAND := 5.31
var crate := Node3D.new()
var scope := Node3D.new()
var _handle: MeshInstance3D
var _watch := .0
var _scan := .0
var _hello := .0
var _open := .0

func _init() -> void:
    super(5.94)
    add_child(crate)
    add_child(scope)
    var gold := paint("brass", .17)
    var ink := paint("ink")
    var wood := paint("wood")
    var plank := paint("plank")
    var sea := paint("sea")
    var lens := paint("sky", .24)
    gold.metallic = .37
    lens.roughness = .14
    block(crate, "Shadow", Vector3.UP * .20, Vector3(.88, .372, .62), wood)
    for row in 3:
        var y := .072 + .13 * row
        block(crate, "Slat", Vector3.UP * y, Vector3(.92, .108, .69), plank if row != 1 else wood)
    for i in 5:
        block(crate, "Lid", Vector3(.182 * (i - 2), .406, .0), Vector3(.176, .044, .71), wood if i % 2 else plank)
    for x in [-.398, .398]:
        for z in [-.308, .308]:
            block(crate, "Corner", Vector3(x, .204, z), Vector3(.13, .408, .119), sea)
            for y in [.069, .343]:
                bead(crate, "Rivet", Vector3(x, y, z * 1.189), .024, gold)
        block(crate, "Brace", Vector3(.0, .204, .356), Vector3(.75, .063, .037), sea).rotation.z = x
    # Concentric sliding brass sections with a dark eye cup and a blue lens.
    for i in 3:
        var r := .058 + i * .023
        var z := .14 * i
        Art.rod(scope, "Barrel", Vector3.BACK * z, Vector3.BACK * (z + .142), r, gold if i != 1 else ink)
        ring(scope, "Bezel", Vector3.BACK * (z + .143), r, .013, ink if i != 1 else gold).rotation.x = PI * .5
    Art.rod(scope, "Glass", Vector3.BACK * .423, Vector3.BACK * .432, .097, lens)
    bead(scope, "Gleam", Vector3(.03, .037, .433), .022, paint("foam", .45))
    _handle = Art.rod(self, "FoldingGrip", Vector3.ZERO, Vector3.UP, .03, ink)
    bead(scope, "Hinge", Vector3(.0, -.045, .155), .049, gold)

func finish_landing() -> bool:
    # If a window covers us, complete the descent before walking again.
    if time >= 1.04 and time < DOWN - .13:
        time = DOWN - .13
        elapsed = cycle * duration + time
    return super()

func _motion() -> void:
    var up := clampf((time - .38) / .65, .0, 1.)
    var down := clampf((time - DOWN) / (LAND - DOWN), .0, 1.)
    var flight := up * (1. - up) + down * (1. - down)
    lift = HEIGHT * (up - down) + 1.76 * flight
    dangle = smoothstep(.0, .17, flight)
    _open = window(.52, .86, DOWN + .07, DOWN + .41)
    crouch = .105 * (window(.02, .26, .29, .4) + window(.97, 1.07, 1.09, 1.29)
        + window(4.36, 4.55, 4.59, DOWN) + window(5.25, 5.34, 5.42, 5.73))
    _watch = window(1.16, 1.61, 3.06, 3.39)
    _scan = _watch * (.43 - .86 * smoothstep(1.84, 2.53, time) + .43 * smoothstep(2.66, 3.02, time))
    _hello = window(3.03, 3.38, 4.12, 4.51)
    gaze = Vector3(.15 * crouch - .114 * _watch, _scan, side * .128 * _hello)
    brows = .04 * _hello
    if crossed(1.03) or crossed(LAND): sounded.emit("attention_land")
    if crossed(1.52): sounded.emit("attention_snap")

func gesture(field, body: Node3D) -> void:
    var high := Vector3(.152 * side + .24 * _scan, .59, .345)
    field.palms[hand] = Vector3(.38 * side, .168 + .24 * dangle, .18).lerp(high, _watch)
    field.amount[hand] = window(1.04, 1.38, 4.21, 4.59)
    var balance := maxf(_watch, dangle)
    field.palms[1 - hand] = Vector3(-.55 * side, .32 + .283 * dangle, .10)
    field.amount[1 - hand] = balance
    if _hello > .0: field._wave(1 - hand, time * 1.16, _hello)
    body.rotation += Vector3(crouch * 2.48, _scan * .35, -.122 * side * _hello)

func _place() -> void:
    crate.visible = _open > .001
    crate.scale = Vector3(.48 + .52 * _open, maxf(.01, _open), .48 + .52 * _open)
    var draw := window(1.08, 1.49, 4.19, 4.5)
    scope.visible = draw > .001
    _handle.visible = scope.visible
    if not scope.visible: return
    var axis := Basis.from_euler(Vector3(lerpf(.63, -.12, _watch), _scan, .0))
    var eye := head + axis * Vector3(side * .145, .038, .31)
    scope.position = (palms[hand] - axis.z * .16).lerp(eye, _watch)
    scope.basis = axis.scaled_local(Vector3(draw, draw, draw * (.42 + .58 * _watch)))
    var end := scope.transform * Vector3(.0, -.045, .155)
    var stem: Vector3 = end - palms[hand]
    _handle.position = end - .5 * stem
    _handle.basis = Basis(Quaternion(Vector3.UP, stem.normalized())).scaled_local(Vector3(draw, stem.length(), draw))
