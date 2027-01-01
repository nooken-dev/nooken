extends Node3D
## A silent session band. The browser supplies playback time and owns audio.
## All stage geometry faces local +Z and clears a 5.2 by 3.02 m footprint.

const Art := preload("res://sandbox/band/mesh.gd")
const Backline := preload("res://sandbox/band/backline.gd")
const Rig := preload("res://sandbox/band/rig.gd")
const Role := preload("res://sandbox/band/wardrobe.gd").Role
# One regular visual pulse drives the animation independent of frame cadence.
const BEATS_PER_SECOND := 139. / 60.
const HALF_BAR := TAU / 2.

var _singer: Rig
var _drummer: Rig
var _guitarist: Rig
var _bassist: Rig
var _backline: Backline
var _phase := .0
var _activity := .0
var _waiting := .0


func _ready() -> void:
    var art := Art.new()
    _backline = Backline.new(art)
    _backline.shadows(self)
    _backline.backline(self)
    _singer = Rig.new(self, art, Role.SINGER)
    _singer.root.position = Vector3(-1.62, 0, .28)
    _backline.microphone(_singer.root)
    _drummer = Rig.new(self, art, Role.DRUMMER)
    _drummer.root.position = Vector3(-.13, 0, -.74)
    _backline.kit(_drummer.root)
    _guitarist = Rig.new(self, art, Role.GUITAR)
    _guitarist.root.position = Vector3(-.51, 0, .94)
    _guitarist.root.rotation.y = .10
    _bassist = Rig.new(self, art, Role.BASS)
    _bassist.root.position = Vector3(1.24, 0, .12)
    _bassist.root.rotation.y = -.21
    _guitarist.guitar = Rig.pivot(_guitarist.chest, "Instrument", Vector3(-.106, .13, .217))
    _bassist.guitar = Rig.pivot(_bassist.chest, "Instrument", Vector3(-.156, .136, .229))
    _backline.guitar(_guitarist.guitar, false)
    _backline.guitar(_bassist.guitar, true)
    wait_on_stage(0., true)


func perform(position_seconds: float, delta: float, motion_reduced: bool) -> void:
    if not _singer:
        return
    _phase = fposmod(position_seconds * BEATS_PER_SECOND, 32.)
    _waiting = .0
    _activity = move_toward(_activity, 1., delta * 7.)
    if motion_reduced:
        _pose(.39, .74, .0)
    else:
        _pose(_phase, _activity, .0)


func wait_on_stage(delta: float, reduced: bool) -> void:
    if not _singer:
        return
    _waiting = fposmod(_waiting + delta, 12.)
    _activity = move_toward(_activity, .0, delta * 5.)
    if reduced:
        _pose(0., .0, .0)
    else:
        _pose(_phase, _activity, _waiting)


func _pose(beat: float, activity: float, waiting: float) -> void:
    _sing(beat, activity, waiting)
    _play_strings(_guitarist, beat, activity, waiting, false)
    _play_strings(_bassist, beat, activity, waiting, true)
    _play_drums(beat, activity, waiting)


func _sing(beat: float, activity: float, waiting: float) -> void:
    var sway := sin(beat * HALF_BAR)
    var step := cos(beat * TAU)
    var glance := sin(waiting * TAU / 4.)
    var breath := sin(waiting * TAU / 3.)
    _singer.stand(.968 - activity * (.020 + .026 * step),
        Vector3(.10 + .065 * activity * step, -.18 + .08 * sway * activity,
            .13 + .091 * sway * activity),
        Vector3(-.055 - .035 * activity * sway, .013 * breath, .037),
        Vector3(-.436, .109, .112), Vector3(.349, .109, -.096), .10)
    _singer.head.rotation = Vector3(-.09 - .15 * activity * step,
        -.09 + .36 * glance * (1. - activity), -.11 + .14 * sway * activity)
    var vowel := .17 + .79 * pow(.5 + .5 * sin(beat * TAU + .58), .70)
    var breath_gap := smoothstep(.13, .32, fposmod(beat, 8.))
    _singer.mouth.scale.y = lerpf(.16, vowel * breath_gap + .12, activity)
    var free_hand := Vector3(.370, 1.07 + .46 * activity, .103 + .15 * activity)
    free_hand.x += .065 * activity * sway
    free_hand.y += .17 * activity * cos(beat * TAU / 8.)
    var inverse := _singer.chest.transform.inverse()
    _singer.arm(0, inverse * Backline.MIC_HAND, Vector3(-.62, -.93, .22), Basis(Vector3.BACK, -.44))
    _singer.arm(1, inverse * free_hand, Vector3(.95, -.56, .18), Basis(Vector3.BACK, .42))


func _play_strings(player: Rig, beat: float, activity: float, waiting: float, bass: bool) -> void:
    var offset := .38 if bass else .0
    var beat_osc := cos(TAU * (beat + offset))
    var sway := sin(HALF_BAR * (beat + offset))
    var look := sin(waiting * TAU / 6.) * (1. - activity)
    var height := .976 if bass else .647
    var lean := -.06 if bass else .16
    var tilt := -.103 if bass else .071
    var width := .402 if bass else .336
    player.stand(height - activity * (.027 + beat_osc * .021),
        Vector3(lean + .116 * activity * beat_osc, tilt + .092 * activity * sway,
            tilt * .50 + .092 * activity * sway),
        Vector3(.030 * activity * sway, .013 * look, .021 if bass else .044),
        Vector3(-width, .110, .115), Vector3(width + .062, .110, -.122),
        .16 if bass else .62)
    player.head.rotation = Vector3((.20 if bass else -.09) + .14 * activity * beat_osc,
        -.22 + .28 * activity * sway + .20 * look,
        -.13 if bass else .11 + activity * .12 * sway)
    player.mouth.scale.y = .23 if bass else .10
    player.guitar.rotation = Vector3(-.04 + .07 * activity * sway, .08,
        (.403 if bass else .321) + .113 * activity * sway)
    var strum := sin(TAU * (beat * (1. if bass else 2.) + offset))
    var fret := sin(beat * TAU / 8. + offset)
    var pick := player.guitar.transform * Vector3(-.185, strum * activity * (.044 if bass else .091), .108)
    var neck := player.guitar.transform * Vector3((.47 if bass else .421) + .12 * activity * fret,
        -.009, .092)
    player.arm(0, pick, Vector3(-.89, -.67, .16), Basis(Vector3.BACK, -.22 - .21 * strum * activity))
    player.arm(1, neck, Vector3(.82, -.82, .03), Basis(Vector3.BACK, .45))


func _play_drums(beat: float, activity: float, waiting: float) -> void:
    var step := cos(TAU * beat)
    var preparing := sin(waiting * TAU / 3.)
    _drummer.stand(.615 - .018 * activity * step,
        Vector3(.14 + .107 * activity * step, .11 * activity * sin(beat * HALF_BAR),
            .076 * activity * step),
        Vector3(.0, .0, -.116), Vector3(-.351, .215, .306),
        Vector3(.309, .215 + .029 * activity * (step + 1.), .417), .54)
    _drummer.head.rotation = Vector3(-.10 + .17 * activity * step, .24 * preparing, -.09 * activity * step)
    _drummer.mouth.scale.y = .12 + .12 * activity
    var cymbal_rings := Vector2.ZERO
    for index in 2:
        var side := -1. if index == 0 else 1.
        var left_stage := index == 0
        var stroke_time := beat + (.19 if left_stage else .69)
        var phase := fposmod(stroke_time, 1.)
        var stroke := int(floor(stroke_time)) % 4
        var cymbal_stroke := stroke == 0 if left_stage else stroke % 2 == 0
        var strike := (smoothstep(.09, .28, phase) - smoothstep(.31, .73, phase)) * activity
        if cymbal_stroke:
            cymbal_rings[index] = _ring(phase - .28) * activity
        var cymbal := Backline.CYMBAL_LEFT + Vector3(.197, .008, -.071) if left_stage \
            else Backline.CYMBAL_RIGHT + Vector3(-.155, .008, -.089)
        var drum := Backline.TOM if left_stage else Backline.SNARE
        var contact := cymbal if cymbal_stroke else drum
        var axis := Vector3(side * lerpf(.39, -.11, strike), lerpf(.88, -.61, strike),
            lerpf(-.18, .80, strike)).normalized()
        var ready := Vector3(side * (.411 + .067 * activity), 1.072 + .22 * activity,
            .300 - .12 * activity) + Vector3(.0, .036, .016) * preparing * side
        var goal := ready.lerp(contact - axis * .288, strike)
        var inverse := _drummer.chest.transform.inverse()
        var grip := Basis(Quaternion(Vector3.UP, inverse.basis * axis))
        _drummer.arm(index, inverse * goal, Vector3(side * .89, -.23, .09), grip)
    _backline.cymbal_left.rotation = Vector3(.11 + .20 * cymbal_rings.x, 0, -.08)
    _backline.cymbal_right.rotation = Vector3(.07, 0, .14 * cymbal_rings.y)


func _ring(beat: float) -> float:
    var decay := fposmod(beat, 1.)
    return sin(decay * TAU * 3.) * exp(-decay * 4.5)
