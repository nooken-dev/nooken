extends Node3D
## A two-meter pilot facing local +Z. The controller owns the world transform.
## Each limb is a set of rigid assemblies, so plates never stretch at a hinge.

const Parts := preload("res://sandbox/character/limbs.gd")
const MM := Parts.MM
const EXTENSION_EASE := .032


class Limb:
    var side: float
    var ear: Node3D
    var arm: Node3D
    var elbow: Node3D
    var wrist: Node3D
    var fingers: Node3D
    var thigh: Node3D
    var shin: Node3D
    var boot: Node3D

    func _init(art: Parts, parent: Node3D, chest: Node3D, head: Node3D, s: float) -> void:
        side = s
        ear = art.ear(head, s)
        arm = art.upper_arm(chest, s)
        elbow = art.forearm(arm, s)
        wrist = art.hand(elbow, s)
        fingers = art.fingers(wrist, s)
        thigh = art.thigh(parent, s)
        shin = art.shin(parent, s)
        boot = art.boot(parent, s)
        for part in [ear, arm, elbow, wrist, fingers, thigh, shin, boot]:
            part.name = ("Left" if s > 0 else "Right") + part.name


var _pelvis: Node3D
var _chest: Node3D
var _head: Node3D
var _pack: Node3D
var _ribbon: Node3D
var _face := preload("res://sandbox/character/face.gd").new()
var _hair := preload("res://sandbox/character/hair.gd").new()
var _limbs: Array[Limb]
var _phase := .18
var _motion := 0.0
var _sprint := 0.0
var _quiet := 0.0
var _time := 0.0
var _last_yaw := 0.0
var _turn := 0.0
var _check_watch := 0.0
var _glance := 0.0


func _init() -> void:
    var art := Parts.new()
    _pelvis = art.hips(self)
    _chest = art.torso(self)
    _head = art.headset(_chest)
    _head.scale = Vector3.ONE * 1.255
    _face.name = "Face"
    _hair.name = "Hair"
    _head.add_child(_face)
    _head.add_child(_hair)
    _pack = art.pack(_chest)
    _ribbon = art.ribbon(_pelvis)
    for side in [-1.0, 1.0]:
        _limbs.append(Limb.new(art, self, _chest, _head, side))
    animate(0.0, 0.0, false)


func _ready() -> void:
    _last_yaw = rotation.y


func animate(delta: float, speed: float, reduced_motion: bool) -> void:
    var detail := 0.0 if reduced_motion else 1.0
    _time = fmod(_time + delta * detail, 20.0 * TAU)
    _quiet = fmod(_quiet + delta * detail, 14.0) if speed < .05 else 0.0
    var glance := smoothstep(3.4, 3.9, _quiet) - smoothstep(5.1, 5.8, _quiet)
    glance -= .8 * (smoothstep(9.5, 10.3, _quiet) - smoothstep(11.1, 11.7, _quiet))
    var check := smoothstep(6.4, 7.1, _quiet) - smoothstep(8.0, 8.7, _quiet)
    # Let either gesture return from its current pose when movement interrupts.
    _glance = move_toward(_glance, glance, delta * 5.5) * detail
    _check_watch = move_toward(_check_watch, check, delta * 4.8) * detail
    var turn_speed := angle_difference(_last_yaw, rotation.y) / maxf(delta, .001)
    _last_yaw = rotation.y
    _turn = lerpf(_turn, clampf(turn_speed / 6.0, -1.0, 1.0), 1.0 - exp(-13.0 * delta))
    _motion = move_toward(_motion, smoothstep(.02, 1.4, speed), delta * 7.0)
    _sprint = lerpf(_sprint, smoothstep(2.8, 4.8, speed), 1.0 - exp(-12.0 * delta))
    if _motion == 0.0:
        _sprint = 0.0
    var stride := lerpf(1.72, 2.96, _sprint)
    # Match foot travel to the shortened stride at slow walking speeds.
    # Limit cadence while the first step grows from the idle pose.
    var cycles := speed / stride
    var cadence := minf(cycles / maxf(.001, _motion), maxf(1.2, cycles))
    _phase = fposmod(_phase + cadence * delta, 1.0)

    # A runner drives the opposite elbow as the knee rises before heel strike.
    var swing := cos(TAU * (_phase + lerpf(.044, .15, _sprint))) * _motion
    var sway := sin(TAU * (_phase + .1 * _sprint)) * _motion
    var breathe := sin(_time * 1.85) * (1.0 - _motion) * detail
    var shift := cos(_time * .8) * (1.0 - _motion) * detail
    _pelvis.rotation = Vector3(0.0, -.14 * swing, (.037 * sway - .043 * shift) * detail)
    var walk := 966.0 - 29.0 * cos(2.0 * TAU * _phase)
    var run := 922.0 - 45.0 * cos(2.0 * TAU * (_phase - .15))
    var height := lerpf(1018.0 + 3.0 * breathe, lerpf(walk, run, _sprint), _motion)
    _pelvis.position = Vector3(24.0 * sway + 22.0 * shift, height, -21.0 * _sprint) * MM
    for limb in _limbs:
        _step(limb, stride)
        # Both legs share one pelvis. Limit its height before bending either
        # knee, even when turning or passing through double support.
        var socket := _pelvis.basis * Vector3.RIGHT * (Parts.HIP * limb.side * MM)
        var span := limb.boot.position - (_pelvis.position + socket)
        var reach := (Parts.FEMUR + Parts.TIBIA - 4.0) * MM
        var rise := sqrt(maxf(0.0, reach * reach - span.x * span.x - span.z * span.z))
        var ceiling := limb.boot.position.y + rise - socket.y
        # Ease into extension rather than snapping into a straight knee.
        var margin := maxf(0.0, EXTENSION_EASE - absf(ceiling - _pelvis.position.y))
        _pelvis.position.y = minf(_pelvis.position.y, ceiling) - margin * margin / (4.0 * EXTENSION_EASE)
    for limb in _limbs:
        _bend(limb)
    _upper_body(swing, sway, breathe, shift, detail)
    _face.animate(delta, speed, reduced_motion)
    _hair.animate(delta, speed, reduced_motion, _phase, _turn)


func _step(limb: Limb, stride: float) -> void:
    var s := limb.side
    var phase := fposmod(_phase + (.5 if s < 0.0 else 0.0), 1.0)
    var stance := lerpf(.52, .30, _sprint)
    var heel := lerpf(-.28, -.14, _sprint)
    var toe := lerpf(.66, .93, _sprint)
    var pitch: float
    var z := stride * (.5 * stance - phase) - .14 * _sprint
    var lift := 0.0
    var swing := 0.0
    if phase < stance:
        var t := phase / stance
        pitch = heel * (1.0 - smoothstep(0.0, .24, t)) + toe * smoothstep(.66, 1.0, t)
    else:
        # Match the backward velocity on both sides of the planted interval.
        # A running heel tucks high, then sweeps forward under a raised knee.
        var t := (phase - stance) / (1.0 - stance)
        z += stride * smoothstep(0.0, 1.0, t)
        pitch = lerpf(toe, heel, smoothstep(.21, .94, t)) + .36 * _sprint * pow(sin(PI * t), 2.0)
        swing = t
        var arc := t + lerpf(.03, .24, _sprint) * sin(PI * t) * (1.0 - smoothstep(.10, .51, t))
        lift = lerpf(.105, .295, _sprint) * pow(sin(PI * arc), 2.0)
    pitch *= _motion
    # Pivot on the heel or toe, keeping the bottom bevel on the ground.
    var roll := _sole_roll(pitch)
    var y := roll.x
    if swing > 0.0:
        var rise := lerpf(_sole_roll(toe * _motion).x, _sole_roll(heel * _motion).x, swing)
        y = lerpf(y, rise, smoothstep(0.0, .10, swing) * (1.0 - smoothstep(.92, 1.0, swing)))
    z = lerpf(.046 * s, z, _motion) + roll.y
    limb.boot.position = Vector3(s * lerpf(.115, .071, _motion), y + lift * _motion, z)
    limb.boot.rotation = Vector3(pitch, s * lerpf(.15, .043, _motion), 0.0)


# Vertical and forward ankle displacement in the plane of the stride.
func _sole_roll(pitch: float) -> Vector2:
    var pivot := Parts.HEEL if pitch < 0.0 else Parts.TOE
    var contact := Vector2(Parts.ANKLE, pivot).rotated(-pitch)
    var bevel := Vector2(Parts.BEVEL_HEIGHT, Parts.BEVEL_TOE).rotated(-pitch)
    return Vector2(maxf(contact.x, bevel.x), pivot - contact.y) * MM


func _bend(limb: Limb) -> void:
    var hip := _pelvis.transform * Vector3(Parts.HIP * limb.side * MM, 0, 0)
    var span := limb.boot.position - hip
    var axis := span.normalized()
    var a := Parts.FEMUR * MM
    var b := Parts.TIBIA * MM
    var along := (a * a - b * b + span.length_squared()) / (2.0 * span.length())
    var offset := sqrt(maxf(0.0, a * a - along * along))
    var outward := Vector3(limb.side * .13, 0.0, 1.0)
    var pole := outward.slide(axis).normalized()
    var knee := hip + axis * along + pole * offset
    var hinge := pole.cross(axis).normalized()
    limb.thigh.transform = _bone(hip, knee, hinge)
    limb.shin.transform = _bone(knee, limb.boot.position, hinge)


func _bone(top: Vector3, end: Vector3, hinge: Vector3) -> Transform3D:
    var up := (top - end).normalized()
    return Transform3D(Basis(hinge, up, hinge.cross(up)), top)


func _upper_body(swing: float, sway: float, breathe: float, shift: float, detail: float) -> void:
    var gaze := 0.0
    if is_inside_tree() and _motion < 1.0:
        var camera := get_viewport().get_camera_3d()
        if camera:
            var eye := global_basis.inverse() * camera.global_basis.z
            gaze = atan2(eye.x, eye.z) * .38 * smoothstep(.2, .68, eye.z)
            gaze *= (1.0 - _motion) * (1.0 - _check_watch)
    var bank := _turn * detail
    var lean := .03 + _motion * lerpf(.06, .22, _sprint) - .015 * breathe + .046 * _check_watch
    _chest.position = _pelvis.transform * Vector3(0, .09, 0)
    _chest.rotation = Vector3(lean, .16 * swing + .095 * shift + .08 * bank,
            -.037 * sway + .028 * shift - .115 * bank)
    # Lift the chin at rest, then settle the gaze toward the path on takeoff.
    var chin := lerpf(-.39, -.11, _motion) + .027 * breathe + .075 * absf(_glance)
    _head.rotation = Vector3(chin - .8 * lean + .67 * _check_watch,
            gaze - .13 * swing + .35 * _glance + .29 * bank - .24 * _check_watch,
            .054 * shift - .1 * _glance + .065 * bank - .08 * _check_watch)
    _pack.rotation.x = -.045 + .025 * sway * detail
    _ribbon.rotation = Vector3(.1 + .68 * _motion + .12 * sway * detail,
            -.16 * swing + .27 * bank, -.05 + .06 * breathe + .15 * sway * detail)
    for limb in _limbs:
        var s := limb.side
        var drive := s * swing
        var pump := lerpf(.47, .74, _sprint)
        limb.arm.rotation = Vector3(.17 + .16 * _sprint + pump * drive + .04 * breathe + .106 * s * shift,
                -.12 * s, s * (.195 + .052 * _motion + .018 * breathe))
        var raise := _check_watch if s < 0.0 else 0.0
        limb.arm.rotation = limb.arm.rotation.lerp(Vector3(-.32, .82, -.21), raise)
        var flex := -.49 - .05 * _motion - .74 * _sprint + .14 * drive + .23 * s * shift
        limb.elbow.basis = Basis(Vector3.RIGHT, lerpf(flex, -1.75, raise)) * Basis(Vector3.UP, raise)
        limb.wrist.rotation = Vector3(-.06 + .075 * s * sway, .16 * s, -.08 * s)
        limb.fingers.rotation.z = s * (-.23 - .52 * _motion + .06 * breathe)
        limb.ear.rotation = Vector3(.035 * breathe, .22 * s,
                -.24 * s + .08 * _glance + .035 * sway * detail)
