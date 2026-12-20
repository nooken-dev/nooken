extends "res://people/attention_act.gd"
## Ding-Ding Express. A little sprung service bell on a rolling trolley.
const BOUNDS := AABB(Vector3(-.71, -.04, -.54), Vector3(2.25, 1.86, 1.23))
const SIGHT := [Vector3(.92, .60, .21), Vector3(.92, .22, .51)]
const BEATS := [1.09, 1.56, 2.51]
var cart := Node3D.new()
var bell: Node3D
var mallet := Node3D.new()
var _striker: Node3D
var wheels: Array[Node3D] = []
var arcs: Array[Node3D] = []
var _swing := .0
var _since := INF

func _init() -> void:
    super(4.36)
    add_child(cart)
    add_child(mallet)
    var ink := paint("ink")
    var coral := paint("coral", .09)
    var rim := paint("paper")
    var gold := paint("brass", .22)
    gold.metallic = .48
    gold.roughness = .21
    var sea := paint("sea", .11)
    block(cart, "Chassis", Vector3.UP * .21, Vector3(.79, .14, .51), coral)
    block(cart, "Pinstripe", Vector3.UP * .247, Vector3(.81, .034, .525), rim)
    block(cart, "Footboard", Vector3.UP * .297, Vector3(.82, .06, .57), ink)
    for x in [-.26, .26]:
        for z in [-.27, .27]:
            var wheel := group(cart, "Wheel", Vector3(x, .133, z))
            wheels.append(wheel)
            ring(wheel, "Tire", Vector3.ZERO, .106, .03, ink).rotation.x = PI * .5
            Art.rod(wheel, "WheelHub", Vector3.FORWARD * .02, Vector3.BACK * .02, .086, sea)
            for i in 3:
                var ray := Vector3(cos(i * PI / 3.), sin(i * PI / 3.), .0) * .091
                Art.rod(wheel, "Spoke", -ray + Vector3.BACK * .025, ray + Vector3.BACK * .025, .012, rim)
            bead(wheel, "Hubcap", Vector3.BACK * .03, .043, gold)
    bell = group(cart, "Bell", Vector3.UP * .336)
    ring(bell, "Lip", Vector3.UP * .026, .327, .031, gold)
    var dome := SphereMesh.new()
    dome.radius = .334
    dome.height = .33
    dome.is_hemisphere = true
    Art.piece(bell, "BrassDome", dome, gold).position.y = .032
    ring(bell, "Collar", Vector3.UP * .133, .318, .013, ink)
    Art.rod(bell, "Stem", Vector3.UP * .33, Vector3.UP * .416, .038, ink)
    bead(bell, "Button", Vector3.UP * .43, .106, coral).scale.y = .55
    Art.rod(mallet, "Shaft", Vector3.DOWN * .071, Vector3.UP, .021, ink)
    _striker = group(mallet, "Striker", Vector3.UP)
    bead(_striker, "Ball", Vector3.ZERO, .099, coral)
    ring(_striker, "Band", Vector3.ZERO, .096, .014, rim)
    var glint := paint("brass", .95)
    for i in 3:
        var arc := group(cart, "Peal")
        for j in 9:
            var a := -.83 + 1.66 * j / 9.
            var b := -.83 + 1.66 * (j + 1) / 9.
            Art.rod(arc, "Wave", Vector3(sin(a), cos(a), .0), Vector3(sin(b), cos(b), .0), .057, glint if i != 1 else rim)
        arcs.append(arc)

func _motion() -> void:
    _swing = .0
    _since = INF
    for beat: float in BEATS:
        if crossed(beat): sounded.emit("attention_bell")
        if time >= beat: _since = time - beat
        _swing = maxf(_swing, window(beat - .25, beat, beat + .019, beat + .246))
    crouch = .064 * _swing
    gaze = Vector3(.165 * _swing, side * .24 * window(.23, .67, 2.49, 2.88), side * .085 * sin(time * 5.))
    brows = .037 * _swing

func gesture(field, body: Node3D) -> void:
    field.palms[hand] = Vector3(side * (.436 + .103 * _swing), .455 - .19 * _swing, .24)
    field.amount[hand] = smoothstep(.0, .4, elapsed)
    field._wave(1 - hand, elapsed, window(2.59, 2.87, 3.77, 4.18))
    body.rotation.z -= side * (.056 + .135 * _swing)
    body.rotation.x += .08 * _swing

func _place() -> void:
    var rolled := smoothstep(.0, .75, elapsed)
    cart.position = Vector3(side * (.68 + .24 * rolled), .0, -.25 + .46 * rolled)
    cart.scale = Vector3.ONE * maxf(.025, smoothstep(.0, .41, elapsed))
    for wheel in wheels: wheel.rotation.z = -side * 3.97 * rolled
    var bounce := .0 if is_inf(_since) else sin(_since * 38.) * exp(-_since * 8.)
    bell.scale = Vector3(1. + .055 * bounce, 1. - .14 * bounce, 1. + .055 * bounce)
    bell.rotation.z = side * .098 * bounce
    var palm: Vector3 = palms[hand]
    var raised := palm + Vector3(.20 * side, .424, .04)
    var hit := cart.position + Vector3.UP * .916
    var stroke := raised.lerp(hit, _swing) - palm
    mallet.position = palm
    mallet.quaternion = Quaternion(Vector3.UP, stroke.normalized())
    mallet.scale = Vector3(1., stroke.length(), 1.) * maxf(.01, smoothstep(.21, .56, elapsed))
    # The hammer face stays round as the arm absorbs the rebound.
    _striker.scale.y = 1. / stroke.length()
    for i in arcs.size():
        var age := (_since - .074 * i) / .52
        var arc := arcs[i]
        arc.visible = age >= .0 and age < 1.
        if arc.visible:
            arc.position = Vector3(.09 * side, .76 + .18 * age, .0)
            var radius := .145 + .398 * age
            arc.scale = Vector3(radius, radius, radius)
            arc.rotation.z = -side * .34
            for ray in arc.get_children(): ray.transparency = smoothstep(.6, 1., age)
