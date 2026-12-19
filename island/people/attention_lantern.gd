extends Node3D
## A handheld harbor lantern. The wrist lifts the housing, then the brass
## shutters open around a warm light and release a small trail of motes.
const U := preload("res://ui/paint.gd")
const PERIOD := 6.2
const LIGHT_AT := Vector3(0., .49, .0)
const REST := Vector3(-.08, .13, .32)
const LIFT := [
    [0., REST],
    [.18, Vector3(.15, -.42, .48)],
    [.48, Vector3(-.24, .46, .63)],
    [.79, Vector3(-.10, -.21, .25)],
    [1.06, Vector3(-.12, .18, .38)],
    [1.38, REST],
]
const HOUSING := AABB(Vector3(-.205, -.11, -.205), Vector3(.41, .81, .41))
const OPEN_SHUTTERS := AABB(Vector3(-.387, .28, -.387), Vector3(.774, .31, .774))
const MOTE_SPACE := AABB(Vector3(-.26, .02, -.26), Vector3(.52, .45, .52))

static var _sweep := AABB()
static var _halo_texture: GradientTexture2D
var reduced_motion := false
var hand := 0
var _shutters: Array[Node3D] = []
var _motes: Array[MeshInstance3D] = []
var _lens_paint: StandardMaterial3D
var _halo := Sprite3D.new()
var _light := OmniLight3D.new()

func _init() -> void:
    name = "AttentionLantern"
    hide()
    var enamel := _paint(&"attention_lantern.enamel", .43)
    var brass := _paint(&"attention_lantern.brass", .28, .34)
    var ivory := _paint(&"attention_lantern.light", .29, .05, .43)
    _cylinder(self, "Handle", Vector2(.040, .049), .243, .036, enamel, 12)
    for y: float in [-.074, .126]:
        _cylinder(self, "HandleBand", Vector2(.051, .051), .023, y, brass, 16)
    _cylinder(self, "Collar", Vector2(.088, .043), .122, .195, brass, 12)
    _cylinder(self, "Foot", Vector2(.169, .125), .097, .259, enamel, 12)
    _cylinder(self, "FootRim", Vector2(.170, .162), .025, .303, brass, 24)
    _cylinder(self, "LensSeat", Vector2(.115, .148), .058, .332, enamel, 12)

    _lens_paint = _paint(&"attention_lantern.ember", .32, .0, .5)
    var glass := SphereMesh.new()
    glass.radius = .136
    glass.height = .318
    glass.radial_segments = 18
    glass.rings = 8
    _piece(self, "AmberLens", glass, _lens_paint).position = LIGHT_AT
    for y: float in [.424, .548]:
        var ring := TorusMesh.new()
        ring.inner_radius = .119
        ring.outer_radius = .137
        ring.rings = 28
        ring.ring_segments = 8
        _piece(self, "LensBand", ring, ivory).position.y = y
    _cylinder(self, "Crown", Vector2(.055, .116), .075, .629, enamel, 12)
    _cylinder(self, "CrownRim", Vector2(.115, .112), .017, .596, brass, 24)
    _cylinder(self, "Finial", Vector2(.024, .043), .039, .675, brass, 12)

    var shutter_mesh := CapsuleMesh.new()
    shutter_mesh.radius = .083
    shutter_mesh.height = .271
    shutter_mesh.radial_segments = 16
    shutter_mesh.rings = 6
    var mote_mesh := SphereMesh.new()
    mote_mesh.radius = .026
    mote_mesh.height = .052
    mote_mesh.radial_segments = 8
    mote_mesh.rings = 4
    var mote_paint := _paint(&"attention_lantern.mote", .5)
    mote_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    for i in 3:
        var mount := Node3D.new()
        mount.rotation.y = TAU * float(i) / 3. + .11
        add_child(mount)
        var hinge := Node3D.new()
        hinge.name = "ShutterHinge"
        hinge.position = Vector3(0., .312, .138)
        mount.add_child(hinge)
        _shutters.append(hinge)
        var shutter := _piece(hinge, "BrassShutter", shutter_mesh, brass)
        shutter.position.y = .126
        shutter.scale.z = .28
        var inlay := _piece(hinge, "EnamelInlay", shutter_mesh, enamel)
        inlay.position = Vector3(0., .126, .014)
        inlay.scale = Vector3(.76, .88, .23)
        var mote := _piece(self, "Mote", mote_mesh, mote_paint)
        mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        mote.hide()
        _motes.append(mote)

    if not _halo_texture:
        var fade := Gradient.new()
        fade.offsets = PackedFloat32Array([0., .34, .75, 1.])
        fade.colors = PackedColorArray([Color(1.,1.,1.,.24), Color(1.,1.,1.,.13),
            Color(1.,1.,1.,.04), Color(1.,1.,1.,0.)])
        _halo_texture = GradientTexture2D.new()
        _halo_texture.width = 128
        _halo_texture.height = 128
        _halo_texture.fill = GradientTexture2D.FILL_RADIAL
        _halo_texture.fill_from = Vector2(.5,.5)
        _halo_texture.fill_to = Vector2(1.,.5)
        _halo_texture.gradient = fade
    _halo.texture = _halo_texture
    _halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _halo.position = LIGHT_AT
    U.bind_color(_halo, ^"modulate", &"attention_lantern.ember")
    add_child(_halo)
    _light.position = LIGHT_AT
    _light.omni_range = 1.35
    _light.omni_attenuation = 1.45
    _light.shadow_enabled = false
    U.bind_color(_light, ^"light_color", &"attention_lantern.ember")
    add_child(_light)

static func _paint(role: StringName, roughness: float, metal := 0., glow := 0.) -> StandardMaterial3D:
    var paint := StandardMaterial3D.new()
    paint.roughness = roughness
    paint.metallic = metal
    U.bind_color(paint, ^"albedo_color", role)
    if glow > 0.:
        paint.emission_enabled = true
        paint.emission_energy_multiplier = glow
        U.bind_color(paint, ^"emission", role)
    return paint

static func _piece(parent: Node3D, title: String, mesh: Mesh, paint: Material) -> MeshInstance3D:
    var piece := MeshInstance3D.new()
    piece.name = title
    piece.mesh = mesh
    piece.material_override = paint
    parent.add_child(piece)
    return piece

static func _cylinder(parent: Node3D, title: String, radii: Vector2, height: float, y: float,
        paint: Material, segments: int) -> void:
    var mesh := CylinderMesh.new()
    mesh.top_radius = radii.x
    mesh.bottom_radius = radii.y
    mesh.height = height
    mesh.radial_segments = segments
    _piece(parent, title, mesh, paint).position.y = y

static func _wrist(elapsed: float, still: bool) -> Vector3:
    if still: return REST
    var beat := fposmod(elapsed, PERIOD)
    for i in range(1, LIFT.size()):
        var key: Array = LIFT[i]
        if beat > float(key[0]): continue
        var last: Array = LIFT[i - 1]
        return last[1].lerp(key[1], smoothstep(last[0], key[0], beat))
    return REST

static func turn(elapsed: float, still: bool, lead := 0) -> Basis:
    var angles := _wrist(elapsed, still)
    if lead == 1: angles *= Vector3(1., -1., -1.)
    return Basis.from_euler(angles)

static func _projection(camera: Camera3D, box: AABB, pose: Transform3D) -> Rect2:
    var first := pose * box.position
    if camera.is_position_behind(first): return Rect2()
    var result := Rect2(camera.unproject_position(first), Vector2.ZERO)
    for i in range(1, 8):
        var point := pose * box.get_endpoint(i)
        if camera.is_position_behind(point): return Rect2()
        result = result.expand(camera.unproject_position(point))
    return result

static func estimated_grip(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Transform3D:
    var toward := camera.global_position - feet
    var stance := Basis(Vector3.UP, atan2(toward.x, toward.z))
    return Transform3D(stance, feet + stance * Vector3(-.35 if lead == 0 else .35, height * .50, .21))

static func sweep_bounds(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Rect2:
    if not _sweep.has_volume():
        # Reserve the shutters and the rise of the sparks as well as the case.
        for i in range(25):
            var axes := turn(float(i) / 24. * float(LIFT[-1][0]), false)
            var pose := Transform3D(axes, Vector3.ZERO)
            var extent := (pose * HOUSING).merge(pose * OPEN_SHUTTERS)
            extent = extent.merge(AABB(axes * LIGHT_AT + MOTE_SPACE.position, MOTE_SPACE.size))
            _sweep = _sweep.merge(extent) if _sweep.has_volume() else extent
    var allowance := _sweep.grow(.08).expand(_sweep.end + Vector3(.08,.13,.08))
    if lead == 1: allowance.position.x = -allowance.end.x
    return _projection(camera, allowance, estimated_grip(camera, feet, height, lead))

func bounds(camera: Camera3D) -> Rect2:
    var result := _projection(camera, HOUSING, global_transform)
    if not result.has_area(): return result
    var shutters := _projection(camera, OPEN_SHUTTERS, global_transform)
    if shutters.has_area(): result = result.merge(shutters)
    for mote: MeshInstance3D in _motes:
        if mote.visible: result = result.expand(camera.unproject_position(mote.global_position))
    return result

func hold(facing: Basis, grip: Vector3, elapsed: float) -> void:
    var stance := facing.orthonormalized()
    global_transform = Transform3D(stance * turn(elapsed, reduced_motion, hand), grip)
    var beat := fposmod(elapsed, PERIOD)
    var pulse := .45 if reduced_motion else smoothstep(.12,.53,beat) * (1. - smoothstep(.92,1.89,beat))
    for shutter: Node3D in _shutters: shutter.rotation.x = .26 + .92 * pulse
    _lens_paint.emission_energy_multiplier = .48 + .86 * pulse
    _halo.pixel_size = .0042 + .0014 * pulse
    _light.light_energy = .28 + .55 * pulse
    var origin := to_global(LIGHT_AT)
    for i in _motes.size():
        var mote := _motes[i]
        var age := (beat - .42 - .16 * i) / 1.02
        mote.visible = not reduced_motion and age > .0 and age < 1.
        if not mote.visible: continue
        var rise := 1. - pow(1. - age, 2.)
        var angle := float(i) * TAU / 3. + age * 1.24
        var drift := Vector3(cos(angle) * (.038 + .18 * rise), .051 + .36 * rise,
            sin(angle) * (.038 + .18 * rise))
        mote.global_position = origin + stance * drift
        var life := smoothstep(.0,.17,age) * (1. - smoothstep(.54,1.,age))
        mote.scale = Vector3.ONE * maxf(.02, life * (1.12 - .10 * i))
    show()
