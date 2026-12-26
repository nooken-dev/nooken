extends Node3D
## A flower sprite with a daisy ruff, a pair of pollen feelers and four
## separately hinged wings. Local +Z points out of the face.
const Art := preload("res://world/people/attention_art.gd")
const U := preload("res://ui/paint.gd")
const WING := preload("res://world/people/fairy_wing.gdshader")
const LIGHT := preload("res://world/people/fairy_light.gdshader")
const GLASS := preload("res://world/people/fairy_glass.gdshader")
const ROLE := "attention_fairy."

var _head := Node3D.new()
var _eyes: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _wings := surface(WING, ["mint", "iris", "cream", "glass"])
var _feet: Array[Node3D] = []
var _mouth: MeshInstance3D

static func pigment(key: String, energy := .0) -> StandardMaterial3D:
    return Art.paint(StringName(ROLE + key), energy)

static func surface(shader: Shader, colors: Array) -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = shader
    for key: String in colors:
        U.bind_color(material, NodePath("shader_parameter/" + key), StringName(ROLE + key))
    return material

static func glimmer(star: bool) -> ShaderMaterial:
    var material := surface(LIGHT, ["gold", "cream"])
    material.set_shader_parameter("star", star)
    material.render_priority = 4 if star else -2
    return material

static func halo(parent: Node3D, size: float, material: Material) -> MeshInstance3D:
    var quad := QuadMesh.new()
    quad.size = Vector2.ONE * size
    var flare := Art.piece(parent, "Glimmer", quad, material)
    flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    return flare

static func bottle(parent: Node3D, stopper: Node3D) -> ShaderMaterial:
    var glass := surface(GLASS, ["glass", "mint", "ink", "cream"])
    var gold := pigment("gold", .22)
    gold.metallic = .38
    var enamel := pigment("ink")
    var aqua := pigment("glass", .14)
    var cork := pigment("cork", .08)
    var honey := pigment("honey", .22)
    var shell := Art.mount(parent, &"SeaGlass", glass)
    shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    Art.mount(parent, &"SeaGlassTrim", aqua)
    Art.mount(parent, &"SeaGlassEnamel", enamel)
    Art.mount(parent, &"SeaGlassGold", gold)
    Art.mount(stopper, &"Cork", cork)
    Art.mount(stopper, &"CorkBand", gold)
    Art.mount(stopper, &"Seal", honey)
    return glass

func _part(parent: Node3D, key: StringName, material: Material, at := Vector3.ZERO) -> MeshInstance3D:
    var part := Art.mount(parent, key, material)
    part.position = at
    part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    return part

func _init() -> void:
    var honey := pigment("honey", .44)
    var gold := pigment("gold", .39)
    var pearl := pigment("cream", .64)
    var eye := pigment("ink")
    var blush := pigment("rose", .33)
    var leaf := pigment("leaf", .19)
    var lime := pigment("lime", .24)
    # The paired hinges share one surface. Include the full backstroke in its bounds.
    var wings := _part(self, &"Wings", _wings)
    wings.custom_aabb = AABB(Vector3(-.41, -.25, -.39), Vector3(.82, .46, .41))
    wings.lod_bias = 3.
    _part(self, &"Bell", leaf)
    _part(self, &"Leaves", lime)
    add_child(_head)
    _head.position.y = .045
    _part(_head, &"BloomFace", honey)
    _part(_head, &"BloomRuff", pearl)
    _part(_head, &"Blush", blush)
    _part(_head, &"Filaments", leaf)
    _part(_head, &"Pollen", gold)
    _mouth = _part(_head, &"BloomMouth", eye, Vector3(.0, -.034, .129))
    for sign_x: float in [-1., 1.]:
        var pupil := _part(_head, &"BloomEye", eye, Vector3(sign_x * .052, .009, .125))
        _part(pupil, &"Catchlight", pearl)
        _eyes.append(pupil)
        var arm := Node3D.new()
        arm.position = Vector3(sign_x * .074, -.078, .057)
        _arms.append(arm)
        add_child(arm)
        _part(arm, &"Sleeve", leaf)
        _part(arm, &"Mitten", honey)
        _feet.append(_part(self, &"Slipper", gold, Vector3(.042 * sign_x, -.20, .006)))

func _stroke(angle: float) -> Basis:
    return Basis.from_euler(Vector3(.0, .36 + .54 * sin(angle), .14 * cos(angle)))

func flutter(t: float, talk: float, greeting: float) -> void:
    var flap := t * TAU * 5.6 + .7 * sin(6.8 * t)
    _wings.set_shader_parameter("forewing", _stroke(flap))
    _wings.set_shader_parameter("hindwing", _stroke(flap - .65))
    var blink := 1. - smoothstep(.0, .09, absf(t - 3.71))
    _head.rotation.z = .088 * sin(4.7 * t) - .15 * greeting
    # Keep speech and blink heights relative to the mouth and eye sizes at rest.
    _mouth.scale.y = (.005 + .019 * talk) / .006
    for i in 2:
        var s := i * 2. - 1.
        _eyes[i].scale.y = (.029 - .025 * blink) / .029
        _arms[i].rotation.z = s * (.81 + .16 * sin(t * 6.1 + i) + greeting * (1.16 + .45 * sin(t * 13. + i)))
        _feet[i].position.y = -.197 + .017 * sin(t * 8.6 + i * PI)
