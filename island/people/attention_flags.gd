extends "res://people/attention_act.gd"
## Harbor Signal. Two sleeve-driven semaphore poles with loose, stitched flags.
const CLOTH := preload("res://people/attention_flag.gdshader")
const BOUNDS := AABB(Vector3(-1.51, -.04, -.33), Vector3(3.02, 2.22, .99))
const SIGHT := [Vector3(-1.06, 1.36, .19), Vector3(1.06, 1.36, .19)]
var poles: Array[Node3D] = []
var _spread := Vector2.ZERO
var _hop := .0

func _init() -> void:
    super(4.48)
    var gold := paint("brass", .24)
    var grip := paint("ink")
    var ivory := paint("paper")
    var cloth := QuadMesh.new()
    cloth.size = Vector2(.56, .39)
    cloth.subdivide_width = 19
    cloth.subdivide_depth = 8
    for i in 2:
        var pole := group(self, "SignalPole")
        poles.append(pole)
        Art.rod(pole, "Staff", Vector3.DOWN * .13, Vector3.UP * .70, .018, ivory)
        Art.rod(pole, "Handle", Vector3.DOWN * .115, Vector3.UP * .108, .032, grip)
        for y: float in [-.124, .107, .266, .645]:
            Art.rod(pole, "Band", Vector3.UP * y, Vector3.UP * (y + .023), .029, gold)
        bead(pole, "Finial", Vector3.UP * .706, .042, gold)
        var fabric := ShaderMaterial.new()
        fabric.shader = CLOTH
        var direction := i * 2. - 1.
        fabric.set_shader_parameter("side", direction)
        U.bind_color(fabric, ^"shader_parameter/dye", &"attention_acts.sea" if i else &"attention_acts.coral")
        U.bind_color(fabric, ^"shader_parameter/white", &"attention_acts.paper")
        U.bind_color(fabric, ^"shader_parameter/trim", &"attention_acts.brass")
        var flag := Art.piece(pole, "Bunting", cloth, fabric)
        flag.position = Vector3(direction * .293, .465, .0)
        flag.extra_cull_margin = .14

func _motion() -> void:
    var sweep := window(.09, .48, 3.52, 4.08)
    var cheer := window(2.38, 2.73, 3.04, 3.62)
    var swing := sin((time - .32) * TAU / 1.03)
    for i in 2:
        var reach := .51 + (1. - i * 2.) * swing * .49
        _spread[i] = lerpf(.03, lerpf(reach, .99, cheer), sweep)
    var jump := clampf((time - 2.62) / .49, .0, 1.)
    _hop = jump * (1. - jump)
    lift = .83 * _hop
    dangle = .66 * smoothstep(.0, .16, lift)
    crouch = .087 * (window(2.28, 2.48, 2.52, 2.66) + window(3.04, 3.14, 3.18, 3.37))
    gaze = Vector3(-.083 * cheer, .17 * swing * sweep, .095 * swing * sweep)
    brows = .023 * cheer
    if crossed(.52) or crossed(1.55) or crossed(2.61): sounded.emit("attention_swish")

func gesture(field, body: Node3D) -> void:
    for i in 2:
        var k := _spread[i]
        field.palms[i] = Vector3((2. * i - 1.) * (.42 + .109 * sin(k * PI)), .14 + .49 * k, .16 + .077 * k)
        field.amount[i] = smoothstep(.0, .25, elapsed)
    body.rotation.z -= .13 * (_spread.y - _spread.x)
    body.rotation.x += .08 * crouch - .28 * _hop

func _place() -> void:
    var draw := maxf(.015, smoothstep(.0, .32, elapsed))
    for i in 2:
        var pole := poles[i]
        pole.position = palms[i]
        var direction := 2. * i - 1.
        pole.rotation = Vector3(.16 * sin(elapsed * 5.3 + i), .16 * direction,
            -direction * lerpf(1.03, .06, _spread[i]))
        pole.scale = Vector3.ONE * draw
