extends Node3D
## Fairy bottle. The visitor holds the flask and its stopper in separate
## paws. The sprite leaves through the moving lip and returns to it to rest.
signal released

const Art := preload("res://world/people/attention_art.gd")
const Sprite := preload("res://world/people/fairy_sprite.gd")
const Knock := preload("res://world/people/attention_knock.gd")
const U := preload("res://ui/paint.gd")
const PERIOD := 7.8
const OPEN := 1.38
const EXIT := 1.72
const RETURN := 5.91
# The recording begins with 137 ms of quiet before the first syllable.
const PLAY := EXIT - .137
const SIGHT := [Vector3(.42, .76, .35), Vector3(.74, 1.52, .6), Vector3(.0, 1.74, 1.21)]
const ANCHOR := Vector3(.0, 1.04, .0)
const FLIGHT := AABB(Vector3(-.98, -.45, .04), Vector3(2.24, 1.63, 1.66))
var camera: Camera3D
var hand := 0
var age := .0
var time := .0
var crouch := .0
var gaze := Vector3.ZERO
var brows := .0
var bottle := Node3D.new()
var stopper := Node3D.new()
var sprite := Sprite.new()
var _glass: ShaderMaterial
var _glow := Sprite.glimmer(false)
var _halo: MeshInstance3D
var _spill := OmniLight3D.new()
var _motes: Array[MeshInstance3D] = []
var _draw := .0
var _brace := .0
var _pull := .0
var _pop := .0
var _air := .0
var _wave := .0
var _talk := .0
var _side := -1.
var _screen := Basis.IDENTITY

func _init() -> void:
    name = "FairyBottle"
    hide()
    add_child(bottle)
    add_child(stopper)
    add_child(sprite)
    _glass = Sprite.bottle(bottle, stopper)
    _halo = Sprite.halo(self, 1., _glow)
    _spill.omni_range = 1.13
    _spill.omni_attenuation = 1.6
    _spill.light_specular = .27
    U.bind_color(_spill, ^"light_color", &"attention_fairy.honey")
    add_child(_spill)
    var twinkle := Sprite.glimmer(true)
    for i in 21: _motes.append(Sprite.halo(self, .15, twinkle))

static func sweep_bounds(view: Camera3D, feet: Vector3, lead: int) -> Rect2:
    var stance := Transform3D(Art.face_camera(view, feet), feet)
    var floor_box := AABB(Vector3(-.77, -.04, -.4), Vector3(1.54, 1.75, 1.11))
    var person := Art.projected(view, floor_box, stance)
    var path := FLIGHT
    if lead == 0: path.position.x = -path.end.x
    var wings := Art.projected(view, path, Transform3D(view.global_basis, feet + ANCHOR))
    return person.merge(wings) if person.has_area() and wings.has_area() else Rect2()

func begin() -> void:
    age = .0
    time = .0
    hide()

func _beat(start: float, up: float, down: float, end: float) -> float:
    return smoothstep(start, up, time) * (1. - smoothstep(down, end, time))

func advance(dt: float) -> void:
    var before := time
    age += dt
    time = fposmod(age, PERIOD)
    if before < PLAY and time >= PLAY: released.emit()
    _side = Knock.side(hand)
    _draw = smoothstep(.02, .53, age)
    _brace = _beat(.34, .86, OPEN, 1.65) + _beat(5.67, 6.27, 6.53, 7.11)
    _pull = _beat(.83, 1.24, 1.29, 1.51)
    _pop = _beat(1.31, 1.52, 1.56, 2.03)
    _air = _beat(1.48, 2.05, 5.54, 6.23)
    _wave = _beat(2.77, 3.15, 4.31, 4.85)
    _talk = _beat(1.71, 1.79, 1.98, 2.13) + _beat(2.46, 2.52, 2.59, 2.67) + _beat(2.72, 2.79, 2.91, 3.0)
    crouch = .084 * _pull + .042 * _beat(6.22, 6.48, 6.55, 6.84) + .046 * _beat(.0, .18, .21, .46)
    var follow := 1. - 2. * smoothstep(3.66, 4.64, time) + 2. * smoothstep(4.83, 5.72, time)
    var watch := _air * (1. - .86 * _wave)
    gaze = Vector3(.26 * _brace - .31 * watch - .18 * _pop, _side * (.12 * _brace + .46 * follow * watch),
        _side * (.13 * _pull - .15 * _pop + .102 * _wave + .044 * sin(5. * time) * watch))
    brows = .035 * _pop + .016 * _talk + .018 * watch

func gesture(field, body: Node3D) -> void:
    var low := Vector3(.384 * _side, .078, .184)
    var present := Vector3(.245 * _side, .058, .341)
    var shake := sin(31. * time) * .014 * _pull
    var hold := low.lerp(present, _brace)
    hold += Vector3(_side * (.14 * _air + .11 * _pop), .152 * _air - .085 * _pop + shake, .086 * _air)
    field.palms[hand] = hold
    var cork_side := -_side
    var rest := Vector3(cork_side * .37, .135, .185)
    var grip := Vector3(cork_side * .008, .28 + .025 * _pull + shake, .361)
    # Draw the cork away from the chest before flicking it out to the side.
    # Keep the full arc, including the widest part of the cork, below the cheek.
    var lift_cork := _beat(1.27, 1.57, 1.63, 2.16)
    var swing_out := _beat(1.29, 1.59, 6.02, 6.47)
    var open := rest.lerp(Vector3(cork_side * .548, .31, .23), lift_cork)
    var cork_paw := rest.lerp(grip, _brace).lerp(open, swing_out)
    var wag := time * 8.9
    var wave := Vector3(cork_side * (.535 + .043 * sin(wag)), .311 + .036 * cos(wag), .22 + .034 * sin(wag))
    field.palms[1 - hand] = cork_paw.lerp(wave, _wave)
    field.amount = Vector2.ONE * _draw
    body.rotation += Vector3(.17 * _brace - .26 * _pop, _side * (.18 * _pull - .17 * _air),
        _side * (.084 * _brace - .14 * _pop + .058 * sin(5.41 * time) * _wave))

# Work in camera axes near the viewer so the fairy can hover clear of the
# visitor's eyes at both shallow and steep camera pitches.
func _flight(t: float, lip: Vector3) -> Vector3:
    var offset := Vector3(.68, .57, .56)
    var near := smoothstep(2.06, 2.67, t) * (1. - smoothstep(3.50, 4.35, t))
    var cross := smoothstep(3.53, 4.86, t)
    offset.x += .076 * sin(5.7 * t) - .195 * near - 1.21 * cross
    offset.y += .065 * sin(6.64 * t) + .174 * sin(cross * PI) - .091 * near
    offset.z += .87 * near + .166 * sin(4.7 * t)
    offset.x *= _side
    var perch := ANCHOR + _screen * offset
    if t < 2.12:
        var up := clampf((t - EXIT) / (2.12 - EXIT), .0, 1.)
        return lip.bezier_interpolate(lip + Vector3.UP * .39, perch + _screen * Vector3(.064 * _side, .20, .0), perch, up)
    if t <= 4.86: return perch
    var down := smoothstep(4.86, RETURN, t)
    return perch.bezier_interpolate(perch + _screen * Vector3(.38 * _side, .32, .0),
        lip + _screen * Vector3(.38 * _side, .62, .09), lip, down)

func hold(palm: Vector3, fingers: Vector3) -> void:
    _screen = global_basis.inverse() * camera.global_basis
    # Anchor the lower paw to the curved belly, then aim the neck between
    # the paws while the stopper is being twisted. The cork follows the
    # pulling paw all the way back into the neck.
    var radius := maxf(.01, _draw)
    var seated := to_local(palm) + Vector3(-_side * .112 * radius, .0, .086 * radius)
    var cap := to_local(fingers) + Vector3(.041 * _side, .037, .055)
    var axis := Basis.from_euler(Vector3(.029, .0, _side * (.067 - .238 * _air + .19 * _pop)))
    var grip := (cap - seated).normalized()
    if _brace > .0 and grip.y > .0:
        axis = axis.slerp(Basis(Quaternion(Vector3.UP, grip)), _brace)
    bottle.position = seated
    bottle.basis = axis.scaled_local(Vector3.ONE * radius)
    var lip := bottle.transform * (Vector3.UP * .24)
    var loose := _beat(1.28, 1.53, 6.18, 6.5)
    stopper.position = (lip + axis.y * .026 * radius).lerp(cap, loose)
    stopper.basis = axis.slerp(Basis.from_euler(Vector3(-.31, .0, _side * .73)), loose).scaled_local(Vector3.ONE * radius)
    var emerge := _beat(EXIT, 2.01, 5.47, RETURN)
    var through := time >= EXIT and time <= RETURN
    var center := seated + axis.y * (.026 * sin(time * 8.1))
    var throat := _beat(1.43, EXIT, RETURN, 6.23)
    var position_now := _flight(time, lip) if through else center.lerp(lip, throat)
    var size := .25 - .123 * throat + .87 * emerge
    var turn := _beat(1.77, 1.99, 2.06, 2.44) - _beat(4.12, 4.56, 4.97, 5.49)
    var rotation_now := Vector3(-.05 + .13 * sin(7.71 * time), _side * -.75 * turn,
        _side * (.11 * sin(time * 6.76) - .26 * turn))
    sprite.position = position_now
    var face := Basis.looking_at(to_local(camera.global_position) - position_now, _screen.y, true)
    sprite.basis = face * Basis.from_euler(rotation_now).scaled_local(Vector3.ONE * radius * size)
    sprite.flutter(time, _talk, _beat(2.29, 2.51, 3.09, 3.63))
    var surge := _beat(1.32, 1.71, 1.74, 2.12) + _beat(5.61, 5.95, 6.03, 6.34)
    _glass.set_shader_parameter("light_inside", (1. - emerge) * (.46 + .22 * sin(time * 8.1)))
    _halo.position = position_now - _screen.z * size * .13
    _halo.basis = _screen.scaled_local(Vector3.ONE * radius * (.61 + .61 * emerge + .55 * surge))
    _glow.set_shader_parameter("strength", 1.08 - .44 * emerge + .98 * surge + .38 * _talk)
    _spill.position = position_now
    _spill.light_energy = _draw * (.14 + .25 * surge + .18 * _talk)
    _trail(lip)
    show()

func _trail(lip: Vector3) -> void:
    for i in _motes.size():
        var star := _motes[i]
        var lag := .048 + i * .035
        var t := time - lag
        star.visible = t > EXIT and t < RETURN
        if not star.visible: continue
        var angle := i * 2.4 + time * 1.9
        var drift := Vector3(.14 * cos(angle), .124 * sin(angle) - .48 * lag, -.073)
        star.position = _flight(t, lip) + _screen * drift * sqrt(lag)
        var twinkle := .53 + .47 * cos(11. * time + 5. * i)
        var size := (.24 + twinkle) * (1. - lag) * (1.62 if i % 4 == 0 else .81)
        size *= smoothstep(EXIT, EXIT + .06, t) * (1. - smoothstep(RETURN - .31, RETURN, t))
        star.basis = _screen * Basis(Vector3.BACK, angle * .24).scaled_local(Vector3.ONE * maxf(.01, size))
