extends "res://people/attention_act.gd"
## Bubble Question. Each bubble leaves the wand, finds its place in a
## question mark facing the viewer, then bursts in a traveling cascade.
const SOAP := preload("res://people/attention_soap.gdshader")
const BOUNDS := AABB(Vector3(-.69, -.03, -.37), Vector3(1.48, 3.14, 1.06))
const SIGHT := [Vector3(.0, 2.58, .08), Vector3(.0, 1.95, .0)]
const DOTS := [
    Vector2(-.315, .69), Vector2(-.267, .835), Vector2(-.134, .93), Vector2(.034, .957),
    Vector2(.19, .903), Vector2(.288, .78), Vector2(.297, .637), Vector2(.22, .519),
    Vector2(.083, .453), Vector2(.0, .343), Vector2(.0, .226), Vector2(.0, -.044),
]
var wand := Node3D.new()
var bottle := Node3D.new()
var bubbles: Array[MeshInstance3D] = []
var _blow := .0
var _dip := .0

func _init() -> void:
    super(5.8)
    add_child(wand)
    add_child(bottle)
    var coral := paint("coral", .12)
    var aqua := paint("sea", .18)
    var pearl := paint("paper", .18)
    var gold := paint("brass", .17)
    Art.rod(wand, "Stem", Vector3.DOWN * .05, Vector3.UP * .24, .02, gold)
    Art.rod(wand, "Grip", Vector3.DOWN * .07, Vector3.UP * .07, .033, coral)
    ring(wand, "Loop", Vector3.UP * .34, .108, .017, coral).rotation.x = PI * .5
    var jar := bead(bottle, "Soap", Vector3.ZERO, .134, aqua)
    jar.scale = Vector3(.88, 1.28, .88)
    ring(bottle, "Neck", Vector3.UP * .127, .087, .018, gold)
    ring(bottle, "Stripe", Vector3.UP * .028, .116, .016, pearl)
    var quad := QuadMesh.new()
    quad.size = Vector2(.34, .34)
    for i in DOTS.size():
        var film := ShaderMaterial.new()
        film.shader = SOAP
        film.set_shader_parameter("seed", i * .872)
        for key: String in ["foam", "sky", "rose", "iris", "ink"]:
            U.bind_color(film, NodePath("shader_parameter/" + key), StringName("attention_acts." + key))
        var bubble := Art.piece(self, "Bubble", quad, film)
        bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        bubbles.append(bubble)

func _motion() -> void:
    _dip = window(.0, .36, .56, .97)
    _blow = window(.58, 1.12, 2.38, 2.91)
    var watch := window(2.25, 2.79, 4.74, 5.4)
    crouch = _dip * .053
    gaze = Vector3(.23 * _dip - .305 * watch - .105 * _blow, side * (.14 * _blow - .09 * _dip), .115 * watch)
    brows = .031 * watch
    if crossed(1.13) or crossed(1.66) or crossed(2.1): sounded.emit("attention_bubble")
    if crossed(4.09) or crossed(4.38) or crossed(4.72): sounded.emit("attention_pop")

func gesture(field, body: Node3D) -> void:
    field.palms[hand] = Vector3(.39 * side, .18, .19).lerp(Vector3(.14 * side, .41, .38), _blow)
    field.palms[hand] = field.palms[hand].lerp(Vector3(.058 * side, .335, .36), _dip)
    field.palms[1 - hand] = Vector3(-.34 * side, .197, .18).lerp(Vector3(-.153 * side, .13, .346), _dip)
    field.amount = Vector2.ONE * smoothstep(.0, .32, elapsed)
    body.rotation.x += .168 * _dip - .054 * _blow
    body.rotation.z += .062 * side * sin(elapsed * 3.45)

func _place() -> void:
    var draw := maxf(.01, smoothstep(.0, .35, elapsed))
    bottle.position = palms[1 - hand]
    bottle.scale = Vector3.ONE * draw
    var grip: Vector3 = palms[hand]
    var lip := head + Vector3(.073 * side, -.068, .433)
    var dip := bottle.position + Vector3.UP * .169
    var target := (grip + Vector3(.12 * side, .313, .09)).lerp(lip, _blow).lerp(dip, _dip)
    wand.position = grip
    wand.quaternion = Quaternion(Vector3.UP, (target - grip).normalized())
    wand.scale = Vector3.ONE * draw
    var nozzle := wand.transform * (Vector3.UP * .34)
    var billboard := global_basis.inverse() * camera.global_basis
    var anchor := Vector3(.0, 1.86, .10)
    for i in bubbles.size():
        var bubble := bubbles[i]
        var born := 1.04 + .109 * i
        var pop := 4.035 + .062 * i
        bubble.visible = time > born and time < pop + .31
        if not bubble.visible: continue
        var u := smoothstep(born, born + 1.02, time)
        var p: Vector2 = DOTS[i]
        var drift := Vector3(.028 * sin(time * 2.22), .029 * sin(time * 3.12), .0)
        var rest := anchor + billboard * Vector3(p.x, p.y, .0) + drift
        var bend := Vector3(side * (.39 + .065 * sin(i)), .085, .35)
        bubble.position = nozzle.lerp(rest, u) + bend * sin(u * PI)
        var size := (1.25 if i == DOTS.size() - 1 else .93 + .1 * cos(i)) * smoothstep(born, born + .19, time)
        bubble.basis = billboard.scaled_local(Vector3.ONE * maxf(.01, size))
        bubble.material_override.set_shader_parameter("burst", smoothstep(pop, pop + .31, time))
