extends Node3D
## The lantern opens its shutters to catch a lightning strike, then pulses
## with the stored charge before returning to a warm idle glow.
signal struck

const U := preload("res://ui/paint.gd")
const LIGHTNING := preload("res://people/attention_lightning.gdshader")
const RIPPLE := preload("res://people/attention_ripple.gdshader")
const PERIOD := 6.2
const LIGHT_AT := Vector3(0., .49, .0)
const FINIAL := Vector3(0., .695, .0)
const LANDED_AT := .69
const LEADER_TIME := .18
const BOLT_FADE := .20
const RIPPLE_TIME := .46
const CHARGE_TIME := 3.28
const FLASH_INTERVAL := .94
const POSE_READY := .33
const REST := Vector3(.26, .08, .56)
const LIFT := [
    [.0, REST],
    [.46, Vector3(.27, .19, .64)],
    [.68, Vector3(.24, -.07, .57)],
    [.81, Vector3(.33, .08, .63)],
    [1.38, REST],
]
const HOUSING := AABB(Vector3(-.205, -.11, -.205), Vector3(.41, .81, .41))
const OPEN_SHUTTERS := AABB(Vector3(-.387, .28, -.387), Vector3(.774, .31, .774))
const STRIKE_SPACE := AABB(Vector3(-.15, -.28, -.45), Vector3(.93, .94, .94))
const RIPPLE_AT := Vector3(.12, .09, .046)
const SKY_HEIGHT := 8.2
const BOLT_PATH := [
    Vector3(1.02, SKY_HEIGHT, -1.32), Vector3(1.23, 6.71, -1.18),
    Vector3(.85, 5.52, -.79), Vector3(1.29, 4.58, -.65), Vector3(.95, 3.69, -.53),
    Vector3(.71, 3.46, -.41), Vector3(.88, 2.83, -.30), Vector3(.38, 2.42, -.18),
    Vector3(.54, 2.09, -.155), Vector3(.28, 1.73, -.10), Vector3(.43, 1.55, -.065),
    Vector3(.137, 1.21, .005), Vector3(.265, 1.075, .016), Vector3(.147, .745, .034),
    Vector3(.187, .630, .021), Vector3(.068, .448, .023), Vector3(.089, .290, .019),
    Vector3(.021, .126, .0), Vector3(.036, .075, .015), Vector3.ZERO,
]

static var _sweep := AABB()
static var _halo_texture: GradientTexture2D
static var _bolt_mesh: ArrayMesh
var reduced_motion := false
var hand := 0
var _shutters: Array[Node3D] = []
var _motes: Array[MeshInstance3D] = []
var _lens_paint: StandardMaterial3D
var _halo := Sprite3D.new()
var _light := OmniLight3D.new()
var _bolt: MeshInstance3D
var _bolt_paint := ShaderMaterial.new()
var _ripple: MeshInstance3D
var _ripple_paint := ShaderMaterial.new()
var _strike_light := OmniLight3D.new()
var _last_beat := .0

func _init() -> void:
    name = "AttentionLantern"
    hide()
    var enamel := _paint(&"attention_lantern.enamel", .43)
    var brass := _paint(&"attention_lantern.brass", .28, .34)
    var ivory := _paint(&"attention_lantern.light", .29, .05, .43)
    _cylinder(self, "Handle", Vector2(.037, .039), .185, .064, enamel, 12)
    _cylinder(self, "HandleBand", Vector2(.041, .041), .016, -.017, brass, 16)
    _cylinder(self, "HandleBand", Vector2(.051, .051), .023, .126, brass, 16)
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
    _cylinder(self, "Finial", Vector2(.024, .043), .039, FINIAL.y - .0195, brass, 12)

    _bolt_paint.shader = LIGHTNING
    U.bind_color(_bolt_paint, ^"shader_parameter/core", &"attention_lantern.bolt_core")
    U.bind_color(_bolt_paint, ^"shader_parameter/fringe", &"attention_lantern.bolt_fringe")
    _bolt = _piece(self, "LightningStrike", _lightning_mesh(), _bolt_paint)
    _bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _bolt.hide()
    _ripple_paint.shader = RIPPLE
    U.bind_color(_ripple_paint, ^"shader_parameter/flash_color", &"attention_lantern.strike_light")
    var disc := QuadMesh.new()
    disc.size = Vector2(.82, .82)
    _ripple = _piece(self, "ImpactRefraction", disc, _ripple_paint)
    _ripple.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _ripple.extra_cull_margin = .24
    _ripple.hide()
    _strike_light.omni_range = 2.6
    _strike_light.omni_attenuation = 1.8
    U.bind_color(_strike_light, ^"light_color", &"attention_lantern.strike_light")
    _strike_light.hide()
    add_child(_strike_light)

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

static func _lightning_mesh() -> ArrayMesh:
    if _bolt_mesh: return _bolt_mesh
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var first := _stroke(surface, BOLT_PATH, .051, 0)
    first = _stroke(surface, [BOLT_PATH[6], Vector3(1.13, 2.44, -.07), Vector3(1.04, 2.31, -.02),
        Vector3(1.20, 2.14, .09), Vector3(1.28, 1.87, .04), Vector3(1.51, 1.61, .07)], .028, first)
    first = _stroke(surface, [BOLT_PATH[11], Vector3(.32, .985, .082), Vector3(.298, .880, .083),
        Vector3(.407, .742, .146), Vector3(.386, .624, .151), Vector3(.459, .526, .18)], .022, first)
    _stroke(surface, [BOLT_PATH[15], Vector3(.042, .361, .089),
        Vector3(.092, .311, .12), Vector3(.079, .242, .145)], .015, first)
    _bolt_mesh = surface.commit()
    return _bolt_mesh

static func _stroke(surface: SurfaceTool, points: Array, width: float, first: int) -> int:
    for i in points.size():
        var from: Vector3 = points[maxi(0, i - 1)]
        var to: Vector3 = points[mini(i + 1, points.size() - 1)]
        var tangent := to - from
        var across := Vector3(-tangent.y, tangent.x, .0).normalized()
        var span := width * lerpf(1., .11, pow(float(i) / (points.size() - 1), 1.55))
        for edge in 2:
            surface.set_uv(Vector2(float(edge), .0))
            surface.add_vertex(points[i] + across * span * (2. * edge - 1.))
        if i == 0: continue
        var current := first + i * 2
        for vertex: int in [current - 2, current - 1, current, current, current - 1, current + 1]:
            surface.add_index(vertex)
    return first + points.size() * 2

static func _outward(lead: int) -> float:
    return -1. if lead == 0 else 1.

static func _outside_basis(lead: int) -> Basis:
    return Basis.from_scale(Vector3(_outward(lead), 1., 1.))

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
    return Transform3D(stance, feet + stance * Vector3(_outward(lead) * .39, height * .49, .27))

static func sweep_bounds(camera: Camera3D, feet: Vector3, height: float, lead: int) -> Rect2:
    if not _sweep.has_volume():
        # The wrist moves the contact point. Keep the impact visible while
        # allowing the upper bolt to enter through the top of the viewport.
        for i in range(25):
            var axes := turn(float(i) / 24. * float(LIFT[-1][0]), false)
            var pose := Transform3D(axes, Vector3.ZERO)
            var extent := (pose * HOUSING).merge(pose * OPEN_SHUTTERS)
            extent = extent.merge(Transform3D(_outside_basis(0), axes * FINIAL) * STRIKE_SPACE)
            _sweep = _sweep.merge(extent) if _sweep.has_volume() else extent
    var allowance := _sweep.grow(.08).expand(_sweep.end + Vector3(.08,.13,.08))
    if lead == 1: allowance.position.x = -allowance.end.x
    return _projection(camera, allowance, estimated_grip(camera, feet, height, lead))

func bounds(camera: Camera3D) -> Rect2:
    var result := _projection(camera, HOUSING, global_transform)
    if not result.has_area(): return result
    var shutters := _projection(camera, OPEN_SHUTTERS, global_transform)
    if shutters.has_area(): result = result.merge(shutters)
    if _bolt.visible or _ripple.visible:
        var impact := _projection(camera, STRIKE_SPACE,
            Transform3D(_bolt.global_basis, to_global(FINIAL)))
        if impact.has_area(): result = result.merge(impact)
    for mote: MeshInstance3D in _motes:
        if mote.visible: result = result.expand(camera.unproject_position(mote.global_position))
    return result

func hold(facing: Basis, grip: Vector3, elapsed: float) -> void:
    var stance := facing.orthonormalized()
    var handle := grip + stance * Vector3(_outward(hand) * .024, .0, .038)
    global_transform = Transform3D(stance * turn(elapsed, reduced_motion, hand), handle)
    if elapsed < POSE_READY and not reduced_motion:
        _last_beat = .0
        hide()
        return
    var beat := fposmod(elapsed, PERIOD)
    var age := beat - LANDED_AT
    var charge := .0
    var flash := .0
    if age >= .0 and not reduced_motion:
        charge = 1. - smoothstep(2.31, CHARGE_TIME, age)
        var phase := fposmod(age, FLASH_INTERVAL)
        flash = charge * smoothstep(.0, .075, phase) * (1. - smoothstep(.14, .49, phase))
    var opening := .63 if reduced_motion else smoothstep(.12, .53, beat) * (1. - smoothstep(1.42, 3.18, beat))
    for i in _shutters.size():
        var shutter := _shutters[i]
        # Keep the moving blades on the outer half of the lamp in either paw.
        shutter.get_parent_node_3d().rotation.y = _outward(hand) * (.22 + 1.12 * i)
        shutter.rotation.x = .26 + .92 * opening
    _lens_paint.emission_energy_multiplier = .54 + 1.05 * charge + 2.45 * flash
    _halo.pixel_size = .0039 + .0008 * charge + .0025 * flash
    _light.light_energy = .30 + .44 * charge + 1.41 * flash
    var origin := to_global(FINIAL)
    var outward := stance * _outside_basis(hand)
    _strike(origin, outward, age)
    _scatter_sparks(origin, outward, age)
    if _ripple.visible and _last_beat < LANDED_AT:
        struck.emit()
    _last_beat = beat
    show()

func _strike(origin: Vector3, outward: Basis, age: float) -> void:
    _bolt.visible = not reduced_motion and age >= -LEADER_TIME and age < BOLT_FADE
    _ripple.visible = not reduced_motion and age >= .0 and age < RIPPLE_TIME
    if _bolt.visible or _ripple.visible:
        _bolt.global_transform = Transform3D(outward, origin)
    if _bolt.visible:
        var descent := clampf(1. + age / LEADER_TIME, .0, 1.)
        _bolt_paint.set_shader_parameter("tip_height", lerpf(SKY_HEIGHT, -.08, pow(descent, .48)))
        _bolt_paint.set_shader_parameter("grounded", smoothstep(-.016, .016, age))
        _bolt_paint.set_shader_parameter("intensity", 1. - smoothstep(.02, BOLT_FADE, age))
    _strike_light.visible = _ripple.visible
    if _ripple.visible:
        var burst := (1. - smoothstep(.014, .238, age)) * smoothstep(-.012, .023, age)
        _ripple.global_position = origin + outward * RIPPLE_AT
        _ripple_paint.set_shader_parameter("outward", _outward(hand))
        _ripple_paint.set_shader_parameter("progress", age / RIPPLE_TIME)
        _ripple_paint.set_shader_parameter("flash", .85 * burst)
        _strike_light.global_position = origin + outward * Vector3(.13, .20, .082)
        _strike_light.light_energy = 2.9 * burst

func _scatter_sparks(origin: Vector3, outward: Basis, age: float) -> void:
    for i in _motes.size():
        var mote := _motes[i]
        var life := (age - .07 * i) / (1.02 + .13 * i)
        mote.visible = not reduced_motion and life > .0 and life < 1.
        if not mote.visible: continue
        var rise := 1. - pow(1. - life, 2.)
        var drift := Vector3((.10 + .081 * i) * rise, (.34 - .058 * i) * rise,
            (.065 + .048 * i) * rise)
        mote.global_position = origin + outward * drift
        var size := smoothstep(.0, .105, life) * (1. - smoothstep(.42, 1., life))
        mote.scale = Vector3.ONE * maxf(.02, size * (1.12 - .10 * i))
