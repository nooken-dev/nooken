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
var _wings: Array[Node3D] = []
var _feet: Array[Node3D] = []
var _mouth: MeshInstance3D
var _sphere := SphereMesh.new()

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

static func _rim(parent: Node3D, at: float, radius: float, tube: float, material: Material) -> void:
    var hoop := TorusMesh.new()
    hoop.inner_radius = radius - tube
    hoop.outer_radius = radius + tube
    hoop.rings = 32
    hoop.ring_segments = 8
    Art.piece(parent, "Band", hoop, material).position.y = at

static func bottle(parent: Node3D, stopper: Node3D) -> ShaderMaterial:
    var glass := surface(GLASS, ["glass", "mint", "ink", "cream"])
    var gold := pigment("gold", .22)
    gold.metallic = .38
    var enamel := pigment("ink")
    var aqua := pigment("glass", .14)
    var cork := pigment("cork", .08)
    var honey := pigment("honey", .22)
    # Turn the flask from its foot to a flared open lip, including the
    # inside of the throat so the rim has thickness when seen from above.
    var profile := [
        Vector2(.001, -.16), Vector2(.099, -.16), Vector2(.134, -.143),
        Vector2(.165, -.093), Vector2(.178, -.039), Vector2(.176, .017),
        Vector2(.159, .069), Vector2(.13, .105), Vector2(.083, .138),
        Vector2(.07, .156), Vector2(.07, .205), Vector2(.092, .212),
        Vector2(.092, .239), Vector2(.061, .239), Vector2(.061, .154)]
    var lathe := SurfaceTool.new()
    lathe.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in 36:
        var a := i * TAU / 36.
        var b := (i + 1) * TAU / 36.
        for j in profile.size() - 1:
            for corner: int in [0, 1, 2, 2, 1, 3]:
                var point: Vector2 = profile[j + (corner >> 1)]
                var angle := a if not (corner & 1) else b
                lathe.add_vertex(Vector3(cos(angle) * point.x, point.y, sin(angle) * point.x))
    lathe.generate_normals()
    var shell := Art.piece(parent, "SeaGlass", lathe.commit(), glass)
    shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _rim(parent, -.15, .111, .012, aqua)
    _rim(parent, .17, .077, .018, enamel)
    _rim(parent, .157, .081, .008, gold)
    _rim(parent, .187, .078, .008, gold)
    _rim(parent, .228, .089, .009, aqua)
    var plug := CylinderMesh.new()
    plug.top_radius = .074
    plug.bottom_radius = .052
    plug.height = .119
    plug.radial_segments = 24
    Art.piece(stopper, "Cork", plug, cork)
    _rim(stopper, .04, .072, .009, gold)
    var stud := Art.rod(stopper, "Seal", Vector3.UP * .055, Vector3.UP * .077, .047, honey)
    stud.mesh.radial_segments = 16
    return glass

func _oval(parent: Node3D, label: String, at: Vector3, radii: Vector3, material: Material) -> MeshInstance3D:
    var model := Art.piece(parent, label, _sphere, material)
    model.position = at
    model.scale = radii
    model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    return model

func _init() -> void:
    _sphere.radius = 1.
    _sphere.height = 2.
    _sphere.radial_segments = 20
    _sphere.rings = 12
    var honey := pigment("honey", .44)
    var gold := pigment("gold", .39)
    var pearl := pigment("cream", .64)
    var eye := pigment("ink")
    var blush := pigment("rose", .33)
    var leaf := pigment("leaf", .19)
    var lime := pigment("lime", .24)
    var membrane := surface(WING, ["mint", "iris", "cream", "glass"])
    var wing := QuadMesh.new()
    wing.size = Vector2(.294, .168)
    _oval(self, L10n.text("Bell"), Vector3(.0, -.094, .0), Vector3(.081, .117, .069), leaf)
    add_child(_head)
    _head.position.y = .045
    _oval(_head, L10n.text("Face"), Vector3.ZERO, Vector3(.147, .129, .132), honey)
    for i in 9:
        var angle := TAU * i / 9.
        var stem := Vector3(sin(angle), cos(angle), .0)
        var petal := _oval(_head, L10n.text("Petal"), .143 * stem + Vector3.FORWARD * .049, Vector3(.063, .09, .035), pearl)
        petal.rotation.z = -angle
    _mouth = _oval(_head, L10n.text("Mouth"), Vector3(.0, -.034, .131), Vector3(.017, .006, .006), eye)
    for sign_x: float in [-1., 1.]:
        var brow := Vector3(sign_x * .052, .009, .125)
        var pupil := _oval(_head, L10n.text("Eye"), brow, Vector3(.021, .029, .014), eye)
        _oval(pupil, L10n.text("Catchlight"), Vector3(-.19, .36, .87), Vector3(.307, .214, .287), pearl)
        _eyes.append(pupil)
        _oval(_head, L10n.text("Freckle"), Vector3(sign_x * .085, -.025, .106), Vector3(.029, .013, .009), blush)
        var bud := Vector3(sign_x * .09, .211, .017)
        Art.rod(_head, "Filament", Vector3(sign_x * .04, .099, .007), bud, .007, leaf)
        _oval(_head, L10n.text("Pollen"), bud, Vector3.ONE * .022, gold)
        var lapel := _oval(self, L10n.text("Leaf"), Vector3(sign_x * .052, -.117, .039), Vector3(.041, .092, .035), lime)
        lapel.rotation.z = sign_x * .61
        var arm := Node3D.new()
        arm.position = Vector3(sign_x * .074, -.078, .057)
        _arms.append(arm)
        add_child(arm)
        _oval(arm, L10n.text("Sleeve"), Vector3(.0, -.042, .0), Vector3(.024, .054, .023), leaf)
        _oval(arm, L10n.text("Mitten"), Vector3(.0, -.094, .0), Vector3.ONE * .034, honey)
        _feet.append(_oval(self, L10n.text("Slipper"), Vector3(.042 * sign_x, -.20, .006), Vector3(.029, .041, .044), gold))
        for tier in 2:
            var pivot := Node3D.new()
            add_child(pivot)
            _wings.append(pivot)
            pivot.position = Vector3(.114 * sign_x, -.032, -.099)
            var vane := Art.piece(pivot, "Wing", wing, membrane)
            vane.position.x = .147
            vane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            if tier: pivot.scale = Vector3(.71, .82, .71)

func flutter(t: float, talk: float, greeting: float) -> void:
    var flap := t * TAU * 5.6 + .7 * sin(6.8 * t)
    var blink := 1. - smoothstep(.0, .09, absf(t - 3.71))
    _head.rotation.z = .088 * sin(4.7 * t) - .15 * greeting
    _mouth.scale.y = .005 + .019 * talk
    for i in 2:
        var s := i * 2. - 1.
        _eyes[i].scale.y = .029 - .025 * blink
        _arms[i].rotation.z = s * (.81 + .16 * sin(t * 6.1 + i) + greeting * (1.16 + .45 * sin(t * 13. + i)))
        _feet[i].position.y = -.197 + .017 * sin(t * 8.6 + i * PI)
        for tier in 2:
            var angle := flap - .65 * tier
            var yaw := .36 + .54 * sin(angle)
            var tilt := (.52 if not tier else -.59) + .14 * cos(angle)
            var pivot := _wings[2 * i + tier]
            pivot.rotation = Vector3(.0, yaw if i else PI - yaw, tilt)
